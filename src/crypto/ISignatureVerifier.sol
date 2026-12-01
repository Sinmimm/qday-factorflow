// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ISignatureVerifier — crypto-agile signature verification seam.
/// @notice PQ-READY, NOT PQ: Aevum accounts today are standard ECDSA and no
///         ML-DSA precompile is live on testnet (QDay PQC roadmap Phase 1–2:
///         ML-DSA-65 in Phase 1, PQC precompile in Phase 2, 2026 H2–2027 H1;
///         precompile addresses are "provisional until confirmed at launch").
///         This interface lets the protocol swap the verifier when ML-DSA-65
///         lands, without changing callers. See docs/pq-ready.md.
///         Any submission claiming on-chain ML-DSA verification today would be
///         a false claim — this project explicitly does not make it.
interface ISignatureVerifier {
    /// @notice Verify `signature` over `digest` was made by `expectedSigner`.
    function verify(bytes32 digest, bytes calldata signature, address expectedSigner)
        external
        view
        returns (bool);

    /// @notice Human-readable scheme, e.g. "ECDSA-secp256k1" or "ML-DSA-65".
    function scheme() external view returns (string memory);
}
