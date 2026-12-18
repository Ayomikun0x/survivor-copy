"""Survivorship measurement — the public half of SurvivorCopy.

Same rule as the author's Bytex survivorship strategy: an hourly bar is
'alive' when the z-score of volume over the trailing 96 bars is above -1;
ground has 'survived' after 48 consecutive alive bars. Anyone can recompute
this from public klines, which is why the keeper attestation is auditable.
"""
import math, statistics

WINDOW = 96
MIN_ALIVE_BARS = 48
MIN_Z = -1.0

def alive_bars(volumes):
    """Consecutive alive bars ending at the last bar."""
    streak = 0
    for i in range(len(volumes)):
        window = volumes[max(0, i - WINDOW + 1): i + 1]
        if len(window) < 8:
            streak = 0
            continue
        mu = statistics.fmean(window)
        sd = statistics.pstdev(window)
        z = 0.0 if sd == 0 else (volumes[i] - mu) / sd
        streak = streak + 1 if z > MIN_Z else 0
    return streak

def latest_z(volumes):
    window = volumes[-WINDOW:]
    mu, sd = statistics.fmean(window), statistics.pstdev(window)
    return 0.0 if sd == 0 else (volumes[-1] - mu) / sd

def attest(volumes):
    """Return (aliveBars, volumeZX100, survived) as the contract expects."""
    bars, z = alive_bars(volumes), latest_z(volumes)
    return bars, int(round(z * 100)), bars >= MIN_ALIVE_BARS and z > MIN_Z

def bucket(pnl_index_bps):
    """Epoch return bucket revealed at close; exact index stays encrypted."""
    if pnl_index_bps >= 11000: return 3
    if pnl_index_bps >= 10000: return 2
    if pnl_index_bps >= 9000: return 1
    return 0
