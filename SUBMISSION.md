# FactorFlow — Submission (QDay Builder Challenge #1, DoraHacks)

- **Team:** @eunolaaa (DoraHacks) · Sinmimm (GitHub) · sibrobro7@outlook.co.id
- **Repo (public, MIT):** https://github.com/Sinmimm/qday-factorflow
- **Branch:** `main` — commit recorded in the build receipt
  (`~/workspace/dorahacks/qday/work/submit-ready-receipt.md`).
- **Demo video:** `docs/demo-video.mp4` — 2:30, 1920×1080, silent
  (slide-driven walkthrough; narration was not synthesised — the TTS
  endpoint is blocked in this build environment).
- **Network:** Aevum testnet, chain 44005 · tUSD8
  `0x456569838f1d43009A91ebA4263147Afd7233483` (6 decimals)
- **Prize track:** $1,500 USDT (800 / 500 / 200) · submit deadline
  11 Dec 2026, 15:00 WIB.

## What it is

Invoice factoring as NFTs. A merchant issues an invoice in tUSD8 and gets
an NFT. An agent funder buys the invoice at a transparent on-chain discount.
When the payer settles, the full amount flows **automatically to whoever
holds the NFT now** — the funder, not the original merchant. The claim
travels with the token.

Tracks: Invoice Payments + Digital Ownership (+ Native AI Assistants via
the agent funder, roadmap).

## Demo loop (verified — fork test vs real tUSD8)

```
1. ISSUE   Merchant mints Invoice #1: 100 tUSD8, due in 30 days, new payer
2. QUOTE   FactorMarket: 86.84 tUSD8 (discount 13.16%, risk score 678,998)
3. BUY     Funder pays 86.84 tUSD8, receives the Invoice NFT
4. SETTLE  Payer settles 100 tUSD8 to the current holder
           Funder profit: +13.16 tUSD8
```

Second profile (same 100 tUSD8, 30 days): an experienced payer
(≥30 days tenure, 100% repaid) scores 0.208 → discount 6.10% →
price 93.90. The discount formula is public and on-chain:

```
discount = min(30%, 2% base + 12% p.a. time + 15% risk)
```

The Python model and the Solidity scorer agree exactly (3 agreement
vectors, tolerance ±0.3%).

## Deployment status — honest

**NOT YET DEPLOYED on Aevum testnet.** The deployer
`0x99DfBC8E6654647B1e9d07F89D355964B1EDA0C2` holds **0 tQDAY / 0 tUSD8**
(checked via `cast` on `https://rpc-test.qday.info`, 3 Dec 2026). The
demo loop above is therefore labelled **SIMULASI** in the video: it is a
real fork test against the live tUSD8 contract, not testnet transactions.

Why the deploy is blocked:

- Discord `/faucet` was sent 3× on 1 Dec 2026 — the bot never confirmed
  and the balance stayed 0.
- The web faucet (`faucet.qday.info`) requires a connected wallet with
  mainnet holdings; no wallet available to this build meets that.
- The on-chain faucet contract
  `0xE5074CBbd046AFb491EB8692abD6cF7ECCC6dEE5` holds **0 tQDAY and
  0 tUSD8** (verified via `cast`, 3 Dec 2026) — it has nothing to give,
  and a zero-balance wallet cannot pay gas to call it anyway.

Alternative found (3 Dec 2026): community faucet
**https://faucet.zalalena.com/qday** — no login, no balance check,
hCaptcha only, up to 10 claims/day per wallet. It dispenses tQDAY
(gas) only, not tUSD8. The claim needs a browser + captcha step and is
still pending; once tQDAY lands, the deploy runs immediately and this
file is updated with contract addresses + transaction hashes.

**What IS verified today:**

- `forge test`: **41/41 green** — 39 unit + 2 fork tests against the
  real tUSD8 on Aevum testnet (re-run 3 Dec 2026).
- Deploy script (`script/Deploy.s.sol`) proven end-to-end on a local
  Aevum fork (chain 440050): all 5 contracts deployed with code.
- Testnet demo plan (nominal 4 tUSD8, fits the 5 tUSD8 Discord grant):
  issue 4 → buy ~3.47 → settle 4 → profit ~0.53. Steps, tx hashes and
  explorer links will be recorded in `docs/loops.md` after deploy.

## Contracts

| Contract | Role |
|---|---|
| `InvoiceNFT.sol` | ERC-721 invoice: merchant, payer, amount, due date, status |
| `FactorMarket.sol` | List / delist / buy; transparent discount quote; NFT escrow |
| `SettlementRouter.sol` | `settle` pays the current holder; `markDefaulted` after due + 7d grace |
| `RiskScorer.sol` | MLP 4→4→1 fixed-point (SCALE 1e6); demo risk score only |
| `crypto/ECDSASignatureVerifier.sol` | Live ECDSA verifier behind the `ISignatureVerifier` seam |

No protocol fee in v0. No refund of the funder's principal on default —
the funder bears payer risk in exchange for the discount (the factoring
model, documented in the README, not hidden).

## How to reproduce

```bash
git submodule update --init --recursive
forge build                                # Shanghai EVM (never Cancun)
forge test                                 # 39 unit tests, no network
forge test --match-path 'test/fork/*' --fork-url https://rpc-test.qday.info
```

Local Aevum fork (chain 440050): see README "Setup". Deploy (once funded):

```bash
DEPLOYER_KEY=0x... forge script script/Deploy.s.sol \
  --rpc-url https://rpc-test.qday.info --broadcast --legacy
```

## PQ honesty

Aevum accounts today are standard ECDSA and **no ML-DSA precompile is
live on testnet**. This project does **NOT** claim on-chain ML-DSA
verification. It ships a PQ-ready seam: signature verification behind
the abstract `ISignatureVerifier` interface (ECDSA today, ML-DSA-65 slot
when the QDay PQC precompile ships — callers never change). See
`docs/pq-ready.md`.

## Roadmap

1. Testnet deploy + live demo loop (blocked on faucet only).
2. Agent funder (Node/viem): polls `FactorMarket` listings, checks
   `quote` against caps, buys — the funder in the demo is an agent.
3. Minimal web UI (list / buy / settle / status).
4. Demo Day (15 Dec) if Top 5 — live presentation.

## License

MIT. Starter-kit patterns (Checkout / EIP-3009) are referenced, not
copied; see `NOTICE.md`.
