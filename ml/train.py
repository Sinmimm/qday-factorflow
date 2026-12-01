#!/usr/bin/env python3
"""FactorFlow — training RiskScorer MLP 4->4->1 (lihat ml/model-card.md).

Aktivasi HARUS identik dengan Solidity (RiskScorer._act):
    act(z) = 0.5 * (1 + z / (1 + |z|))
Bobot float dikuantisasi ke int256 skala SCALE=1_000_000.

HONEST LABEL: data latih SINTETIS (distribusi payer dibuat dari asumsi yang
didokumentasikan di model-card.md, BUKAN data kredit nyata). Skor ini adalah
"demo risk score" — heuristik pelengkap rumus diskon, BUKAN credit scoring.
"""
import json
import math
import os
import random

import numpy as np

SCALE = 1_000_000
HERE = os.path.dirname(os.path.abspath(__file__))


def act(z):
    """Aktivasi sigmoid aljabar — IDENTIK dengan _act() Solidity (float)."""
    return 0.5 * (1.0 + z / (1.0 + abs(z)))


def feature_vector(tenure_days, settled, defaulted, amount, median, maturity_days):
    """4 fitur ternormalisasi [0,1] — cermin persis RiskScorer.features()."""
    f1 = min(1.0, tenure_days / 30.0)
    total = settled + defaulted
    f2 = 0.5 if total == 0 else settled / total
    if median is None or median <= 0:
        f3 = 0.5
    else:
        f3 = min(1.0, amount / (4.0 * median))
    f4 = min(1.0, maturity_days / 90.0)
    return np.array([f1, f2, f3, f4])


def ground_truth_risk(f):
    """Label sintetis: kombinasi linear berbobot + noise (lihat model-card.md)."""
    f1, f2, f3, f4 = f
    r = 0.10 + 0.30 * (1 - f1) + 0.35 * (1 - f2) + 0.15 * f3 + 0.10 * f4
    return min(0.98, max(0.02, r))


def sample_payer(rng):
    """Satu profil payer sintetis + satu invoice-nya."""
    tenure_days = float(rng.expovariate(1 / 12.0))  # mean ~12 hari, ekor panjang
    tenure_days = min(tenure_days, 120.0)
    # riwayat: sebagian payer baru (tanpa histori), sebagian berpengalaman
    if rng.random() < 0.35:
        settled, defaulted = 0, 0
    else:
        total = rng.randint(1, 20)
        # repayment rate condong tinggi (mayoritas payer membayar)
        rate = rng.betavariate(7, 2)
        settled = int(round(total * rate))
        defaulted = total - settled
    median = None
    if settled + defaulted >= 2:
        median = float(rng.uniform(1.0, 50.0))  # tUSD8
        amount = median * float(rng.uniform(0.25, 4.0))
    else:
        amount = float(rng.uniform(0.5, 20.0))
    maturity_days = float(rng.uniform(1.0, 120.0))
    return tenure_days, settled, defaulted, amount, median, maturity_days


def forward(X, W1, b1, W2, b2):
    H = act(X @ W1.T + b1)
    return act(H @ W2 + b2), H


