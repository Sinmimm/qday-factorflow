# PQ-ready — what this project does and does NOT claim

## Verified facts (QDay wiki PQC roadmap + Medium PQA Labs)

- **Aevum accounts today are standard ECDSA.** No post-quantum primitive is
  live on testnet.
- Roadmap: Phase 1 (2026 H2) ML-DSA-65 + PQC SDK; Phase 2 (2026 H2–2027 H1)
  PQC precompile + PQC verification; Phase 3 hybrid ECDSA+PQC.
- The precompile addresses in the docs are **"provisional until confirmed at
  launch"** (Medium PQA Labs).

## What this project does NOT claim

- It does NOT verify ML-DSA signatures on-chain (impossible today).
- It does NOT claim quantum resistance for user accounts or funds.
- It does NOT hard-code ML-DSA-65 parameters into the protocol (the roadmap
  itself warns against that).

## What it does instead (crypto-agile / PQ-ready)

1. **Abstract verifier seam** — `src/crypto/ISignatureVerifier.sol`:
   `verify(digest, signature, signer)` + `scheme()`. All callers depend only
   on the interface.
2. **Live ECDSA leg** — `ECDSASignatureVerifier.sol` implements the interface
   with secp256k1 recovery. `scheme()` returns
   `"ECDSA-secp256k1 (PQ-ready slot: ML-DSA-65)"`.
3. **Swap path** — when the QDay PQC precompile ships, deploy an
   `MLDSA65SignatureVerifier` implementing the same interface and point the
   market/agent at it. No contract that consumes signatures changes.
4. **Short-lived, revocable authorizations** — the agent funder's signed
   buy-intents carry expiry windows; a compromised key can be rotated by
   deploying a new verifier binding (documented in `agent/` when it lands).
5. **Honest docs** — this file, the README, and the submission text all state
   the ECDSA-today / ML-DSA-later position explicitly, so a technical judge
   sees the claim is deliberate, not a misunderstanding.

## Migration checklist (for Phase 2, when the precompile is confirmed live)

- [ ] Confirm precompile address from the official QDay docs (not a preview).
- [ ] Implement `MLDSA65SignatureVerifier` against the precompile.
- [ ] Add fork tests: ECDSA intent rejected by the ML-DSA verifier and vice versa.
- [ ] Rotate the agent funder to ML-DSA keys; keep ECDSA verifier deployed as
      fallback for in-flight authorizations until expiry.
- [ ] Update README + submission text to "hybrid ECDSA + ML-DSA-65".
