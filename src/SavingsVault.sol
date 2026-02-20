// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title SavingsVault
 * @notice A yield vault that accepts USDC deposits, accrues simulated yield
 *         based on time elapsed, and splits harvested yield between the user
 *         and an agent wallet (management fee).
 */
contract SavingsVault is Ownable {
    using SafeERC20 for IERC20;

    // -----------------------------------------------------------------------
    //  State
    // -----------------------------------------------------------------------

    IERC20 public immutable usdc;
    address public agentWallet;
    uint256 public managementFeeBps; // max 1000 (10%)
    uint256 public annualYieldBps;

    struct UserInfo {
        uint256 deposits;
        uint256 pendingYield;
        uint256 lastDripTimestamp;
    }

    mapping(address => UserInfo) public users;

    // -----------------------------------------------------------------------
    //  Events
    // -----------------------------------------------------------------------

    event Deposited(address indexed user, uint256 amount);
    event Dripped(address indexed user, uint256 yieldAccrued);
    event Harvested(address indexed user, uint256 userAmount, uint256 feeAmount);

    // -----------------------------------------------------------------------
    //  Errors
    // -----------------------------------------------------------------------

    error ZeroAmount();
    error FeeTooHigh();
    error NoPendingYield();

    // -----------------------------------------------------------------------
    //  Constructor
    // -----------------------------------------------------------------------

    /**
     * @param _usdc USDC token address.
     * @param _agentWallet Address that receives the management fee portion.
     * @param _managementFeeBps Management fee in basis points (max 1000 = 10%).
     * @param _annualYieldBps Annual yield in basis points (e.g. 5000 = 50%).
     */
    constructor(
        address _usdc,
        address _agentWallet,
        uint256 _managementFeeBps,
        uint256 _annualYieldBps
    ) Ownable(msg.sender) {
        if (_managementFeeBps > 1000) revert FeeTooHigh();

        usdc = IERC20(_usdc);
        agentWallet = _agentWallet;
        managementFeeBps = _managementFeeBps;
        annualYieldBps = _annualYieldBps;
    }

    // -----------------------------------------------------------------------
    //  User-facing
    // -----------------------------------------------------------------------

    /**
     * @notice Deposit USDC into the vault. Caller must have approved this contract.
     * @param amount Amount of USDC to deposit (6-decimal units).
     */
    function deposit(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();

        // Drip any accrued yield before changing the deposit balance.
        _drip(msg.sender);

        usdc.safeTransferFrom(msg.sender, address(this), amount);
        users[msg.sender].deposits += amount;

        emit Deposited(msg.sender, amount);
    }

    /**
     * @notice Accrue simulated yield for a user based on time elapsed.
     *         yield = deposits * annualYieldBps / 10000 * elapsed / 365 days
     * @param user The user address to drip for.
     */
    function drip(address user) external {
        _drip(user);
    }

    /**
     * @notice Harvest pending yield for a user. The management fee portion goes
     *         to agentWallet; the rest goes to the user.
     * @param user The user address to harvest for.
     */
    function harvest(address user) external {
        _drip(user);

        uint256 pending = users[user].pendingYield;
        if (pending == 0) revert NoPendingYield();

        users[user].pendingYield = 0;

        uint256 fee = (pending * managementFeeBps) / 10000;
        uint256 userAmount = pending - fee;

        if (fee > 0) {
            usdc.safeTransfer(agentWallet, fee);
        }
        if (userAmount > 0) {
            usdc.safeTransfer(user, userAmount);
        }

        emit Harvested(user, userAmount, fee);
    }

    /**
     * @notice View the current pending yield for a user (includes un-dripped yield).
     * @param user The user address.
     * @return The pending yield amount in USDC (6-decimal units).
     */
    function pendingYield(address user) external view returns (uint256) {
        UserInfo memory info = users[user];
        uint256 accrued = info.pendingYield;

        if (info.deposits > 0 && info.lastDripTimestamp > 0) {
            uint256 elapsed = block.timestamp - info.lastDripTimestamp;
            uint256 newYield = (info.deposits * annualYieldBps * elapsed) / (10000 * 365 days);
            accrued += newYield;
        }

        return accrued;
    }

    // -----------------------------------------------------------------------
    //  Owner / Funding
    // -----------------------------------------------------------------------

    /**
     * @notice Fund the vault with USDC to cover yield payouts.
     * @param amount Amount of USDC to transfer into the vault.
     */
    function fund(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        usdc.safeTransferFrom(msg.sender, address(this), amount);
    }

    /**
     * @notice Update the agent wallet address.
     * @param _agentWallet New agent wallet address.
     */
    function setAgentWallet(address _agentWallet) external onlyOwner {
        agentWallet = _agentWallet;
    }

    /**
     * @notice Update the management fee (max 1000 bps = 10%).
     * @param _managementFeeBps New fee in basis points.
     */
    function setManagementFeeBps(uint256 _managementFeeBps) external onlyOwner {
        if (_managementFeeBps > 1000) revert FeeTooHigh();
        managementFeeBps = _managementFeeBps;
    }

    /**
     * @notice Update the annual yield in basis points.
     * @param _annualYieldBps New annual yield bps.
     */
    function setAnnualYieldBps(uint256 _annualYieldBps) external onlyOwner {
        annualYieldBps = _annualYieldBps;
    }

    // -----------------------------------------------------------------------
    //  Internal
    // -----------------------------------------------------------------------

    function _drip(address user) internal {
        UserInfo storage info = users[user];

        if (info.deposits > 0 && info.lastDripTimestamp > 0) {
            uint256 elapsed = block.timestamp - info.lastDripTimestamp;
            if (elapsed > 0) {
                uint256 yieldAmount = (info.deposits * annualYieldBps * elapsed) / (10000 * 365 days);
                info.pendingYield += yieldAmount;
                emit Dripped(user, yieldAmount);
            }
        }

        info.lastDripTimestamp = block.timestamp;
    }
}
