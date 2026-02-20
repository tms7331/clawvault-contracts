// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title HedgeToken
 * @notice An ERC-20 token with 18 decimals. Only the designated router address
 *         can call mint() and burn(). Owner can update the router address.
 */
contract HedgeToken is ERC20, Ownable {
    address public router;

    error OnlyRouter();

    modifier onlyRouter() {
        if (msg.sender != router) revert OnlyRouter();
        _;
    }

    /**
     * @param _name Token name (e.g. "Real Estate Hedge").
     * @param _symbol Token symbol (e.g. "RE-HEDGE").
     * @param _router The router address authorised to mint and burn.
     */
    constructor(
        string memory _name,
        string memory _symbol,
        address _router
    ) ERC20(_name, _symbol) Ownable(msg.sender) {
        router = _router;
    }

    /**
     * @notice Mint tokens. Only callable by the router.
     * @param to Recipient address.
     * @param amount Amount to mint (18-decimal units).
     */
    function mint(address to, uint256 amount) external onlyRouter {
        _mint(to, amount);
    }

    /**
     * @notice Burn tokens. Only callable by the router.
     * @param from Address to burn from.
     * @param amount Amount to burn (18-decimal units).
     */
    function burn(address from, uint256 amount) external onlyRouter {
        _burn(from, amount);
    }

    /**
     * @notice Owner can update the router address.
     * @param _router New router address.
     */
    function setRouter(address _router) external onlyOwner {
        router = _router;
    }
}
