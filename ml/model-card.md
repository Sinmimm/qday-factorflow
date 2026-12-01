# FactorFlow RiskScorer — Model Card (jujur)

## Status
Demo risk score. Data latih SINTETIS. BUKAN credit scoring. Skor hanya
melengkapi rumus diskon FactorMarket — tidak pernah menjadi gerbang settlement
dan tidak memblokir pihak mana pun.

## Model
MLP 4→4→1, fixed-point SCALE=1_000_000, aktivasi sigmoid aljabar
`act(z) = 0.5 * (1 + z / (1 + |z|))` — identik di Python (`ml/train.py`) dan
Solidity (`src/RiskScorer.sol`). Bobot di `ml/weights.json`, literal Solidity di
`test/TrainedWeights.sol` (dibangkitkan `ml/gen_sol.py`).

## Fitur (0..SCALE)
- f1 tenure payer: umur alamat payer sejak pertama terlihat (jendela 30 hari)
- f2 repayment rate: settled / (settled + defaulted); 0,5 bila tanpa histori
- f3 jumlah vs median payer: amount / (4 * median); 0,5 bila < 2 sampel
- f4 jatuh tempo: sisa waktu s.d. jatuh tempo (jendela 90 hari)

## Label sintetis (ground truth dibuat, bukan diukur)
`risk = 0.10 + 0.30*(1-f1) + 0.35*(1-f2) + 0.15*f3 + 0.10*f4`, clip [0.02, 0.98],
+ noise Gaussian σ=0.05. Distribusi payer: tenure ~Exp(mean 12 hari, cap 120);
35% payer tanpa histori; repayment rate ~Beta(7,2); median invoice 1–50 tUSD8;
jumlah 0.25–4x median; jatuh tempo 1–120 hari.

## Kinerja
- Held-out (1.000 sampel sintetis): MSE=0.000020, MAE=0.003421
- Angka ini mengukur kecocokan terhadap LABEL SINTETIS, bukan terhadap risiko
  kredit nyata. Jangan dikutip sebagai akurasi credit scoring.

## Keterbatasan
- Tidak ada data payer nyata; testnet tidak punya riwayat kredit.
- Payer baru selalu mendapat f2 netral 0,5 — skor tidak menghukum pendatang baru.
- Skor hanya memengaruhi diskon maks 15 poin persentase (lihat FactorMarket).
- Bila dipakai di luar hackathon, latih ulang dengan data nyata + audit.
