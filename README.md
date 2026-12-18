# SurvivorCopy

**Private copy trading on BNB Chain — gated by survivorship, proven by PnL bucket.**

Built for the BNB Chain Privacy Hackathon, Zama track (confidential onchain
finance on BNB Smart Chain testnet, chain 97). Deployed to BSC testnet
18 Dec 2026 (see Deployment); not yet submitted.

## The idea in one paragraph

Copy trading has two trust problems. Followers get copied into dead, illiquid
pools they cannot exit. And leaders must either publish their exact positions
and PnL (leaking their edge) or ask followers to trust screenshots.
SurvivorCopy attacks both: a leader trade is **only copied into ground that has
demonstrably stayed alive** — 48 consecutive hourly bars with volume z-score
above −1 — and dead-ground attempts are refused onchain and counted in public.
Allocations, copied position sizes and the leader's running PnL index are
**encrypted with Zama FHE**; at epoch close the contract reveals **only a return
bucket** (0: < −10%, 1: −10%…0%, 2: 0%…+10%, 3: ≥ +10%) and a profitable flag.
Track record proven, sizes and exact PnL never revealed.

Private copy trading itself exists (CopyX: encrypted intents + AVS netting +
yield vault on Uniswap v4). The different angle here is the survivorship gate
and the bucket PnL proof — see `docs/RESEARCH.md` for prior art and
`docs/LIMITS.md` for honest limits.

## How it works

1. **Leader registers** (`registerLeader`). Encrypted PnL index starts at 10,000.
2. **Keeper attests survival** per asset (`attestSurvival`): alive bars + volume
   z-score from public klines (`src/survivorship.py` recomputes them).
3. **Follower follows with an encrypted allocation** (`follow`). Observers see a
   ciphertext handle, never a size.
4. **Leader trades with an encrypted size** (`leaderTrade`). Gate first: dead
   ground → refused + counted. Survived ground → each follower's copied
   position updates under encryption, capped at 25% of allocation.
5. **Keeper settles** the realised return, encrypted (`settleTrade`). The PnL
   index compounds under encryption; followers mirror it.
6. **Epoch closes** (`closeEpoch`): only the return bucket + profitable flag
   become publicly decryptable. Exact index stays sealed forever.

## Evidence behind the gate

The survivorship rule is the author's, from the Bytex survivorship-filter
strategy (PR #2353): same trend strategy with and without the gate on 9,600
hourly BTCUSDT bars — with the gate it refused roughly a third of trades,
ending at 89,999.95 USDT vs 86,984.31 without, max drawdown 11.14% vs ~13.7%,
in a window where buy-and-hold lost 45.1%. The filter's contribution is the
trades it refuses. It is a risk gate, not a profit promise.

## Run it

```sh
npm install --legacy-peer-deps   # alpha FHEVM plugin; see docs/LIMITS.md
npx hardhat compile              # SurvivorCopy vs ZamaBscConfig (chain 97)
npm test                         # 3 FHE-mock tests: refusal, cap, bucket proof
npm run sim                      # 4 survivorship-measurement tests
open web/index.html              # interactive simulation of the contract logic
```

## Deployment

Deployed to BSC testnet (chain 97) 18 Dec 2026 with free faucet tBNB:

- Contract: `0x48C94b273F6c53C866f778e9A4a172a86a8ebBFf`
  https://testnet.bscscan.com/address/0x48C94b273F6c53C866f778e9A4a172a86a8ebBFf
- Deploy tx: `0x5114d7c3ce67390a7ab3eabb53d6a401aa9a4a46e95cf88673a4d5cd8b6e0bfe`
  https://testnet.bscscan.com/tx/0x5114d7c3ce67390a7ab3eabb53d6a401aa9a4a46e95cf88673a4d5cd8b6e0bfe
- Block 149115180, gas used 1,873,466, deployed bytecode 8,066 bytes.
- Deployer/keeper: `0xB5B4a2C21A0e1416cd5C689C312A174Ef60f51bF`
  (testnet-only key in `~/.config/survivor-copy/deployer.json`, never committed).
- Verified on-chain after deploy: code present at the address, `keeper()`
  reads back the deployer, `MAX_SIZE_BPS` = 2500, `MIN_ALIVE_BARS` = 48.
  Full record in `deployment.json`. Redeploy/verify with
  `node scripts/deploy-testnet.js` (deploys a fresh contract each run).

## Layout

- `contracts/SurvivorCopy.sol` — Zama FHE contract, inherits `ZamaBscConfig`
- `test-hardhat/` — Hardhat FHE-mock tests
- `src/survivorship.py`, `test/` — public survival measurement + tests
- `web/index.html` — self-contained demo simulation
- `docs/RESEARCH.md`, `docs/LIMITS.md` — prior art, angle, honest limits
