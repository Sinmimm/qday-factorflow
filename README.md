# FactorFlow — invoice factoring as NFTs on Aevum

**QDay Builder Challenge #1 (Aevum) — DoraHacks.** Tracks: Invoice Payments +
Digital Ownership (+ Native AI Assistants via the agent funder).

A merchant issues an invoice in tUSD8 and gets an NFT. An **AI agent funder**
buys the invoice at a transparent on-chain discount. When the payer settles,
the full amount flows **automatically to whoever holds the NFT now** — the
funder, not the original merchant. That is factoring: the claim travels with
the token.

> **Honest labels.** The risk score is a **demo risk score** — a heuristic
> over on-chain testnet history, trained on synthetic data. It is NOT credit
> scoring. Aevum accounts today are standard ECDSA and **no ML-DSA precompile
> is live on testnet** — this project does NOT claim on-chain ML-DSA
> verification; it ships a PQ-ready seam instead (see `docs/pq-ready.md`).

## Submission status (3 Dec 2026)

- **Demo video:** `docs/demo-video.mp4` (2:30, 1920×1080). The demo loop is
  labelled **SIMULASI** — it is a real fork test against live tUSD8, not
  testnet transactions yet.
- **Testnet deploy: PENDING FAUCET.** Deployer
  `0x99DfBC8E6654647B1e9d07F89D355964B1EDA0C2` holds 0 tQDAY / 0 tUSD8
  (checked 3 Dec 2026). Discord `/faucet` never confirmed; the on-chain
  faucet contract holds 0 tQDAY / 0 tUSD8. Full status + the alternative
  faucet route: `SUBMISSION.md`.
- **Tests:** `forge test` 41/41 green (39 unit + 2 fork vs real tUSD8).

## How it works

```
merchant --issueInvoice(payer, 100 tUSD8, due 30d)--> InvoiceNFT #1 (to merchant)
merchant --list(#1)--> FactorMarket (NFT escrowed)
agent funder --quote(#1)--> price = 100 * (1 - discount)   [public formula]
agent funder --buy(#1)--> pays ~95 tUSD8 to merchant, receives NFT #1
payer --settle(#1)--> pays 100 tUSD8 --> funder (current holder)
funder profit: 100 - ~95 = ~5 tUSD8
```

If the payer never pays: after due date + 7-day grace, anyone may
`markDefaulted(#1)`. There is **no refund of the funder's principal** — the
funder took the discount precisely because they bear the payer risk. That is
the factoring model, documented here rather than hidden.

## Contracts (`src/`)

| Contract | What it does |
|---|---|
| `InvoiceNFT.sol` | ERC-721 invoice: merchant, payer, amount (tUSD8, 6 decimals), due date, status. Operator-only status transitions. Issues feed payer history to RiskScorer. |
| `FactorMarket.sol` | List / delist / buy. Transparent discount quote (see below). NFT escrowed until sold. No protocol fee in v0. |
| `SettlementRouter.sol` | `settle` — payer pays full amount to the current NFT holder. `markDefaulted` after due + 7d grace. |
| `RiskScorer.sol` | MLP 4→4→1 fixed-point (SCALE 1e6), same pattern as Reactive NeuralSentinel. Features: payer tenure, repayment rate, amount vs payer median, time to maturity. Demo score only. |
| `crypto/ISignatureVerifier.sol` | PQ-ready seam: abstract signature verification. |
| `crypto/ECDSASignatureVerifier.sol` | Live verifier (ECDSA-secp256k1). Swap for ML-DSA-65 when the QDay PQC precompile ships — callers never change. |

## Discount formula (public, computed on-chain at buy time)

```
discount = min(30%, 2% base + time + risk)
time     = min(12%, (dueDate - now) * 12% / 365 days)
risk     = riskScore (0..1.000.000) * 15% / 1.000.000
price    = amount * (100% - discount)
```

Example (verified on the Aevum fork, 100 tUSD8 invoice, 30 days to due):
fresh payer (no history) scores 0.679 → discount 13.16% → price 86.84 tUSD8;
a seasoned payer (≥30 days tenure, 100% repayment) scores 0.208 → discount
6.10% → price 93.90 tUSD8. The demo flow below uses whatever `quote`
computes — no hard-coded prices.

