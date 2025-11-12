// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title RNGCoordinator
 * @notice On-chain commit–reveal randomness generator for game rounds.
 *         Each round gets one entropy root, from which multiple random values can be derived.
 */
contract RNGCoordinator {
    struct Round {
        bytes32 dealerCommit;
        bytes32 dealerSecret;
        bool dealerRevealed;

        mapping(address => bytes32) playerCommit;
        mapping(address => bytes32) playerSecret;
        mapping(address => bool) playerRevealed;

        address[] players;
        bytes32 entropyRoot;

        uint64 commitDeadline;
        uint64 revealDeadline;
        bool entropyReady;
    }

    mapping(uint256 => Round) private rounds;
    uint256 public currentRoundId;

    event DealerCommitted(uint256 indexed roundId, bytes32 dealerCommit);
    event PlayerCommitted(uint256 indexed roundId, address indexed player, bytes32 playerCommit);
    event DealerRevealed(uint256 indexed roundId, bytes32 dealerSecret);
    event PlayerRevealed(uint256 indexed roundId, address indexed player, bytes32 playerSecret);
    event EntropyReady(uint256 indexed roundId, bytes32 entropyRoot);

    error CommitTooLate();
    error RevealTooEarly();
    error RevealTooLate();
    error AlreadyCommitted();
    error AlreadyRevealed();
    error NotCommitted();
    error NotDealer();
    error EntropyNotReady();

    address public dealer; // could be the BlackjackTable or the house

    constructor(address _dealer) {
        dealer = _dealer;
    }

    modifier onlyDealer() {
        if (msg.sender != dealer) revert NotDealer();
        _;
    }

    // ------------------------------------------------------------
    //  Round lifecycle
    // ------------------------------------------------------------

    function startRound(uint64 commitDuration, uint64 revealDuration) external onlyDealer returns (uint256 roundId) {
        roundId = ++currentRoundId;
        Round storage R = rounds[roundId];
        R.commitDeadline = uint64(block.timestamp + commitDuration);
        R.revealDeadline = uint64(block.timestamp + commitDuration + revealDuration);
    }

    // ------------------------------------------------------------
    //  Commit phase
    // ------------------------------------------------------------

    function dealerCommit(uint256 roundId, bytes32 dealerCommitHash) external onlyDealer {
        Round storage R = rounds[roundId];
        if (block.timestamp > R.commitDeadline) revert CommitTooLate();
        if (R.dealerCommit != 0) revert AlreadyCommitted();

        R.dealerCommit = dealerCommitHash;
        emit DealerCommitted(roundId, dealerCommitHash);
    }

    function playerCommit(uint256 roundId, bytes32 playerCommitHash) external {
        Round storage R = rounds[roundId];
        if (block.timestamp > R.commitDeadline) revert CommitTooLate();
        if (R.playerCommit[msg.sender] != 0) revert AlreadyCommitted();

        R.playerCommit[msg.sender] = playerCommitHash;
        R.players.push(msg.sender);
        emit PlayerCommitted(roundId, msg.sender, playerCommitHash);
    }

    // ------------------------------------------------------------
    //  Reveal phase
    // ------------------------------------------------------------

    function dealerReveal(uint256 roundId, bytes32 dealerSecret) external onlyDealer {
        Round storage R = rounds[roundId];
        if (block.timestamp < R.commitDeadline) revert RevealTooEarly();
        if (block.timestamp > R.revealDeadline) revert RevealTooLate();
        if (R.dealerRevealed) revert AlreadyRevealed();
        if (keccak256(abi.encodePacked(dealerSecret, roundId)) != R.dealerCommit) revert NotCommitted();

        R.dealerSecret = dealerSecret;
        R.dealerRevealed = true;
        emit DealerRevealed(roundId, dealerSecret);

        _tryFinalize(roundId);
    }

    function playerReveal(uint256 roundId, bytes32 playerSecret) external {
        Round storage R = rounds[roundId];
        if (block.timestamp < R.commitDeadline) revert RevealTooEarly();
        if (block.timestamp > R.revealDeadline) revert RevealTooLate();
        if (R.playerRevealed[msg.sender]) revert AlreadyRevealed();
        if (keccak256(abi.encodePacked(playerSecret, roundId)) != R.playerCommit[msg.sender]) revert NotCommitted();

        R.playerSecret[msg.sender] = playerSecret;
        R.playerRevealed[msg.sender] = true;
        emit PlayerRevealed(roundId, msg.sender, playerSecret);

        _tryFinalize(roundId);
    }

    // ------------------------------------------------------------
    //  Entropy finalization
    // ------------------------------------------------------------

    function _tryFinalize(uint256 roundId) internal {
        Round storage R = rounds[roundId];
        if (R.entropyReady) return;
        if (!R.dealerRevealed) return;

        // finalize early when dealer revealed; player reveals are optional
        bytes32 combined;
        for (uint256 i = 0; i < R.players.length; i++) {
            address p = R.players[i];
            if (R.playerRevealed[p]) {
                combined = keccak256(abi.encodePacked(combined, R.playerSecret[p]));
            }
        }

        R.entropyRoot = keccak256(
            abi.encodePacked(
                R.dealerSecret,
                combined,
                block.prevrandao,
                roundId
            )
        );
        R.entropyReady = true;
        emit EntropyReady(roundId, R.entropyRoot);
    }

    // ------------------------------------------------------------
    //  Random number derivation
    // ------------------------------------------------------------

    function getEntropyRoot(uint256 roundId) public view returns (bytes32) {
        Round storage R = rounds[roundId];
        if (!R.entropyReady) revert EntropyNotReady();
        return R.entropyRoot;
    }

    function randomWord(uint256 roundId, uint256 counter) public view returns (uint256) {
        bytes32 root = getEntropyRoot(roundId);
        return uint256(keccak256(abi.encodePacked(root, counter)));
    }

    // ------------------------------------------------------------
    //  Helper for external game contracts
    // ------------------------------------------------------------

    function randomWithin(
        uint256 roundId,
        uint256 counter,
        uint256 range
    ) external view returns (uint256) {
        require(range > 0, "range=0");
        return randomWord(roundId, counter) % range;
    }
}
