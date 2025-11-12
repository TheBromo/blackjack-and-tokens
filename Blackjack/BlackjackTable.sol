// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title BankTreasury (ETH)
 * @notice Holds house bankroll, authorizes Blackjack tables, sets risk limits,
 *         supplies/recalls ETH float, and receives table fees.
 * @dev
 *  - Bankroll is native ETH stored here.
 *  - "Float" is ETH sent out to tables to fund payouts during rounds.
 *  - "Exposure" is reported by tables to cap risk (does not move ETH).
 *  - Tables must be pre-authorized by the owner.
 *  - Tables can return unused float by sending ETH to `returnFloat()`.
 *
 * Integrate in your Table:
 *  - On bet acceptance:    bank.lockExposure(delta);
 *  - On settle/close:      bank.releaseExposure(delta);
 *  - When low on balance:  bank.requestFloat(amount);  (pulls ETH from treasury)
 *  - Send fees to treasury immediately:  (payable) bank.depositFee{value: fee}();
 */

contract BankTreasury {
    // -------------------- Ownable (minimal) --------------------
    address public owner;
    event OwnershipTransferred(address indexed prev, address indexed next);
    modifier onlyOwner() {
        require(msg.sender == owner, "NOT_OWNER");
        _;
    }
    constructor() { owner = msg.sender; emit OwnershipTransferred(address(0), msg.sender); }
    function transferOwnership(address next) external onlyOwner {
        require(next != address(0), "ZERO_ADDR");
        emit OwnershipTransferred(owner, next);
        owner = next;
    }

    // -------------------- Reentrancy Guard ---------------------
    uint256 private _guard;
    modifier nonReentrant() {
        require(_guard == 0, "REENTRANT");
        _guard = 1; _;
        _guard = 0;
    }

    // -------------------- Types & Storage ----------------------
    struct TableConfig {
        bool    allowed;            // authorized table
        uint256 maxExposure;        // hard cap of outstanding liability reported by table
        uint256 floatLimit;         // max ETH float this table may hold concurrently
    }

    // per-table live accounting
    struct TableState {
        uint256 exposure;           // current reported exposure
        uint256 floatOut;           // ETH float currently held by table
        uint256 feesPaid;           // lifetime fees received from this table (for analytics)
    }

    mapping(address => TableConfig) public tableConfig;
    mapping(address => TableState) public tableState;

    // Totals
    uint256 public totalExposure;   // sum of table exposures
    uint256 public totalFloatOut;   // sum of ETH floated out

    // Events
    event TableAuthorized(address indexed table, uint256 maxExposure, uint256 floatLimit);
    event TableUpdated(address indexed table, uint256 maxExposure, uint256 floatLimit, bool allowed);
    event ExposureLocked(address indexed table, uint256 delta, uint256 newExposure, uint256 totalExposure);
    event ExposureReleased(address indexed table, uint256 delta, uint256 newExposure, uint256 totalExposure);
    event FloatRequested(address indexed table, uint256 amount, uint256 tableFloatOut, uint256 totalFloatOut);
    event FloatReturned(address indexed table, uint256 amount, uint256 tableFloatOut, uint256 totalFloatOut);
    event FeeReceived(address indexed table, uint256 amount, uint256 cumulativeFromTable);
    event OwnerDeposit(address indexed from, uint256 amount);
    event OwnerWithdraw(address indexed to, uint256 amount);

    // -------------------- Modifiers ----------------------------
    modifier onlyTable() {
        require(tableConfig[msg.sender].allowed, "TABLE_NOT_AUTH");
        _;
    }

    // -------------------- Bankroll view ------------------------
    /// @notice Total bankroll = ETH held by treasury + ETH floated out to tables.
    function totalBankroll() public view returns (uint256) {
        return address(this).balance + totalFloatOut;
    }

    /// @notice ETH currently available to send out as float.
    function availableForFloat() public view returns (uint256) {
        return address(this).balance;
    }

    // -------------------- Admin: table control -----------------
    function authorizeTable(address table, uint256 maxExposure, uint256 floatLimit) external onlyOwner {
        require(table != address(0), "ZERO_ADDR");
        require(!tableConfig[table].allowed, "ALREADY_AUTH");
        tableConfig[table] = TableConfig({allowed: true, maxExposure: maxExposure, floatLimit: floatLimit});
        emit TableAuthorized(table, maxExposure, floatLimit);
    }

    function updateTable(address table, uint256 maxExposure, uint256 floatLimit, bool allowed) external onlyOwner {
        require(table != address(0), "ZERO_ADDR");
        TableConfig storage cfg = tableConfig[table];
        require(cfg.allowed || allowed, "NOT_AUTHED");
        cfg.maxExposure = maxExposure;
        cfg.floatLimit = floatLimit;
        cfg.allowed = allowed;
        emit TableUpdated(table, maxExposure, floatLimit, allowed);
    }

    // -------------------- Admin: bankroll ops ------------------
    /// @notice Fund the treasury with ETH (owner).
    function depositBankroll() external payable onlyOwner {
        require(msg.value > 0, "NO_VALUE");
        emit OwnerDeposit(msg.sender, msg.value);
    }

    /// @notice Withdraw ETH that is *not* out as float.
    function withdrawBankroll(address payable to, uint256 amount) external onlyOwner nonReentrant {
        require(to != address(0), "ZERO_ADDR");
        require(amount > 0, "ZERO_AMT");
        require(amount <= address(this).balance, "INSUFFICIENT_AVAILABLE"); // cannot withdraw floated ETH
        (bool ok, ) = to.call{value: amount}("");
        require(ok, "WITHDRAW_FAIL");
        emit OwnerWithdraw(to, amount);
    }

    // -------------------- Table: exposure accounting -----------
    /// @notice Table reports an increase of outstanding liability.
    function lockExposure(uint256 delta) external onlyTable {
        if (delta == 0) return;
        TableConfig storage cfg = tableConfig[msg.sender];
        TableState storage st = tableState[msg.sender];

        uint256 newExp = st.exposure + delta;
        require(newExp <= cfg.maxExposure, "EXPOSURE_TABLE_LIMIT");
        st.exposure = newExp;
        totalExposure += delta;

        emit ExposureLocked(msg.sender, delta, newExp, totalExposure);
    }

    /// @notice Table reports a decrease in liability (after settlement/closure).
    function releaseExposure(uint256 delta) external onlyTable {
        if (delta == 0) return;
        TableState storage st = tableState[msg.sender];
        require(delta <= st.exposure, "EXPOSURE_UNDERFLOW");

        st.exposure -= delta;
        totalExposure -= delta;

        emit ExposureReleased(msg.sender, delta, st.exposure, totalExposure);
    }

    // -------------------- Table: float management --------------
    /// @notice Table pulls ETH float (working capital) from the treasury.
    function requestFloat(uint256 amount) external onlyTable nonReentrant {
        require(amount > 0, "ZERO_AMT");
        TableConfig storage cfg = tableConfig[msg.sender];
        TableState storage st = tableState[msg.sender];

        require(st.floatOut + amount <= cfg.floatLimit, "FLOAT_TABLE_LIMIT");
        require(amount <= address(this).balance, "INSUFFICIENT_TREASURY");

        st.floatOut += amount;
        totalFloatOut += amount;

        (bool ok, ) = payable(msg.sender).call{value: amount}("");
        require(ok, "FLOAT_SEND_FAIL");

        emit FloatRequested(msg.sender, amount, st.floatOut, totalFloatOut);
    }

    /// @notice Table returns ETH float. Must send ETH along with the call.
    function returnFloat() external payable onlyTable nonReentrant {
        uint256 amount = msg.value;
        require(amount > 0, "ZERO_AMT");

        TableState storage st = tableState[msg.sender];
        require(amount <= st.floatOut, "RETURN_GT_FLOAT");

        st.floatOut -= amount;
        totalFloatOut -= amount;

        emit FloatReturned(msg.sender, amount, st.floatOut, totalFloatOut);
    }

    // -------------------- Fees -------------------------------
    /// @notice Tables send fee ETH here as they collect it. (Transparent sink.)
    function depositFee() external payable onlyTable {
        require(msg.value > 0, "NO_VALUE");
        TableState storage st = tableState[msg.sender];
        st.feesPaid += msg.value;
        emit FeeReceived(msg.sender, msg.value, st.feesPaid);
    }

    // -------------------- Fallbacks ----------------------------
    receive() external payable {
        // Anyone can top up treasury if desired; owner-only path is depositBankroll().
        // Distinguish fee deposits by calling depositFee().
    }
    fallback() external payable {}
}
