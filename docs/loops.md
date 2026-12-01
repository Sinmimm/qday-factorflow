# Demo loops — FactorFlow (diisi setelah deploy testnet)

## Fork lokal Aevum (chain 440050) — TERVERIFIKASI 2 Des 2026 (forge fork test)

Alur penuh lawan tUSD8 asli di fork (`test/fork/AevumFork.t.sol`):

| Langkah | Detail |
|---|---|
| Invoice | #1, merchant → payer, **100 tUSD8**, jatuh tempo 30 hari |
| Quote | harga **86,84 tUSD8**, diskon 1.316 bps (13,16%), skor risiko **678.998** (payer baru) |
| Buy | funder membayar 86,84 tUSD8 ke merchant, menerima NFT #1 |
| Settle | payer melunasi **100 tUSD8** → funder (pemegang NFT saat ini) |
| Profit funder | **13,16 tUSD8** |

Angka Python (ml/train.py) cocok persis dengan on-chain (86,84 / skor 0,679).
Payer berpengalaman (tenure ≥30 hari, repayment 100%): skor 0,208 → harga
93,90 tUSD8 per 100 (diskon 6,10%) — diverifikasi via Python, belum di fork test.

## Aevum testnet (chain 44005) — MENUNGGU faucet Discord

Faucet memberi 1 tQDAY + 5 tUSD8 → nominal demo kecil (invoice 4 tUSD8):
list → buy di `quote` (~3,47 tUSD8 untuk payer baru) → settle 4 tUSD8 →
profit funder ~0,53 tUSD8. Tx hash + link explorer dicatat di sini setelah
deploy testnet.
