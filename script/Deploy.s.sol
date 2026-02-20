// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "../src/MockUSDC.sol";
import "../src/HedgeToken.sol";
import "../src/HedgeRouter.sol";
import "../src/SavingsVault.sol";

/**
 * @title Deploy
 * @notice Foundry deployment script for the Savings Agent contracts.
 *         Deploys MockUSDC, HedgeRouter, 3 HedgeTokens, and SavingsVault.
 *         Seeds the deployer, router, and vault with MockUSDC for testing.
 *
 * Usage:
 *   forge script script/Deploy.s.sol --rpc-url https://sepolia.base.org --broadcast
 */
contract Deploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        vm.startBroadcast(deployerPrivateKey);

        // -----------------------------------------------------------------
        // 1. Deploy MockUSDC
        // -----------------------------------------------------------------
        MockUSDC usdc = new MockUSDC();
        console.log("MockUSDC deployed at:", address(usdc));

        // -----------------------------------------------------------------
        // 2. Deploy HedgeRouter
        // -----------------------------------------------------------------
        HedgeRouter router = new HedgeRouter(address(usdc));
        console.log("HedgeRouter deployed at:", address(router));

        // -----------------------------------------------------------------
        // 3. Deploy 3 HedgeTokens
        // -----------------------------------------------------------------
        HedgeToken reHedge = new HedgeToken(
            "Real Estate Hedge",
            "RE-HEDGE",
            address(router)
        );
        console.log("RE-HEDGE deployed at:", address(reHedge));

        HedgeToken spHedge = new HedgeToken(
            "Equity Hedge",
            "SP-HEDGE",
            address(router)
        );
        console.log("SP-HEDGE deployed at:", address(spHedge));

        HedgeToken bondHedge = new HedgeToken(
            "Bond Hedge",
            "BOND-HEDGE",
            address(router)
        );
        console.log("BOND-HEDGE deployed at:", address(bondHedge));

        // -----------------------------------------------------------------
        // 4. Deploy SavingsVault
        //    - agentWallet = deployer
        //    - managementFeeBps = 200 (2%)
        //    - annualYieldBps = 5000 (50% for demo)
        // -----------------------------------------------------------------
        SavingsVault vault = new SavingsVault(
            address(usdc),
            deployer,
            200,
            5000
        );
        console.log("SavingsVault deployed at:", address(vault));

        // -----------------------------------------------------------------
        // 5. Add all 3 tokens to router at 1_000_000 (1 USDC per token)
        // -----------------------------------------------------------------
        router.addToken(address(reHedge), 1_000_000);
        router.addToken(address(spHedge), 1_000_000);
        router.addToken(address(bondHedge), 1_000_000);
        console.log("All hedge tokens added to router at 1 USDC each");

        // -----------------------------------------------------------------
        // 6. Mint 100,000 MockUSDC to deployer for testing
        //    (100_000 * 1e6 = 100_000_000_000)
        // -----------------------------------------------------------------
        usdc.mint(deployer, 100_000 * 1e6);
        console.log("Minted 100,000 USDC to deployer");

        // -----------------------------------------------------------------
        // 7. Fund router with 10,000 MockUSDC
        // -----------------------------------------------------------------
        usdc.approve(address(router), 10_000 * 1e6);
        router.fund(10_000 * 1e6);
        console.log("Funded router with 10,000 USDC");

        // -----------------------------------------------------------------
        // 8. Fund vault with 10,000 MockUSDC
        // -----------------------------------------------------------------
        usdc.approve(address(vault), 10_000 * 1e6);
        vault.fund(10_000 * 1e6);
        console.log("Funded vault with 10,000 USDC");

        vm.stopBroadcast();

        // -----------------------------------------------------------------
        // Summary
        // -----------------------------------------------------------------
        console.log("---------------------------------------------");
        console.log("Deployment complete!");
        console.log("MockUSDC:       ", address(usdc));
        console.log("HedgeRouter:    ", address(router));
        console.log("RE-HEDGE:       ", address(reHedge));
        console.log("SP-HEDGE:       ", address(spHedge));
        console.log("BOND-HEDGE:     ", address(bondHedge));
        console.log("SavingsVault:   ", address(vault));
        console.log("---------------------------------------------");
    }
}
