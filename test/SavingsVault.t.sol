// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/MockUSDC.sol";
import "../src/HedgeToken.sol";
import "../src/HedgeRouter.sol";
import "../src/SavingsVault.sol";

/**
 * @title SavingsVaultTest
 * @notice Basic Foundry tests for SavingsVault and HedgeRouter.
 */
contract SavingsVaultTest is Test {
    MockUSDC usdc;
    HedgeRouter router;
    HedgeToken reHedge;
    SavingsVault vault;

    address deployer = address(this);
    address user = address(0xBEEF);
    address agentWallet = address(0xA6E1);

    uint256 constant MANAGEMENT_FEE_BPS = 200; // 2%
    uint256 constant ANNUAL_YIELD_BPS = 5000; // 50%

    function setUp() public {
        // Deploy contracts
        usdc = new MockUSDC();
        router = new HedgeRouter(address(usdc));

        reHedge = new HedgeToken("Real Estate Hedge", "RE-HEDGE", address(router));
        router.addToken(address(reHedge), 1_000_000); // 1 USDC per token

        vault = new SavingsVault(
            address(usdc),
            agentWallet,
            MANAGEMENT_FEE_BPS,
            ANNUAL_YIELD_BPS
        );

        // Mint USDC to user for testing
        usdc.mint(user, 100_000 * 1e6);

        // Fund router with USDC for sell liquidity
        usdc.mint(address(this), 50_000 * 1e6);
        usdc.approve(address(router), 50_000 * 1e6);
        router.fund(50_000 * 1e6);

        // Fund vault with USDC to cover yield payouts
        usdc.mint(address(this), 50_000 * 1e6);
        usdc.approve(address(vault), 50_000 * 1e6);
        vault.fund(50_000 * 1e6);
    }

    // -----------------------------------------------------------------------
    //  SavingsVault: Deposit
    // -----------------------------------------------------------------------

    function test_deposit() public {
        uint256 depositAmount = 1_000 * 1e6; // 1,000 USDC

        vm.startPrank(user);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount);
        vm.stopPrank();

        (uint256 deposits, , ) = vault.users(user);
        assertEq(deposits, depositAmount, "Deposit amount should match");
        assertEq(
            usdc.balanceOf(address(vault)),
            50_000 * 1e6 + depositAmount,
            "Vault USDC balance should include deposit"
        );
    }

    function test_deposit_revertsOnZero() public {
        vm.startPrank(user);
        usdc.approve(address(vault), 1e6);
        vm.expectRevert(SavingsVault.ZeroAmount.selector);
        vault.deposit(0);
        vm.stopPrank();
    }

    // -----------------------------------------------------------------------
    //  SavingsVault: Drip accrues yield over time
    // -----------------------------------------------------------------------

    function test_drip_accruesYield() public {
        uint256 depositAmount = 10_000 * 1e6; // 10,000 USDC

        vm.startPrank(user);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount);
        vm.stopPrank();

        // Warp forward 365 days (1 year)
        vm.warp(block.timestamp + 365 days);

        // Drip to accrue yield
        vault.drip(user);

        // Expected yield = 10_000 * 1e6 * 5000 / 10000 * 365 days / 365 days
        //                = 10_000 * 1e6 * 0.5
        //                = 5_000 * 1e6
        uint256 pending = vault.pendingYield(user);
        assertEq(pending, 5_000 * 1e6, "Pending yield should be 50% of deposit after 1 year");
    }

    function test_drip_partialYear() public {
        uint256 depositAmount = 10_000 * 1e6; // 10,000 USDC

        vm.startPrank(user);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount);
        vm.stopPrank();

        // Warp forward 182.5 days (~half a year)
        vm.warp(block.timestamp + 182.5 days);

        vault.drip(user);

        // Expected yield ~ 10_000 * 1e6 * 5000 / 10000 * 182.5 days / 365 days
        //               = 5_000_000_000 * 15_768_000 / 31_536_000
        //               = 2_500_000_000 (approximately)
        uint256 pending = vault.pendingYield(user);
        assertEq(pending, 2_500 * 1e6, "Pending yield should be ~25% of deposit after half a year");
    }

    // -----------------------------------------------------------------------
    //  SavingsVault: Harvest splits yield
    // -----------------------------------------------------------------------

    function test_harvest_splitsYield() public {
        uint256 depositAmount = 10_000 * 1e6;

        vm.startPrank(user);
        usdc.approve(address(vault), depositAmount);
        vault.deposit(depositAmount);
        vm.stopPrank();

        // Warp 1 year
        vm.warp(block.timestamp + 365 days);

        uint256 userBalanceBefore = usdc.balanceOf(user);
        uint256 agentBalanceBefore = usdc.balanceOf(agentWallet);

        // Harvest
        vault.harvest(user);

        uint256 totalYield = 5_000 * 1e6; // 50% of 10,000
        uint256 expectedFee = (totalYield * MANAGEMENT_FEE_BPS) / 10000; // 2% of yield = 100 USDC
        uint256 expectedUserYield = totalYield - expectedFee; // 4,900 USDC

        assertEq(
            usdc.balanceOf(user) - userBalanceBefore,
            expectedUserYield,
            "User should receive yield minus fee"
        );
        assertEq(
            usdc.balanceOf(agentWallet) - agentBalanceBefore,
            expectedFee,
            "Agent wallet should receive the fee"
        );

        // Pending yield should be zero after harvest
        assertEq(vault.pendingYield(user), 0, "Pending yield should be 0 after harvest");
    }

    function test_harvest_revertsNoPending() public {
        vm.expectRevert(SavingsVault.NoPendingYield.selector);
        vault.harvest(user);
    }

    // -----------------------------------------------------------------------
    //  HedgeRouter: Buy and Sell round-trip
    // -----------------------------------------------------------------------

    function test_buyHedge() public {
        uint256 usdcAmount = 100 * 1e6; // 100 USDC

        vm.startPrank(user);
        usdc.approve(address(router), usdcAmount);
        router.buyHedge(address(reHedge), usdcAmount);
        vm.stopPrank();

        // At price 1_000_000 (1 USDC), 100 USDC should buy 100 hedge tokens (18 dec)
        uint256 expectedHedge = 100 * 1e18;
        assertEq(
            reHedge.balanceOf(user),
            expectedHedge,
            "User should receive 100 hedge tokens"
        );
    }

    function test_sellHedge() public {
        uint256 usdcAmount = 100 * 1e6;

        vm.startPrank(user);
        usdc.approve(address(router), usdcAmount);
        router.buyHedge(address(reHedge), usdcAmount);

        uint256 hedgeBalance = reHedge.balanceOf(user);
        uint256 usdcBefore = usdc.balanceOf(user);

        router.sellHedge(address(reHedge), hedgeBalance);
        vm.stopPrank();

        uint256 usdcAfter = usdc.balanceOf(user);
        assertEq(
            usdcAfter - usdcBefore,
            usdcAmount,
            "User should recover the same USDC amount"
        );
        assertEq(reHedge.balanceOf(user), 0, "User hedge balance should be 0");
    }

    function test_buyAndSell_roundTrip() public {
        uint256 usdcAmount = 500 * 1e6; // 500 USDC
        uint256 initialBalance = usdc.balanceOf(user);

        vm.startPrank(user);

        // Buy
        usdc.approve(address(router), usdcAmount);
        router.buyHedge(address(reHedge), usdcAmount);

        uint256 hedgeBalance = reHedge.balanceOf(user);
        assertGt(hedgeBalance, 0, "Should have hedge tokens after buy");

        // Sell all
        router.sellHedge(address(reHedge), hedgeBalance);

        vm.stopPrank();

        // At the same price, round-trip should be lossless
        assertEq(
            usdc.balanceOf(user),
            initialBalance,
            "Round-trip should return the same USDC"
        );
        assertEq(reHedge.balanceOf(user), 0, "Should have 0 hedge tokens after sell");
    }

    function test_buyHedge_unsupportedToken() public {
        HedgeToken fakeToken = new HedgeToken("Fake", "FAKE", address(router));

        vm.startPrank(user);
        usdc.approve(address(router), 1e6);
        vm.expectRevert(HedgeRouter.TokenNotSupported.selector);
        router.buyHedge(address(fakeToken), 1e6);
        vm.stopPrank();
    }
}
