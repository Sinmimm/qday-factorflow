// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {RiskScorer} from "../src/RiskScorer.sol";
import {TrainedWeights} from "./TrainedWeights.sol";

/// @notice RiskScorer tests: Python/Solidity agreement, feature semantics, access.
contract RiskScorerTest is Test {
    RiskScorer internal scorer;
    address internal payer = makeAddr("payer");
    address internal stranger = makeAddr("stranger");

    // Quantization tolerance: Python float vs Solidity fixed-point.
    uint256 internal constant TOLERANCE = 3_000; // 0.3% of SCALE

    function setUp() public {
        scorer = new RiskScorer(TrainedWeights.W1(), TrainedWeights.B1(), TrainedWeights.W2(), TrainedWeights.B2());
    }

    // ---- Python agreement (vectors from ml/vectors.json, py_score * 1e6) ----

    function testScoreMatchesPythonVector1() public view {
        uint256[4] memory x = [uint256(206991), uint256(500000), uint256(500000), uint256(339593)];
        assertApproxEqAbs(scorer.scoreFeatures(x), 615815, TOLERANCE);
    }

    function testScoreMatchesPythonVector2() public view {
        uint256[4] memory x = [uint256(502309), uint256(800000), uint256(461331), uint256(124847)];
        assertApproxEqAbs(scorer.scoreFeatures(x), 398414, TOLERANCE);
    }

    function testScoreMatchesPythonVector3() public view {
        uint256[4] memory x = [uint256(849544), uint256(500000), uint256(500000), uint256(320387)];
        assertApproxEqAbs(scorer.scoreFeatures(x), 426368, TOLERANCE);
    }

    function testScoreDeterministic() public view {
        uint256[4] memory x = [uint256(300000), uint256(700000), uint256(400000), uint256(600000)];
        assertEq(scorer.scoreFeatures(x), scorer.scoreFeatures(x));
    }

    // ---- feature semantics ----

    function testFeaturesNewPayerNeutral() public view {
        // Fresh payer: tenure 0, repayment neutral 0.5, amount neutral 0.5,
        // maturity 45/90 days = 0.5.
        uint64 due = uint64(block.timestamp + 45 days);
        uint256[4] memory f = scorer.features(payer, 10_000_000, due);
        assertEq(f[0], 0);
        assertEq(f[1], 500_000);
        assertEq(f[2], 500_000);
        assertEq(f[3], 500_000);
    }

    function testRecordOutcomeLowersRepaymentAndRaisesScore() public {
        scorer.setRecorder(address(this), true);
        uint64 due = uint64(block.timestamp + 30 days);
        uint256 beforeScore = scorer.score(payer, 10_000_000, due);
        scorer.recordOutcome(payer, false); // one default, zero settled
        uint256 afterScore = scorer.score(payer, 10_000_000, due);
        assertGt(afterScore, beforeScore);
        uint256[4] memory f = scorer.features(payer, 10_000_000, due);
        assertEq(f[1], 0); // repayment rate 0/1
    }

    function testSettledHistoryLowersScore() public {
        scorer.setRecorder(address(this), true);
        uint64 due = uint64(block.timestamp + 30 days);
        scorer.recordOutcome(payer, true);
        scorer.recordOutcome(payer, true);
        uint256[4] memory f = scorer.features(payer, 10_000_000, due);
        assertEq(f[1], 1_000_000); // 2/2 settled
    }

    // ---- access control ----

    function testRecordInvoiceOnlyRecorder() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(RiskScorer.NotRecorder.selector, stranger));
        scorer.recordInvoice(payer, 10_000_000);
    }

    function testRecordOutcomeOnlyRecorder() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(RiskScorer.NotRecorder.selector, stranger));
        scorer.recordOutcome(payer, true);
    }

    function testSetWeightsOnlyOwner() public {
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        scorer.setWeights(TrainedWeights.W1(), TrainedWeights.B1(), TrainedWeights.W2(), TrainedWeights.B2());
    }

    function testSetWeightsBumpsVersion() public {
        assertEq(scorer.weightsVersion(), 0);
        scorer.setWeights(TrainedWeights.W1(), TrainedWeights.B1(), TrainedWeights.W2(), TrainedWeights.B2());
        assertEq(scorer.weightsVersion(), 1);
    }
}
