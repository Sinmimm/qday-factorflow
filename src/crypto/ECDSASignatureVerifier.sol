// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {ISignatureVerifier} from "./ISignatureVerifier.sol";

/// @title ECDSASignatureVerifier — the live verifier (ECDSA-secp256k1).
/// @notice Swap for an ML-DSA-65 verifier when the QDay PQC precompile ships;
///         callers only depend on ISignatureVerifier. Used by the agent funder
///         flow for signed buy-intents (see agent/): the funder agent signs its
///         purchase parameters off-chain and the market verifies the signer
///         through this seam — today ECDSA, tomorrow ML-DSA-65, same interface.
contract ECDSASignatureVerifier is ISignatureVerifier {
    function verify(bytes32 digest, bytes calldata signature, address expectedSigner)
        external
        pure
        returns (bool)
    {
        if (signature.length != 65) return false;
        (address recovered,,) = ECDSA.tryRecover(digest, signature);
        return recovered == expectedSigner;
    }

    function scheme() external pure returns (string memory) {
        return "ECDSA-secp256k1 (PQ-ready slot: ML-DSA-65)";
    }
}
