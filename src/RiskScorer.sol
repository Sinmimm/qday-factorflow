// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title RiskScorer — demo risk score for invoice payers (MLP 4→4→1, fixed-point).
/// @notice HONEST LABEL: this is a DEMO risk score — a heuristic over on-chain
///         testnet history (payer tenure, repayment rate, amount vs payer median,
///         time to maturity). It is NOT credit scoring and must never be presented
///         as such. Trained on synthetic data; see ml/model-card.md. The score
///         only feeds the discount formula as a complement — it never gates
///         settlement or blocks any party.
/// @dev Same fixed-point MLP pattern as Reactive NeuralSentinel (SCALE = 1e6,
///      algebraic sigmoid act(z) = 0.5 * (1 + z / (1 + |z|))). Weights are
///      literals (see test/TrainedWeights.sol, generated from ml/weights.json),
///      versioned, owner-updatable. Features are computed exactly as in
///      ml/train.py `feature_vector` — Python and Solidity must agree within
///      quantization tolerance (see ml/vectors.json).
contract RiskScorer is Ownable {
    uint256 public constant SCALE = 1_000_000;
    uint256 public constant TENURE_WINDOW = 30 days;
    uint256 public constant MATURITY_WINDOW = 90 days;

    int256[4][4] public W1;
    int256[4] public b1;
    int256[4] public W2;
    int256 public b2;
    uint256 public weightsVersion;

    struct PayerStats {
        uint256 firstSeen;
        uint256 settled;
        uint256 defaulted;
        uint256 invoiceCount;
        uint256 totalAmount;
        uint256[16] amounts; // ring buffer of past invoice amounts (for median)
        uint256 amountIndex;
        uint256 amountCount;
    }

    mapping(address => PayerStats) public payerStats;
    mapping(address => bool) public recorders;

    event OutcomeRecorded(address indexed payer, bool settled);
    event InvoiceRecorded(address indexed payer, uint256 amount);
    event WeightsUpdated(uint256 version);
    event RecorderSet(address indexed recorder, bool allowed);

    error NotRecorder(address caller);
    error ZeroAddress();

    constructor(int256[4][4] memory w1_, int256[4] memory b1_, int256[4] memory w2_, int256 b2_)
        Ownable(msg.sender)
    {
        W1 = w1_;
        b1 = b1_;
        W2 = w2_;
        b2 = b2_;
    }

    /// @notice Fixed-point scale (1_000_000). Exposed as a function because
    ///         constants are not callable across contracts.
    function scale() external pure returns (uint256) {
        return SCALE;
    }

    modifier onlyRecorder() {
        if (!recorders[msg.sender]) revert NotRecorder(msg.sender);
        _;
    }

    function setRecorder(address recorder, bool allowed) external onlyOwner {
        if (recorder == address(0)) revert ZeroAddress();
        recorders[recorder] = allowed;
        emit RecorderSet(recorder, allowed);
    }

    function setWeights(int256[4][4] calldata w1_, int256[4] calldata b1_, int256[4] calldata w2_, int256 b2_)
        external
        onlyOwner
    {
        W1 = w1_;
        b1 = b1_;
        W2 = w2_;
        b2 = b2_;
        weightsVersion += 1;
        emit WeightsUpdated(weightsVersion);
    }

    /// @notice Called by InvoiceNFT on issue. Tracks payer history for scoring.
    function recordInvoice(address payer, uint256 amount) external onlyRecorder {
        PayerStats storage s = payerStats[payer];
        if (s.firstSeen == 0) s.firstSeen = block.timestamp;
        s.invoiceCount += 1;
        s.totalAmount += amount;
        s.amounts[s.amountIndex] = amount;
        s.amountIndex = (s.amountIndex + 1) % 16;
        if (s.amountCount < 16) s.amountCount += 1;
        emit InvoiceRecorded(payer, amount);
    }

    /// @notice Called by SettlementRouter on settle (true) / default (false).
    function recordOutcome(address payer, bool settled) external onlyRecorder {
        PayerStats storage s = payerStats[payer];
        if (s.firstSeen == 0) s.firstSeen = block.timestamp;
        if (settled) s.settled += 1;
        else s.defaulted += 1;
        emit OutcomeRecorded(payer, settled);
    }

    /// @notice Risk score 0..SCALE for a payer + invoice (higher = riskier).
    function score(address payer, uint256 amount, uint64 dueDate) external view returns (uint256) {
        return _score(features(payer, amount, dueDate));
    }

    /// @notice Run the MLP on already-normalized features (each 0..SCALE).
    ///         Public so anyone (and the Python mirror) can verify a score.
    function scoreFeatures(uint256[4] calldata x) external view returns (uint256) {
        return _score(x);
    }

    /// @notice The 4 normalized features (each 0..SCALE). Mirror of ml/train.py.
    ///         f1 payer tenure (0 = brand new, SCALE = >= 30 days)
    ///         f2 repayment rate (SCALE/2 neutral when no history)
    ///         f3 amount vs payer median (SCALE/2 neutral when < 2 samples)
    ///         f4 time to maturity (0 = due now, SCALE = >= 90 days)
    function features(address payer, uint256 amount, uint64 dueDate)
        public
        view
        returns (uint256[4] memory f)
    {
        PayerStats storage s = payerStats[payer];
        uint256 now_ = block.timestamp;
        uint256 age = s.firstSeen == 0 ? 0 : now_ - s.firstSeen;
        f[0] = age >= TENURE_WINDOW ? SCALE : (age * SCALE) / TENURE_WINDOW;
        uint256 total = s.settled + s.defaulted;
        f[1] = total == 0 ? SCALE / 2 : (s.settled * SCALE) / total;
        if (s.amountCount < 2) {
            f[2] = SCALE / 2;
        } else {
            uint256 med = _median(s);
            f[2] = med == 0 ? SCALE / 2 : _min(SCALE, (amount * SCALE) / (4 * med));
        }
        uint256 ttm = dueDate > now_ ? dueDate - now_ : 0;
        f[3] = ttm >= MATURITY_WINDOW ? SCALE : (ttm * SCALE) / MATURITY_WINDOW;
    }

    function _score(uint256[4] memory x) internal view returns (uint256) {
        int256[4] memory h;
        for (uint256 j = 0; j < 4; j++) {
            int256 z = b1[j];
            for (uint256 i = 0; i < 4; i++) {
                z += (W1[j][i] * int256(x[i])) / int256(SCALE);
            }
            h[j] = _act(z);
        }
        int256 z2 = b2;
        for (uint256 j = 0; j < 4; j++) {
            z2 += (W2[j] * h[j]) / int256(SCALE);
        }
        return uint256(_act(z2));
    }

    function _act(int256 z) internal pure returns (int256) {
        int256 t = (z * int256(SCALE)) / (int256(SCALE) + _abs(z));
        return (int256(SCALE) + t) / 2;
    }

    function _abs(int256 v) internal pure returns (int256) {
        return v >= 0 ? v : -v;
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function _median(PayerStats storage s) internal view returns (uint256) {
        uint256 n = s.amountCount;
        uint256[16] memory vals;
        for (uint256 i = 0; i < n; i++) vals[i] = s.amounts[i];
        for (uint256 i = 1; i < n; i++) {
            uint256 key = vals[i];
            uint256 j = i;
            while (j > 0 && vals[j - 1] > key) {
                vals[j] = vals[j - 1];
                j--;
            }
            vals[j] = key;
        }
        if (n % 2 == 1) return vals[n / 2];
        return (vals[n / 2 - 1] + vals[n / 2]) / 2;
    }
}
