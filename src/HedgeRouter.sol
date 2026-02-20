// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title IMintBurn
 * @notice Interface for hedge tokens that support mint and burn by the router.
 */
interface IMintBurn {
    function mint(address to, uint256 amount) external;
    function burn(address from, uint256 amount) external;
}

/**
 * @title HedgeRouter
 * @notice A swap router that swaps between USDC and hedge tokens at fixed prices.
 *         - buyHedge: takes USDC from user, mints hedge tokens.
 *         - sellHedge: burns hedge tokens from user, sends USDC.
 *         Prices are stored as USDC-per-token with 6-decimal precision
 *         (e.g. 1_000_000 = 1 USDC per hedge token).
 */
contract HedgeRouter is Ownable {
    using SafeERC20 for IERC20;

    // -----------------------------------------------------------------------
    //  State
    // -----------------------------------------------------------------------

    IERC20 public immutable usdc;

    /// @notice Price of each hedge token denominated in USDC (6 decimals).
    /// e.g. 1_000_000 means 1 USDC per token.
    mapping(address => uint256) public prices;

    /// @notice Whether a token has been added to the router.
    mapping(address => bool) public supportedTokens;

    // -----------------------------------------------------------------------
    //  Events
    // -----------------------------------------------------------------------

    event Swapped(
        address indexed user,
        address indexed hedgeToken,
        bool isBuy,
        uint256 usdcAmount,
        uint256 hedgeAmount
    );

    event PriceSet(address indexed hedgeToken, uint256 priceInUsdc);

    // -----------------------------------------------------------------------
    //  Errors
    // -----------------------------------------------------------------------

    error TokenNotSupported();
    error ZeroAmount();
    error ZeroPrice();
    error InsufficientLiquidity();

    // -----------------------------------------------------------------------
    //  Constructor
    // -----------------------------------------------------------------------

    /**
     * @param _usdc USDC token address.
     */
    constructor(address _usdc) Ownable(msg.sender) {
        usdc = IERC20(_usdc);
    }

    // -----------------------------------------------------------------------
    //  Swap functions
    // -----------------------------------------------------------------------

    /**
     * @notice Buy hedge tokens with USDC. The caller must have approved this
     *         contract to spend their USDC.
     *         hedgeAmount = usdcAmount * 1e18 / price
     * @param hedgeToken The hedge token to buy.
     * @param usdcAmount The amount of USDC to spend (6-decimal units).
     */
    function buyHedge(address hedgeToken, uint256 usdcAmount) external {
        if (!supportedTokens[hedgeToken]) revert TokenNotSupported();
        if (usdcAmount == 0) revert ZeroAmount();

        uint256 price = prices[hedgeToken];
        if (price == 0) revert ZeroPrice();

        // hedgeAmount (18 decimals) = usdcAmount (6 decimals) * 1e18 / price (6 decimals)
        uint256 hedgeAmount = (usdcAmount * 1e18) / price;
        if (hedgeAmount == 0) revert ZeroAmount();

        // Transfer USDC from user to this contract (liquidity pool).
        usdc.safeTransferFrom(msg.sender, address(this), usdcAmount);

        // Mint hedge tokens to user.
        IMintBurn(hedgeToken).mint(msg.sender, hedgeAmount);

        emit Swapped(msg.sender, hedgeToken, true, usdcAmount, hedgeAmount);
    }

    /**
     * @notice Sell hedge tokens for USDC.
     *         usdcAmount = hedgeAmount * price / 1e18
     * @param hedgeToken The hedge token to sell.
     * @param hedgeAmount The amount of hedge tokens to sell (18-decimal units).
     */
    function sellHedge(address hedgeToken, uint256 hedgeAmount) external {
        if (!supportedTokens[hedgeToken]) revert TokenNotSupported();
        if (hedgeAmount == 0) revert ZeroAmount();

        uint256 price = prices[hedgeToken];
        if (price == 0) revert ZeroPrice();

        // usdcAmount (6 decimals) = hedgeAmount (18 decimals) * price (6 decimals) / 1e18
        uint256 usdcAmount = (hedgeAmount * price) / 1e18;
        if (usdcAmount == 0) revert ZeroAmount();

        // Check this contract has enough USDC liquidity.
        if (usdc.balanceOf(address(this)) < usdcAmount) revert InsufficientLiquidity();

        // Burn hedge tokens from user.
        IMintBurn(hedgeToken).burn(msg.sender, hedgeAmount);

        // Send USDC to user.
        usdc.safeTransfer(msg.sender, usdcAmount);

        emit Swapped(msg.sender, hedgeToken, false, usdcAmount, hedgeAmount);
    }

    // -----------------------------------------------------------------------
    //  Owner / Admin
    // -----------------------------------------------------------------------

    /**
     * @notice Add a new hedge token with an initial price. Owner only.
     * @param token The hedge token address.
     * @param priceInUsdc Price in USDC (6-decimal units, e.g. 1_000_000 = 1 USDC).
     */
    function addToken(address token, uint256 priceInUsdc) external onlyOwner {
        if (priceInUsdc == 0) revert ZeroPrice();
        supportedTokens[token] = true;
        prices[token] = priceInUsdc;
        emit PriceSet(token, priceInUsdc);
    }

    /**
     * @notice Update the price of a hedge token. Owner only.
     * @param token The hedge token address.
     * @param priceInUsdc New price in USDC (6-decimal units).
     */
    function setPrice(address token, uint256 priceInUsdc) external onlyOwner {
        if (!supportedTokens[token]) revert TokenNotSupported();
        if (priceInUsdc == 0) revert ZeroPrice();
        prices[token] = priceInUsdc;
        emit PriceSet(token, priceInUsdc);
    }

    /**
     * @notice Get the current price of a hedge token.
     * @param hedgeToken The hedge token address.
     * @return The price in USDC (6-decimal units).
     */
    function getPrice(address hedgeToken) external view returns (uint256) {
        return prices[hedgeToken];
    }

    /**
     * @notice Fund the router with USDC for sell-side liquidity.
     *         Anyone can call this.
     * @param amount Amount of USDC to transfer in (6-decimal units).
     */
    function fund(uint256 amount) external {
        if (amount == 0) revert ZeroAmount();
        usdc.safeTransferFrom(msg.sender, address(this), amount);
    }
}
