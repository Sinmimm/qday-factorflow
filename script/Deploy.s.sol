// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {RiskScorer} from "../src/RiskScorer.sol";
import {InvoiceNFT} from "../src/InvoiceNFT.sol";
import {FactorMarket} from "../src/FactorMarket.sol";
import {SettlementRouter} from "../src/SettlementRouter.sol";
import {ECDSASignatureVerifier} from "../src/crypto/ECDSASignatureVerifier.sol";
import {TrainedWeights} from "../test/TrainedWeights.sol";

/// @notice Deploy FactorFlow to Aevum testnet (chain 44005).
///         Usage (deployer key NEVER committed — pass via env):
///           DEPLOYER_KEY=0x... forge script script/Deploy.s.sol \
///             --rpc-url https://rpc-test.qday.info --broadcast --legacy
///         Aevum is Shanghai EVM with legacy transactions: --legacy is required.
///         Explorer contract verification does not work yet — the README lists
///         the deployed addresses + this exact commit instead.
contract DeployFactorFlow is Script {
    address public constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;

    function run() external {
        // Two modes: real deploy with a key, or unlocked-sender deploy on a
        // local fork (kit pattern: throwaway address + anvil_setBalance).
        // DEPLOYER_KEY takes precedence when set.
        if (vm.envOr("DEPLOYER_KEY", uint256(0)) != 0) {
            vm.startBroadcast(vm.envUint("DEPLOYER_KEY"));
        } else {
            vm.startBroadcast(vm.envAddress("DEPLOYER_ADDRESS"));
        }

        RiskScorer scorer =
            new RiskScorer(TrainedWeights.W1(), TrainedWeights.B1(), TrainedWeights.W2(), TrainedWeights.B2());
        InvoiceNFT nft = new InvoiceNFT();
        FactorMarket market = new FactorMarket(IERC20(TUSD8), nft, scorer);
        SettlementRouter router = new SettlementRouter(IERC20(TUSD8), nft, scorer);
        ECDSASignatureVerifier verifier = new ECDSASignatureVerifier();

        nft.setOperator(address(market), true);
        nft.setOperator(address(router), true);
        nft.setRiskScorer(scorer);
        scorer.setRecorder(address(nft), true);
        scorer.setRecorder(address(router), true);

        vm.stopBroadcast();

        console.log("RiskScorer:            ", address(scorer));
        console.log("InvoiceNFT:            ", address(nft));
        console.log("FactorMarket:          ", address(market));
        console.log("SettlementRouter:      ", address(router));
        console.log("ECDSASignatureVerifier:", address(verifier));
        console.log("tUSD8:                 ", TUSD8);

        string memory obj = "deployments";
        string memory json = vm.serializeAddress(obj, "riskScorer", address(scorer));
        json = vm.serializeAddress(obj, "invoiceNft", address(nft));
        json = vm.serializeAddress(obj, "factorMarket", address(market));
        json = vm.serializeAddress(obj, "settlementRouter", address(router));
        json = vm.serializeAddress(obj, "signatureVerifier", address(verifier));
        json = vm.serializeAddress(obj, "tusd8", TUSD8);
        json = vm.serializeUint(obj, "chainId", block.chainid);
        vm.writeJson(json, "./deployments/aevum.json");
    }
}
