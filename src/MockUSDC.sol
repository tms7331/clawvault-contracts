// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title MockUSDC
 * @notice A simple ERC-20 mock USDC token for Anvil local testing.
 *         6 decimals (like real USDC). Has a public mint() function anyone can call.
 */
contract MockUSDC is ERC20, Ownable {
    constructor() ERC20("USD Coin", "USDC") Ownable(msg.sender) {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    /**
     * @notice Public mint function - anyone can call (for testing purposes).
     * @param to The address to mint tokens to.
     * @param amount The amount of tokens to mint (in 6-decimal units).
     */
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}
