// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {InvoiceNFT} from "../../src/InvoiceNFT.sol";
import {FactorMarket} from "../../src/FactorMarket.sol";
import {SettlementRouter} from "../../src/SettlementRouter.sol";
import {RiskScorer} from "../../src/RiskScorer.sol";
import {TrainedWeights} from "../TrainedWeights.sol";

interface IMintableUSD {
    function configureMinter(address minter, uint256 allowance) external;
    function mint(address to, uint256 amount) external;
}

/// @notice Fork test: full FactorFlow flow against the REAL tUSD8 on a local
///         fork of Aevum testnet (chain 44005 -> fork 440050).
///         Run: forge test --match-path 'test/fork/*' --fork-url https://rpc-test.qday.info
///         No funds needed — the test impersonates tUSD8's master minter
///         (kit pattern: `make deal` does the same on a fork).
contract AevumForkTest is Test {
    address internal constant TUSD8 = 0x456569838f1d43009A91ebA4263147Afd7233483;
    // tUSD8 master minter (from the starter kit Makefile).
    address internal constant TUSD8_MM = 0x4d4b7031D35B74215bebe33F6AF6e682Ea99d0b1;

    RiskScorer internal scorer;
    InvoiceNFT internal nft;
    FactorMarket internal market;
    SettlementRouter internal router;

    address internal merchant = makeAddr("merchant");
    address internal payer = makeAddr("payer");
    address internal funder = makeAddr("funder");

    uint256 internal constant AMOUNT = 100_000_000; // 100 tUSD8

    function setUp() public {
        scorer = new RiskScorer(TrainedWeights.W1(), TrainedWeights.B1(), TrainedWeights.W2(), TrainedWeights.B2());
        nft = new InvoiceNFT();
        market = new FactorMarket(IERC20(TUSD8), nft, scorer);
        router = new SettlementRouter(IERC20(TUSD8), nft, scorer);
        nft.setOperator(address(market), true);
        nft.setOperator(address(router), true);
        nft.setRiskScorer(scorer);
        scorer.setRecorder(address(nft), true);
        scorer.setRecorder(address(router), true);

        // Mint real tUSD8 on the fork via the master minter (prank only the
        // configureMinter call; the mints themselves run as this contract).
        vm.prank(TUSD8_MM);
        IMintableUSD(TUSD8).configureMinter(address(this), 1_000_000_000_000);
        IMintableUSD(TUSD8).mint(funder, 1_000_000_000); // 1_000 tUSD8
        IMintableUSD(TUSD8).mint(payer, 1_000_000_000);
    }

    function testForkFullFlowRealTusd8() public {
        // 1. Merchant issues a 100 tUSD8 invoice, due in 30 days.
        vm.prank(merchant);
        uint256 id = nft.issueInvoice(payer, AMOUNT, uint64(block.timestamp + 30 days), "INV-FORK-001");
        assertEq(nft.ownerOf(id), merchant);

        // 2. Merchant lists it.
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);

        // 3. Funder quotes + buys at the transparent discount.
        (uint256 price, uint256 discountBps, uint256 riskScore) = market.quote(id);
        assertGt(price, 0);
        assertLt(price, AMOUNT);
        assertGe(discountBps, 200);
        assertLe(discountBps, 3_000);
        vm.prank(funder);
        IERC20(TUSD8).approve(address(market), price);
        vm.prank(funder);
        market.buy(id);
        assertEq(nft.ownerOf(id), funder);

        // 4. Payer settles the full 100 tUSD8 to the funder (current holder).
        uint256 funderBefore = IERC20(TUSD8).balanceOf(funder);
        vm.warp(block.timestamp + 10 days);
        vm.prank(payer);
        IERC20(TUSD8).approve(address(router), AMOUNT);
        vm.prank(payer);
        router.settle(id);
        assertEq(IERC20(TUSD8).balanceOf(funder), funderBefore + AMOUNT);
        assertEq(uint256(nft.invoiceOf(id).status), uint256(InvoiceNFT.Status.Settled));
        emit log_named_uint("fork price paid (tUSD8 base units)", price);
        emit log_named_uint("fork funder profit (tUSD8 base units)", AMOUNT - price);
        emit log_named_uint("fork risk score", riskScore);
    }

    function testForkTusd8Metadata() public view {
        assertEq(IERC20Metadata(TUSD8).decimals(), 6);
        assertEq(IERC20Metadata(TUSD8).name(), "tUSD8");
    }
}
