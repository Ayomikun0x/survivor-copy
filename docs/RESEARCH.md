# Research — prior art and the different angle

Checked 18 Dec 2026.

## The hackathon

- BNB Chain Privacy Hackathon: 15 Dec 2026 – 15 Jan 2027 23:59 UTC, $65,000 base
  prizes, nine partner tracks. Zama track: $10,000, confidential onchain finance
  with the Zama Protocol on BNB Smart Chain testnet; confidentiality must be
  essential. Submission needs codebase, app website, X post, video pitch.
- Zama Protocol went live on BSC testnet 15 Dec 2026 (first chain beyond
  Ethereum), mainnet planned Q1 2027. Confidential tokens follow ERC-7984;
  balances/amounts encrypted, addresses/timing public. BSC testnet chain ID 97.
  Sources: zama.org announcement 15.12.2026; BNB Chain blog 15 Dec 2026.
- In `@fhevm/solidity@0.14.9`, `ZamaBscConfig` (config/ZamaConfig.sol) targets
  BSC mainnet (56) and BSC testnet (97) — verified in the installed package.
  The published Hardhat plugin 0.4.2 rejects that ZamaConfig; the alpha plugin
  0.13.0-1 compiles and mock-tests against it (used here, pinned in package.json).

## Prior art: private copy trading exists

- **CopyX** (ETHGlobal showcase): encrypted copy trading + yield vault on
  Uniswap v4, Zama FHEVM + EigenLayer-style AVS. Alpha traders submit encrypted
  intents, subscribers mirror proportionally, AVS privately decrypts/batches/
  nets offchain so only aggregate flow hits the AMM; idle capital earns yield.
- **AlphaEngine** (Fhenix): confidential swaps, encrypted intents, AVS/TEE
  matching, net settlement; open yield strategies via encrypted intents.
- Private prediction markets (TruthMarket, Veil, PHANTOM) already cover
  encrypted positions in that vertical — not this one.

So "hide the leader's trades and let people copy" is built. SurvivorCopy does
not compete on intent-netting or yield. Its angle is the two things CopyX
does not do:

1. **Survivorship gate.** Copying is refused — onchain, counted, public — when
   the target ground has not demonstrably stayed alive (48 consecutive hourly
   bars with volume z-score above −1). Copy-trading's real failure mode is not
   only leaked alpha; it is followers being copied into illiquid/dead pools
   they cannot exit. The gate makes "we only copy into living markets" a
   contract rule, and a leader's dead-ground attempts become a public record.
   The rule and its ablation evidence come from the author's survivorship
   research (Bytex PR #2353: filter vs no-filter, same strategy; the filter's
   contribution is the trades it refuses — final equity 89,999.95 vs 86,984.31
   USDT in a −45.1% buy-and-hold window, max drawdown 11.14% vs ~13.7%).
2. **PnL proof without position reveal.** The leader's epoch PnL index compounds
   under encryption; at close, only a return bucket (0–3) and a profitable flag
   become publicly decryptable. Followers can verify a leader's track record
   epoch by epoch without the leader (or anyone) revealing sizes, positions or
   exact returns — the thing leaders actually refuse to publish.

## Why confidentiality is essential here (Zama track test)

Remove encryption and the product dies twice: followers' allocations/positions
become public (front-running, copy-of-copy), and the leader must publish exact
PnL to prove performance. The gate is deliberately public — survival is public
market data, and its refusals are the accountability record.
