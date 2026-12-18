# Limits — stated plainly

- **Not deployed, not submitted.** Contract compiles and passes FHE-mock tests
  locally. Nothing is on BSC testnet yet; deploy needs a funded testnet wallet
  (free tBNB faucet) and approval. No real funds anywhere in this MVP.
- **Keeper trust (MVP).** Survival attestations and trade settlement returns are
  submitted by a keeper address. Survival inputs are public market data anyone
  can recompute (`src/survivorship.py`), so a lying keeper is detectable; a
  production version should compute/verify them from an oracle or onchain data.
  Settlement returns must eventually come from actual fills (DEX receipts),
  not a keeper's word — that integration is out of MVP scope.
- **No token custody yet.** Allocations/positions are encrypted accounting
  units, not yet wired to an ERC-7984 confidential token (e.g. cUSDCMock on
  BSC testnet) or a DEX. The copy mechanics, gate and proof are the MVP.
- **Follower loop bound.** Copying updates each follower in one transaction,
  capped at 50 followers per leader. Scaling needs batching/pull-based claims.
- **Bucket granularity.** Four buckets is a deliberate privacy/utility trade;
  exact PnL is never revealed, so bucket boundaries can be gamed at the margin
  (e.g. closing an epoch just after crossing +10%). Epoch length should be
  fixed by governance in production, not leader-chosen.
- **Metadata stays public.** As with all Zama confidential tokens, addresses,
  timing and trade count are visible; only amounts/positions/PnL are sealed.
- **Alpha tooling.** Tests run on `@fhevm/hardhat-plugin@0.13.0-1` (alpha)
  because the stable plugin rejects the BSC ZamaConfig in
  `@fhevm/solidity@0.14.9`. Re-pin when Zama ships a stable BSC-ready plugin.
- **The gate is not a profit promise.** Survivorship filtering refused losing
  trades in the author's backtest; the strategy still lost money in a severe
  downtrend. The gate limits dead-ground exposure, nothing more.