def train(seed=7, n=4000, epochs=5000, lr=0.05):
    rng = random.Random(seed)
    np_rng = np.random.default_rng(seed)
    X = np.zeros((n, 4))
    y = np.zeros(n)
    for i in range(n):
        tenure, s, d, amount, median, mat = sample_payer(rng)
        f = feature_vector(tenure, s, d, amount, median, mat)
        X[i] = f
        y[i] = ground_truth_risk(f) + float(np_rng.normal(0, 0.05))
    y = np.clip(y, 0.02, 0.98)

    W1 = np_rng.normal(0, 0.7, (4, 4))
    b1 = np.zeros(4)
    W2 = np_rng.normal(0, 0.7, 4)
    b2 = np.array(0.0)

    # Adam
    mW1, vW1 = np.zeros_like(W1), np.zeros_like(W1)
    mb1, vb1 = np.zeros_like(b1), np.zeros_like(b1)
    mW2, vW2 = np.zeros_like(W2), np.zeros_like(W2)
    mb2, vb2 = 0.0, 0.0
    b1_adam, b2_adam = 0.9, 0.999
    eps = 1e-8

    for t in range(1, epochs + 1):
        out, H = forward(X, W1, b1, W2, b2)
        err = out - y  # (n,)
        # d act/dz = 0.5 / (1+|z|)^2
        z2 = H @ W2 + b2
        d2 = 0.5 / (1 + np.abs(z2)) ** 2
        d_out = err * d2  # (n,)
        gW2 = (H.T @ d_out) / n
        gb2 = float(np.mean(d_out))
        dH = np.outer(d_out, W2)  # (n,4)
        z1 = X @ W1.T + b1
        d1 = 0.5 / (1 + np.abs(z1)) ** 2
        dH = dH * d1
        gW1 = (dH.T @ X) / n
        gb1 = np.mean(dH, axis=0)

        def adam_step(p, g, m, v):
            m[:] = b1_adam * m + (1 - b1_adam) * g
            v[:] = b2_adam * v + (1 - b2_adam) * (g * g)
            mh = m / (1 - b1_adam ** t)
            vh = v / (1 - b2_adam ** t)
            p -= lr * mh / (np.sqrt(vh) + eps)

        adam_step(W1, gW1, mW1, vW1)
        adam_step(b1, gb1, mb1, vb1)
        adam_step(W2, gW2, mW2, vW2)
        # b2 scalar
        mb2 = b1_adam * mb2 + (1 - b1_adam) * gb2
        vb2 = b2_adam * vb2 + (1 - b2_adam) * (gb2 * gb2)
        b2 -= lr * (mb2 / (1 - b1_adam ** t)) / (math.sqrt(vb2 / (1 - b2_adam ** t)) + eps)

        if t % 1000 == 0:
            mse = float(np.mean(err ** 2))
            print(f"epoch {t}: mse={mse:.6f}")

    out, _ = forward(X, W1, b1, W2, b2)
    mse = float(np.mean((out - y) ** 2))
    mae = float(np.mean(np.abs(out - y)))
    print(f"FINAL train mse={mse:.6f} mae={mae:.6f}")

    # held-out
    Xh = np.zeros((1000, 4))
    yh = np.zeros(1000)
    for i in range(1000):
        tenure, s, d, amount, median, mat = sample_payer(rng)
        f = feature_vector(tenure, s, d, amount, median, mat)
        Xh[i] = f
        yh[i] = ground_truth_risk(f)
    outh, _ = forward(Xh, W1, b1, W2, b2)
    hmse = float(np.mean((outh - yh) ** 2))
    hmae = float(np.mean(np.abs(outh - yh)))
    print(f"HELD-OUT mse={hmse:.6f} mae={hmae:.6f}")
    return W1, b1, W2, float(b2), hmse, hmae


def quantize(W1, b1, W2, b2):
    def q(a):
        return [[int(round(float(v) * SCALE)) for v in row] for row in np.atleast_2d(a)]
    return {
        "scale": SCALE,
        "W1": q(W1),
        "b1": [int(round(float(v) * SCALE)) for v in b1],
        "W2": [int(round(float(v) * SCALE)) for v in W2],
        "b2": [int(round(float(b2) * SCALE))],
    }


def py_score_quantized(x, w):
    """Skor Python memakai bobot TERKUANTISASI (aritmetika float atas int/SCALE)."""
    W1 = np.array(w["W1"], dtype=float) / SCALE
    b1 = np.array(w["b1"], dtype=float) / SCALE
    W2 = np.array(w["W2"], dtype=float) / SCALE
    b2 = float(w["b2"][0]) / SCALE
    out, _ = forward(np.array(x, dtype=float), W1, b1, W2, b2)
    return float(out)


def main():
    W1, b1, W2, b2, hmse, hmae = train()
    w = quantize(W1, b1, W2, b2)
    with open(os.path.join(HERE, "weights.json"), "w") as f:
        json.dump(w, f, indent=1)

    # vektor kesepakatan: 12 sampel acak — skor Python (bobot terkuantisasi)
    rng = random.Random(99)
    vectors = []
    for _ in range(12):
        tenure, s, d, amount, median, mat = sample_payer(rng)
        f = feature_vector(tenure, s, d, amount, median, mat)
        x = [int(round(float(v) * SCALE)) for v in f]
        vectors.append({"x": x, "py_score": py_score_quantized(f, w)})
    with open(os.path.join(HERE, "vectors.json"), "w") as f:
        json.dump({"scale": SCALE, "vectors": vectors}, f, indent=1)

    card = f"""# FactorFlow RiskScorer — Model Card (jujur)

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
- Held-out (1.000 sampel sintetis): MSE={hmse:.6f}, MAE={hmae:.6f}
- Angka ini mengukur kecocokan terhadap LABEL SINTETIS, bukan terhadap risiko
  kredit nyata. Jangan dikutip sebagai akurasi credit scoring.

## Keterbatasan
- Tidak ada data payer nyata; testnet tidak punya riwayat kredit.
- Payer baru selalu mendapat f2 netral 0,5 — skor tidak menghukum pendatang baru.
- Skor hanya memengaruhi diskon maks 15 poin persentase (lihat FactorMarket).
- Bila dipakai di luar hackathon, latih ulang dengan data nyata + audit.
"""
    with open(os.path.join(HERE, "model-card.md"), "w") as f:
        f.write(card)
    print("wrote ml/weights.json ml/vectors.json ml/model-card.md")


if __name__ == "__main__":
    main()
