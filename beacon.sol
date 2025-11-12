// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * 1. A committee of a fixed initial size `n` is established.
 * 2. Members must deposit a fixed amount of Ether to join.
 * 3. The contract runs in continuous rounds (Commit Phase -> Reveal Phase -> Finalize).
 * 4. Commit Phase: Active members submit a hash (commitment) of a secret value.
 * 5. Reveal Phase: Active members reveal their secret value and a salt.
 * 6. Slashing:
 * - Members who are active but fail to commit are slashed and removed.
 * - Members who commit but fail to reveal a valid secret are slashed and removed.
 * 7. Finalize: The joint random value is computed by hashing all validly
 * revealed secrets. The number of participants is recorded. A new round begins.
 */

contract RandomBeacon {
    
    //Committee Member Status
    enum MemberStatus {
        None,
        Active,
        Slashed
    }

    //Round Phases
    enum Phase {
        Commit,
        Reveal
    }

    struct Round {
        // mapping(member => commitment_hash)
        mapping(address => bytes32) commitments;
        // mapping(member => revealed_value)
        mapping(address => bytes32) revealedValues;
        // mapping(member => has_committed)
        mapping(address => bool) hasCommitted;
        // mapping(member => has_revealed)
        mapping(address => bool) hasRevealed;
        // The final computed random value for the round
        bytes32 finalRandomValue;
        // The number of members who successfully contributed
        uint256 numParticipants;
        // Flag to prevent double-finalizing
        bool isFinalized;
    }

    // --- State Variables ---
    address public immutable owner;
    uint256 public immutable initialCommitteeSize;
    uint256 public immutable requiredDeposit;
    address payable public immutable treasury;

    mapping(address => MemberStatus) public memberStatus;
    mapping(address => uint256) public deposits;
    
    address[] public committeeMembers;
    mapping(address => uint256) private memberIndices; 
    uint256 public activeMemberCount;

    // === Round Management ===
    uint256 public currentRound;
    Phase public currentPhase;
    uint256 public currentPhaseStartTime;

    // ===  Duration and Delays
    uint256 public immutable commitDuration;
    uint256 public immutable revealDuration; 
    uint256 public immutable revealDelay; 

    // Fee to access round results
    uint256 public accessFee; 

    //Mapping Round Number to Round Struct
    mapping(uint256 => Round) public rounds;

    // --- Some useful Events ---

    event MemberJoined(address indexed member, uint256 deposit);
    event MemberLeft(address indexed member, uint256 depositReturned);
    event MemberSlashed(address indexed member, uint256 amountSlashed);
    event RoundStarted(uint256 indexed round);
    event RoundFinalized(uint256 indexed round, uint256 participants, bytes32 beaconValue);

    // -- Constructor ---
    constructor(
        uint256 _n,
        uint256 _depositInWei,
        uint256 _commitDurationInSeconds,
        uint256 _revealDurationInSeconds,
        uint256 _revealDelayInSeconds,
        address payable _treasury,
        uint256 _accessFeeInWei
    ) {
        require(_n > 0, "Committee size must be > 0");
        require(_depositInWei > 0, "Deposit must be > 0");
        require(_treasury != address(0), "Treasury cannot be zero address");

        // Initialize according to the given values
        owner = msg.sender;
        initialCommitteeSize = _n;
        requiredDeposit = _depositInWei;
        commitDuration = _commitDurationInSeconds;
        revealDuration = _revealDurationInSeconds;
        revealDelay = _revealDelayInSeconds;
        treasury = _treasury;
        accessFee = _accessFeeInWei;

        // Prepare reasonable initial values
        currentRound = 0;
        currentPhase = Phase.Commit;
    }

    // --- Owner Functions ---

    function setAccessFee(uint256 _newFee) external {
        require(msg.sender == owner, "Only owner");
        accessFee = _newFee;
    }

    // --- Join and Leave Committee ---

    //Joining is possible during commit-phase only
    function joinCommittee() external payable {
       // Check deposit and that member status is none
       // ...
       require(memberStatus[msg.sender] == MemberStatus.None,"member status is already set");
        // Prevent joining during reveal phase, which would cause immediate slashing
        // ...
        require();
        // Make sure there is time left too post the commitment in this round
        // ...

        // ==== Remaining code is already there ===
        // Add member
        memberStatus[msg.sender] = MemberStatus.Active;
        deposits[msg.sender] = msg.value;
        activeMemberCount++;

        // Add to array and index map.
        memberIndices[msg.sender] = committeeMembers.length;
        committeeMembers.push(msg.sender);

        emit MemberJoined(msg.sender, msg.value);

        // If committee is above the threshold, automatically kick it off.
        if (activeMemberCount == initialCommitteeSize && currentRound == 0) {
            _startCommitPhase(1);
        }
    }

    // Leaving a committee can be done during a commit phase - unless already commmitted.
    function leaveCommittee() external {
       //Check that member is active with the helper function
       //...

       // Must be a commit phase and not committed yet (this is inferred via the round struct)
       //...      
    

        // === Remaining Code already there === 
        uint256 memberDeposit = deposits[msg.sender];
        // 1. Update status to None (allowing them to rejoin later)
        memberStatus[msg.sender] = MemberStatus.None;
        deposits[msg.sender] = 0;
        activeMemberCount--;

        // 2. Remove from committeeMembers array
        _removeMemberFromCommitteeArray(msg.sender);
        emit MemberLeft(msg.sender, memberDeposit);

        // 3. Transfer deposit back to the member
        (bool success, ) = payable(msg.sender).call{value: memberDeposit}("");
        require(success, "Deposit transfer failed");
    }


    // --- Committing a value by an active member ---
    function commit(bytes32 _commitment) external {
       // Checks:
       // Member must be active
       // Phase must be commit
       // Not too late
       // Only one commitment

        //...

        
        // Update round.commitments and round.hasCommitted
        //...
    }


    // --- Reveal Phase ---
    function startRevealPhase() external {
       // Check: Phase is commmit and the time is up
       //...

        // === Remaining code is already here ====
        currentPhase = Phase.Reveal;
        currentPhaseStartTime = block.timestamp;
    }

    // --- Reveal value ---
    function reveal(bytes32 _value, bytes32 _salt) external {
        // === We give most of the function already from here ==== 
        _checkActiveMember(msg.sender);
        require(currentPhase == Phase.Reveal, "Not in reveal phase");
        require(
            block.timestamp <= currentPhaseStartTime + revealDuration,
            "Reveal phase is over"
        );

        Round storage round = rounds[currentRound];
        require(round.hasCommitted[msg.sender], "Member did not commit");
        require(!round.hasRevealed[msg.sender], "Member has already revealed");

        bytes32 commitment = round.commitments[msg.sender];
        bytes32 calculatedHash = keccak256(abi.encodePacked(_value, _salt));
        // === until here === 

        // IMPLEMENT THE MAIN VERIFICATION TASK HERE
        //...
        
        // === Remaining code is given ====
        round.revealedValues[msg.sender] = _value;
        round.hasRevealed[msg.sender] = true;
    }

    // --- Finalize round, calculate combined value (the beacon value) and start with next round ---
    function finalizeRound() external {
        require(currentPhase == Phase.Reveal, "Not in reveal phase");
        require(
            block.timestamp > currentPhaseStartTime + revealDuration,
            "Reveal phase not yet over"
        );

        Round storage round = rounds[currentRound];
        require(!round.isFinalized, "Round already finalized");

        bytes32 combinedValue = 0;
        uint256 participants = 0;

        // We check each commmittee member whether it acted correctly.
        // We iterate from back to front of the array because of the efficient way we remove dishonest members (using pop())
        for (int256 i = int256(committeeMembers.length) - 1; i >= 0; i--) {
            address member = committeeMembers[uint256(i)];

            // === ADD an IF-ELSE-IF-ELSE CLAUSE HERE =====
            // 1. if Active member did not commit, then slash
           
            // 2. if Active member did not reveal, then slash
           
            // 3. if Member participated correctly
              // Update combined value like "combinedValue = keccak256(abi.encodePacked(combinedValue, round.revealedValues[member])"
              // Increase (honest) participant count

        }

        // IMPLEMENT remaining tteps:
        // - store round results: round.finalRandomValue, round.numParticipants, round.isFinalized

        // - add an event when the round is done using "emit RoundFinalized(currentRound, participants, combinedValue);"

        // Start next round using the helper function  _startCommitPhase
    }

    // ==== From here, things are given and don't have to be modified ====
    // --- Helper Functions ---

    // Start round with the commit phase
    function _startCommitPhase(uint256 _roundNumber) internal {
        currentRound = _roundNumber;
        currentPhase = Phase.Commit;
        currentPhaseStartTime = block.timestamp;
        emit RoundStarted(currentRound);

    }

    // Slashing  logic
    function _slash(address _member) internal {
        if (memberStatus[_member] != MemberStatus.Active) {
            return;
        }

        uint256 memberDeposit = deposits[_member];
        
        // 1. Update status and clear deposit
        memberStatus[_member] = MemberStatus.Slashed;
        deposits[_member] = 0;
        activeMemberCount--;

        // 2. Remove from committeeMembers array in O(1)
        _removeMemberFromCommitteeArray(_member);
        
        // 3. Transfer funds to treasury
        (bool success, ) = treasury.call{value: memberDeposit}("");
        require(success, "Slash transfer failed");

        emit MemberSlashed(_member, memberDeposit);
    }

    // Quick helper
    function _checkActiveMember(address _sender) internal view {
        require(
            memberStatus[_sender] == MemberStatus.Active,
            "Sender is not an active member"
        );
    }

    // --- A Gas-Efficient Way of removing someone from an arry ---
    function _removeMemberFromCommitteeArray(address _member) internal {

        uint256 indexToClear = memberIndices[_member];
        address lastMember = committeeMembers[committeeMembers.length - 1];

        // Move the last member into the leaving member's slot
        committeeMembers[indexToClear] = lastMember;
        // Update the index of the moved member
        memberIndices[lastMember] = indexToClear; 

        // Shrink the array
        committeeMembers.pop();
        delete memberIndices[_member]; // Clear the index of the leaving member
    }


    // --- Main Service Function to other contracts ---

   // Obtain the beacon values
    function getRoundResult(
        uint256 _roundNumber
    ) external payable returns (bytes32 finalRandomValue, uint256 participants) {
        require(
            msg.value == accessFee,
            "Incorrect access fee sent"
        );
        require(
            rounds[_roundNumber].isFinalized,
            "Round not yet finalized"
        );

        // Transfer the fee to the treasury
        if (accessFee > 0) {
            (bool success, ) = treasury.call{value: msg.value}("");
            require(success, "Fee transfer failed");
        }

        return (
            rounds[_roundNumber].finalRandomValue,
            rounds[_roundNumber].numParticipants
        );
    }
}