## Demo flows

**Local fork (canonical numbers — `make deal` gives 100 tUSD8 + 10 tQDAY):**

1. Merchant issues invoice #1: 100 tUSD8, payer, due in 30 days.
2. Merchant lists #1. Agent funder scans, calls `quote` (86.84 tUSD8 for a
   fresh payer — verified on the Aevum fork), buys.
3. Payer settles 100 tUSD8 → funder receives 100 (profit 13.16 tUSD8). Event
   `Settled(1, funder, 100_000_000)` on-chain.

**Aevum testnet (faucet gives only 5 tUSD8 — use small nominals):**

Same flow with a 4 tUSD8 invoice: list → buy at `quote` (~3.47 tUSD8 for a
fresh payer) → settle 4 tUSD8 → funder profit ~0.53 tUSD8. All steps, tx hashes and explorer
links are recorded in `docs/loops.md` (filled after the testnet deploy).

## Setup

```bash
git submodule update --init --recursive   # forge-std + openzeppelin-contracts
forge build                               # Shanghai EVM (never Cancun)
forge test                                # unit tests (no network)
forge test --match-path 'test/fork/*' --fork-url https://rpc-test.qday.info
```

Local Aevum fork (chain 440050, like the starter kit):

```bash
anvil --fork-url https://rpc-test.qday.info --hardfork shanghai --chain-id 440050 --port 8555
# in another shell: make deal / deploy-fork (see Makefile)
```

## Deploy (Aevum testnet, chain 44005)

```bash
# 1. Get tQDAY + tUSD8 from the QDay Discord: join, #verify react, /faucet <deployer-address>
# 2. Deploy (deployer key via env only — NEVER commit it):
DEPLOYER_KEY=0x... forge script script/Deploy.s.sol \
  --rpc-url https://rpc-test.qday.info --broadcast --legacy
# 3. Addresses land in deployments/aevum.json; copy them into the README table below.
```

### Deployed addresses (Aevum testnet 44005)

> _Filled after the first testnet deploy. Explorer contract verification does
> not work yet on Aevum — these addresses + the exact commit below are the
> verification path._

| Contract | Address |
|---|---|
| RiskScorer | _TBD_ |
| InvoiceNFT | _TBD_ |
| FactorMarket | _TBD_ |
| SettlementRouter | _TBD_ |
| ECDSASignatureVerifier | _TBD_ |
| tUSD8 (official) | `0x456569838f1d43009A91ebA4263147Afd7233483` |

Commit: _TBD_

## Agent funder

`agent/` (coming with the 5 Dec milestone): a Node/viem script that polls
`FactorMarket` for new listings (chunked `eth_getLogs`, ≤1.000 blocks —
Aevum's limit), computes `quote` off-chain, checks its own cap
(max price, max risk score, daily spend limit), and buys. It signs its buy
intents; the market verifies the signer through `ISignatureVerifier`
(ECDSA today, ML-DSA-65 slot tomorrow). No private key is ever committed.

## Platform notes (verified)

- Aevum testnet: chain ID **44005**, RPC `https://rpc-test.qday.info`
  (HTTPS only, no WebSocket — poll, don't subscribe), explorer
  `explorer-test.qday.info`, gas tQDAY ~1 gwei.
- EVM **Shanghai** — no Cancun opcodes; `evm_version = "shanghai"`;
  transactions are legacy (`--legacy`).
- `eth_getLogs` fails over 1.000 blocks — use chunked reads.
- tUSD8: `0x456569838f1d43009A91ebA4263147Afd7233483`, 6 decimals,
  EIP-2612 permit + EIP-3009. Already deployed — never deploy your own ERC-20.

## Model card

`ml/model-card.md` — training data (synthetic), features, held-out numbers,
and limits. The score complements the discount (max 15 points) and never
gates settlement.

## License

MIT. Starter-kit patterns (Checkout / EIP-3009) are referenced, not copied;
see `NOTICE.md` if any kit code is reused.
