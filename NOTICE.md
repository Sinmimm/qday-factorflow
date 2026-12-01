# NOTICE

FactorFlow was built for the QDay Builder Challenge #1 (Aevum).

- No source code was copied from the Aevum starter kit
  (`github.com/qday-io/aevum-starter-kit`, MIT). Kit patterns were studied
  as reference only: the Checkout orderId model, EIP-3009 `receiveWithAuthorization`
  rules (nonce bound to the order), and the local-fork workflow
  (`make deal`, chain 440050). The FactorFlow contracts are original work.
- Third-party libraries (submodules under `lib/`): forge-std (MIT/Apache-2.0)
  and OpenZeppelin Contracts v5.1.0 (MIT) — used unmodified, per their licenses.
- The fixed-point MLP pattern in `RiskScorer` reuses the approach proven in
  the author's own Reactive project (NeuralSentinel, same author) — algebraic
  sigmoid, SCALE = 1_000_000, literal weight tables.
