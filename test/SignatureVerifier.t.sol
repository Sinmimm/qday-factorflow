// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ECDSASignatureVerifier} from "../src/crypto/ECDSASignatureVerifier.sol";

/// @notice ECDSA verifier tests (the live leg of the PQ-ready seam).
contract SignatureVerifierTest is Test {
    ECDSASignatureVerifier internal verifier;
    uint256 internal signerKey = 0xA11CE;
    address internal signer;

    function setUp() public {
        verifier = new ECDSASignatureVerifier();
        signer = vm.addr(signerKey);
    }

    function testVerifyValidSignature() public view {
        bytes32 digest = keccak256("factorflow-buy-intent:1:95000000");
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerKey, digest);
        bytes memory sig = abi.encodePacked(r, s, v);
        assertTrue(verifier.verify(digest, sig, signer));
    }

    function testVerifyWrongSigner() public {
        bytes32 digest = keccak256("factorflow-buy-intent:1:95000000");
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerKey, digest);
        bytes memory sig = abi.encodePacked(r, s, v);
        assertFalse(verifier.verify(digest, sig, makeAddr("someone-else")));
    }

    function testVerifyWrongDigest() public view {
        bytes32 digest = keccak256("factorflow-buy-intent:1:95000000");
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(signerKey, digest);
        bytes memory sig = abi.encodePacked(r, s, v);
        assertFalse(verifier.verify(keccak256("tampered"), sig, signer));
    }

    function testVerifyBadLength() public view {
        bytes32 digest = keccak256("x");
        bytes memory sig = new bytes(64); // not 65
        assertFalse(verifier.verify(digest, sig, signer));
    }

    function testScheme() public view {
        assertEq(verifier.scheme(), "ECDSA-secp256k1 (PQ-ready slot: ML-DSA-65)");
    }
}
