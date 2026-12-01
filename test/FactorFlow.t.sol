// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {InvoiceNFT} from "../src/InvoiceNFT.sol";
import {FactorMarket} from "../src/FactorMarket.sol";
import {SettlementRouter} from "../src/SettlementRouter.sol";
import {RiskScorer} from "../src/RiskScorer.sol";
import {TrainedWeights} from "./TrainedWeights.sol";
import {MockUSD8} from "./mocks/MockUSD8.sol";

/// @notice FactorFlow end-to-end tests (unit, no network).
///         tUSD8 has 6 decimals: 100 tUSD8 = 100_000_000 base units.
contract FactorFlowTest is Test {
    MockUSD8 internal token;
    RiskScorer internal scorer;
    InvoiceNFT internal nft;
    FactorMarket internal market;
    SettlementRouter internal router;

    address internal merchant = makeAddr("merchant");
    address internal payer = makeAddr("payer");
    address internal payerRisky = makeAddr("payerRisky");
    address internal funder = makeAddr("funder");

    uint256 internal constant AMOUNT = 100_000_000; // 100 tUSD8
    uint256 internal constant DUE_IN = 30 days;

    function setUp() public {
        token = new MockUSD8();
        scorer = new RiskScorer(TrainedWeights.W1(), TrainedWeights.B1(), TrainedWeights.W2(), TrainedWeights.B2());
        nft = new InvoiceNFT();
        market = new FactorMarket(IERC20(address(token)), nft, scorer);
        router = new SettlementRouter(IERC20(address(token)), nft, scorer);
        nft.setOperator(address(market), true);
        nft.setOperator(address(router), true);
        nft.setRiskScorer(scorer);
        scorer.setRecorder(address(nft), true);
        scorer.setRecorder(address(router), true);
        token.mint(funder, 10_000_000_000); // 10_000 tUSD8
        token.mint(payer, 10_000_000_000);
        token.mint(payerRisky, 10_000_000_000);
    }

    // ---- helpers ----

    function _issue(address payer_, uint256 amount, uint256 dueIn) internal returns (uint256 id) {
        vm.prank(merchant);
        id = nft.issueInvoice(payer_, amount, uint64(block.timestamp + dueIn), "INV-2026-001");
    }

    function _issueListBuy(address payer_, uint256 amount, uint256 dueIn)
        internal
        returns (uint256 id, uint256 price)
    {
        id = _issue(payer_, amount, dueIn);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        (price,,) = market.quote(id);
        vm.prank(funder);
        token.approve(address(market), price);
        vm.prank(funder);
        market.buy(id);
    }

    // ---- InvoiceNFT ----

    function testIssueMintsToMerchantWithCorrectData() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        assertEq(id, 1);
        assertEq(nft.ownerOf(id), merchant);
        InvoiceNFT.Invoice memory inv = nft.invoiceOf(id);
        assertEq(inv.merchant, merchant);
        assertEq(inv.payer, payer);
        assertEq(inv.amount, AMOUNT);
        assertEq(inv.dueDate, uint64(block.timestamp + DUE_IN));
        assertEq(uint256(inv.status), uint256(InvoiceNFT.Status.Issued));
        assertEq(inv.memo, "INV-2026-001");
    }

    function testIssueRevertsZeroAmount() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceNFT.ZeroAmount.selector);
        nft.issueInvoice(payer, 0, uint64(block.timestamp + DUE_IN), "INV-0");
    }

    function testIssueRevertsPastDue() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceNFT.DueDateInPast.selector);
        nft.issueInvoice(payer, AMOUNT, uint64(block.timestamp - 1), "INV-0");
    }

    function testIssueRevertsZeroPayer() public {
        vm.prank(merchant);
        vm.expectRevert(InvoiceNFT.ZeroAddress.selector);
        nft.issueInvoice(address(0), AMOUNT, uint64(block.timestamp + DUE_IN), "INV-0");
    }

    function testSetStatusOnlyOperator() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(funder);
        vm.expectRevert(abi.encodeWithSelector(InvoiceNFT.NotOperator.selector, funder));
        nft.setStatus(id, InvoiceNFT.Status.Listed);
    }

    // ---- FactorMarket quote ----

    function testQuoteFormulaConsistent() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        (uint256 price, uint256 discountBps, uint256 riskScore) = market.quote(id);
        uint256 expectedTimeBps = (DUE_IN * 1_200) / 365 days; // 98
        uint256 expectedRiskBps = (riskScore * 1_500) / 1_000_000;
        assertEq(discountBps, 200 + expectedTimeBps + expectedRiskBps);
        assertEq(price, (AMOUNT * (10_000 - discountBps)) / 10_000);
        assertGt(riskScore, 0);
        assertLt(riskScore, 1_000_000);
        assertLt(price, AMOUNT); // discount > 0
        assertGt(price, (AMOUNT * 7_000) / 10_000); // discount capped at 30%
    }

    function testQuoteDiffersByPayerRisk() public {
        // payerRisky has one default on record -> higher risk score -> lower price.
        scorer.setRecorder(address(this), true);
        scorer.recordOutcome(payerRisky, false);
        uint256 idGood = _issue(payer, AMOUNT, DUE_IN);
        uint256 idRisky = _issue(payerRisky, AMOUNT, DUE_IN);
        (uint256 priceGood,, uint256 scoreGood) = market.quote(idGood);
        (uint256 priceRisky,, uint256 scoreRisky) = market.quote(idRisky);
        assertGt(scoreRisky, scoreGood);
        assertLt(priceRisky, priceGood);
    }

    function testQuoteZeroRiskWhenNoScorer() public {
        FactorMarket marketNoScorer = new FactorMarket(IERC20(address(token)), nft, RiskScorer(address(0)));
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        (uint256 price, uint256 discountBps, uint256 riskScore) = marketNoScorer.quote(id);
        assertEq(riskScore, 0);
        assertEq(discountBps, 200 + (DUE_IN * 1_200) / 365 days);
        assertEq(price, (AMOUNT * (10_000 - discountBps)) / 10_000);
    }

    // ---- FactorMarket list / buy / delist ----

    function testListEscrowsNft() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        assertEq(nft.ownerOf(id), address(market));
        assertEq(uint256(nft.invoiceOf(id).status), uint256(InvoiceNFT.Status.Listed));
        (address seller,) = market.listings(id);
        assertEq(seller, merchant);
    }

    function testListRevertsNotOwner() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(funder);
        vm.expectRevert(abi.encodeWithSelector(FactorMarket.NotInvoiceOwner.selector, funder));
        market.list(id);
    }

    function testListTwiceReverts() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        vm.prank(merchant);
        vm.expectRevert(abi.encodeWithSelector(FactorMarket.WrongStatus.selector, id));
        market.list(id);
    }

    function testBuyPaysSellerAndTransfersNft() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        (uint256 price,,) = market.quote(id);
        uint256 sellerBefore = token.balanceOf(merchant);
        uint256 funderBefore = token.balanceOf(funder);
        vm.prank(funder);
        token.approve(address(market), price);
        vm.prank(funder);
        market.buy(id);
        assertEq(token.balanceOf(merchant), sellerBefore + price);
        assertEq(token.balanceOf(funder), funderBefore - price);
        assertEq(nft.ownerOf(id), funder);
        assertEq(uint256(nft.invoiceOf(id).status), uint256(InvoiceNFT.Status.Funded));
        (address seller,) = market.listings(id);
        assertEq(seller, address(0));
    }

    function testBuyRevertsNotListed() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(funder);
        vm.expectRevert(abi.encodeWithSelector(FactorMarket.NotListed.selector, id));
        market.buy(id);
    }

    function testBuyRevertsWithoutAllowance() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        vm.prank(funder);
        vm.expectRevert(); // ERC20 insufficient allowance
        market.buy(id);
    }

    function testDelistReturnsNft() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        vm.prank(merchant);
        market.delist(id);
        assertEq(nft.ownerOf(id), merchant);
        assertEq(uint256(nft.invoiceOf(id).status), uint256(InvoiceNFT.Status.Issued));
    }

    function testDelistRevertsNotSeller() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN);
        vm.prank(merchant);
        nft.approve(address(market), id);
        vm.prank(merchant);
        market.list(id);
        vm.prank(funder);
        vm.expectRevert(abi.encodeWithSelector(FactorMarket.NotSeller.selector, funder));
        market.delist(id);
    }

    // ---- SettlementRouter ----

    function testSettlePaysCurrentHolderFullAmount() public {
        (uint256 id,) = _issueListBuy(payer, AMOUNT, DUE_IN);
        uint256 funderBefore = token.balanceOf(funder);
        vm.warp(block.timestamp + 10 days);
        vm.prank(payer);
        token.approve(address(router), AMOUNT);
        vm.prank(payer);
        router.settle(id);
        // funder paid `price`, receives full AMOUNT -> profit = AMOUNT - price
        assertEq(token.balanceOf(funder), funderBefore + AMOUNT);
        assertEq(uint256(nft.invoiceOf(id).status), uint256(InvoiceNFT.Status.Settled));
        assertEq(nft.ownerOf(id), funder); // NFT stays with funder as receipt
    }

    function testSettleProfitIsPositive() public {
        (uint256 id, uint256 price) = _issueListBuy(payer, AMOUNT, DUE_IN);
        assertLt(price, AMOUNT);
        vm.warp(block.timestamp + 10 days);
        vm.prank(payer);
        token.approve(address(router), AMOUNT);
        vm.prank(payer);
        router.settle(id);
        assertGt(AMOUNT - price, 0);
    }

    function testSettleRevertsNotPayer() public {
        (uint256 id,) = _issueListBuy(payer, AMOUNT, DUE_IN);
        vm.prank(funder);
        vm.expectRevert(abi.encodeWithSelector(SettlementRouter.NotPayer.selector, funder));
        router.settle(id);
    }

    function testSettleRevertsNotFunded() public {
        uint256 id = _issue(payer, AMOUNT, DUE_IN); // Issued, never listed/bought
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SettlementRouter.WrongStatus.selector, id));
        router.settle(id);
    }

    function testSettleAfterGraceRevertsThenDefault() public {
        (uint256 id,) = _issueListBuy(payer, AMOUNT, DUE_IN);
        vm.warp(block.timestamp + DUE_IN + 7 days + 1);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SettlementRouter.SettleWindowClosed.selector, id));
        router.settle(id);
        router.markDefaulted(id);
        assertEq(uint256(nft.invoiceOf(id).status), uint256(InvoiceNFT.Status.Defaulted));
    }

    function testMarkDefaultedRevertsInGrace() public {
        (uint256 id,) = _issueListBuy(payer, AMOUNT, DUE_IN);
        vm.warp(block.timestamp + DUE_IN + 1 days); // inside 7-day grace
        vm.expectRevert(abi.encodeWithSelector(SettlementRouter.StillInGrace.selector, id));
        router.markDefaulted(id);
    }

    function testSettleUpdatesPayerStats() public {
        (uint256 id,) = _issueListBuy(payer, AMOUNT, DUE_IN);
        vm.warp(block.timestamp + 10 days);
        vm.prank(payer);
        token.approve(address(router), AMOUNT);
        vm.prank(payer);
        router.settle(id);
        (uint256 settled, uint256 defaulted) = _outcome(payer);
        assertEq(settled, 1);
        assertEq(defaulted, 0);
    }

    function _outcome(address payer_) internal view returns (uint256 settled, uint256 defaulted) {
        (, settled, defaulted,,,,) = scorer.payerStats(payer_);
    }
}
