// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./RNGCoordinator.sol";
import "./BankTreasury.sol";

/**
 * @title BlackjackTable
 * @notice Fully on-chain blackjack table using commit–reveal RNG and a bank treasury.
 * @dev Simplified single-dealer table: one active round, one hand per player (no splits).
 */
contract BlackjackTable {
    // -------------------------------------------------------------------------
    // CONFIGURATION
    // -------------------------------------------------------------------------
    BankTreasury public immutable bank;
    RNGCoordinator public immutable rng;
    address public immutable dealer; // House

    uint256 public constant MAX_PLAYERS = 5;
    uint256 public minBet = 0.01 ether;
    uint256 public maxBet = 1 ether;

    uint64 public constant COMMIT_DURATION = 120; // 2 min
    uint64 public constant REVEAL_DURATION = 120; // 2 min

    // -------------------------------------------------------------------------
    // STATE
    // -------------------------------------------------------------------------
    enum Stage { Idle, Betting, Reveal, Dealing, Acting, Settling }

    struct Player {
        address addr;
        uint64 bet;
        uint8[] cards;
        bool stood;
        bool busted;
        bool blackjack;
        bool settled;
    }

    struct Round {
        uint64 id;
        Stage stage;
        mapping(address => Player) players;
        address[] playerList;
        uint256 rngRoundId;
        uint8[] dealerCards;
        uint256 randCounter;
        uint64 betDeadline;
        uint64 revealDeadline;
    }

    Round public current;
    bool internal locked; // reentrancy guard

    // -------------------------------------------------------------------------
    // EVENTS
    // -------------------------------------------------------------------------
    event RoundStarted(uint64 indexed id, uint256 rngRoundId);
    event PlayerJoined(address indexed player, uint256 bet);
    event DealerRevealed(uint64 indexed id, bytes32 entropyRoot);
    event CardDealt(address indexed player, uint8 card);
    event DealerCard(uint8 card, bool hidden);
    event PlayerStood(address indexed player);
    event RoundSettled(uint64 indexed id);

    modifier onlyDealer() {
        require(msg.sender == dealer, "NOT_DEALER");
        _;
    }
    modifier nonReentrant() {
        require(!locked, "REENTRANT");
        locked = true;
        _;
        locked = false;
    }

    constructor(address _bank, address _rng) {
        dealer = msg.sender;
        bank = BankTreasury(_bank);
        rng = RNGCoordinator(_rng);
    }

    // -------------------------------------------------------------------------
    // ROUND LIFECYCLE
    // -------------------------------------------------------------------------

    function startRound(bytes32 dealerCommit) external onlyDealer {
        require(current.stage == Stage.Idle, "ROUND_ACTIVE");

        uint256 newRngId = rng.startRound(COMMIT_DURATION, REVEAL_DURATION);
        rng.dealerCommit(newRngId, dealerCommit);

        current.id++;
        current.stage = Stage.Betting;
        current.betDeadline = uint64(block.timestamp + COMMIT_DURATION);
        current.revealDeadline = uint64(block.timestamp + COMMIT_DURATION + REVEAL_DURATION);
        current.rngRoundId = newRngId;

        emit RoundStarted(current.id, newRngId);
    }

    function joinRound(bytes32 playerCommit) external payable nonReentrant {
        require(current.stage == Stage.Betting, "NOT_BETTING");
        require(block.timestamp <= current.betDeadline, "BET_CLOSED");
        require(msg.value >= minBet && msg.value <= maxBet, "BET_RANGE");
        require(current.playerList.length < MAX_PLAYERS, "TABLE_FULL");
        require(current.players[msg.sender].addr == address(0), "ALREADY_JOINED");

        // store player
        Player storage P = current.players[msg.sender];
        P.addr = msg.sender;
        P.bet = uint64(msg.value);

        current.playerList.push(msg.sender);

        // lock exposure in bank
        bank.lockExposure(msg.value * 2); // potential max payout 2x

        // commit player randomness
        rng.playerCommit(current.rngRoundId, playerCommit);

        emit PlayerJoined(msg.sender, msg.value);
    }

    function revealDealer(bytes32 dealerSecret) external onlyDealer {
        require(current.stage == Stage.Betting || current.stage == Stage.Reveal, "BAD_STAGE");
        require(block.timestamp >= current.betDeadline, "TOO_EARLY");
        require(block.timestamp <= current.revealDeadline, "TOO_LATE");

        rng.dealerReveal(current.rngRoundId, dealerSecret);
        bytes32 root = rng.getEntropyRoot(current.rngRoundId);
        current.stage = Stage.Dealing;

        emit DealerRevealed(current.id, root);
    }

    // -------------------------------------------------------------------------
    // DEALING AND PLAY
    // -------------------------------------------------------------------------

    function dealInitial() external nonReentrant {
        require(current.stage == Stage.Dealing, "NOT_DEALING");

        uint256 rid = current.rngRoundId;
        bytes32 root = rng.getEntropyRoot(rid);
        uint256 ctr = 0;

        // Each player gets 2, dealer gets 2
        for (uint i = 0; i < current.playerList.length; i++) {
            Player storage P = current.players[current.playerList[i]];
            for (uint j = 0; j < 2; j++) {
                uint8 card = _drawCard(root, ctr++);
                P.cards.push(card);
                emit CardDealt(P.addr, card);
            }
        }

        // Dealer cards
        for (uint j = 0; j < 2; j++) {
            uint8 card = _drawCard(root, ctr++);
            current.dealerCards.push(card);
            emit DealerCard(card, j == 1); // 2nd card hidden
        }

        current.randCounter = ctr;
        current.stage = Stage.Acting;
    }

    function hit() external nonReentrant {
        require(current.stage == Stage.Acting, "NOT_ACTING");
        Player storage P = current.players[msg.sender];
        require(P.addr != address(0), "NO_PLAYER");
        require(!P.stood && !P.busted, "DONE");

        uint8 card = _drawCard(rng.getEntropyRoot(current.rngRoundId), current.randCounter++);
        P.cards.push(card);
        emit CardDealt(msg.sender, card);

        (uint8 val, ) = _handValue(P.cards);
        if (val > 21) {
            P.busted = true;
        }
    }

    function stand() external {
        require(current.stage == Stage.Acting, "NOT_ACTING");
        Player storage P = current.players[msg.sender];
        require(P.addr != address(0), "NO_PLAYER");
        require(!P.stood && !P.busted, "DONE");

        P.stood = true;
        emit PlayerStood(msg.sender);
    }

    function settle() external nonReentrant onlyDealer {
        require(current.stage == Stage.Acting, "NOT_ACTING");
        current.stage = Stage.Settling;

        // Dealer draws until 17+
        (uint8 dval, bool soft) = _handValue(current.dealerCards);
        bytes32 root = rng.getEntropyRoot(current.rngRoundId);
        while (dval < 17 || (dval == 17 && soft)) {
            uint8 c = _drawCard(root, current.randCounter++);
            current.dealerCards.push(c);
            emit DealerCard(c, false);
            (dval, soft) = _handValue(current.dealerCards);
        }

        // Payout
        for (uint i = 0; i < current.playerList.length; i++) {
            Player storage P = current.players[current.playerList[i]];
            if (P.settled) continue;

            (uint8 pval, ) = _handValue(P.cards);
            uint payout;

            if (P.busted) {
                payout = 0;
            } else if (dval > 21 || pval > dval) {
                payout = P.bet * 2; // win
            } else if (pval == dval) {
                payout = P.bet; // push
            } else {
                payout = 0; // loss
            }

            if (payout > 0) {
                (bool ok, ) = payable(P.addr).call{value: payout}("");
                require(ok, "PAY_FAIL");
            }

            // release exposure
            bank.releaseExposure(P.bet * 2);
            P.settled = true;
        }

        current.stage = Stage.Idle;
        emit RoundSettled(current.id);
    }

    // -------------------------------------------------------------------------
    // INTERNAL HELPERS
    // -------------------------------------------------------------------------

    function _drawCard(bytes32 root, uint256 ctr) internal pure returns (uint8) {
        return uint8(rngWord(root, ctr) % 52);
    }

    function rngWord(bytes32 root, uint256 ctr) internal pure returns (uint256) {
        return uint256(keccak256(abi.encodePacked(root, ctr)));
    }

    function _handValue(uint8[] memory cards) internal pure returns (uint8 val, bool soft) {
        uint8 aces;
        for (uint i = 0; i < cards.length; i++) {
            uint8 rank = cards[i] % 13;
            uint8 v = rank >= 9 ? 10 : (rank + 1);
            if (rank == 0) aces++;
            val += v;
        }
        soft = false;
        while (aces > 0 && val + 10 <= 21) {
            val += 10;
            soft = true;
            aces--;
        }
    }

    // fallback just in case ETH sent
    receive() external payable {}
}
