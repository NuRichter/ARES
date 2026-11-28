# ADR-005 — Conditioning guard for near-180° transfers; the 2026 near-nodal region

* **Date:** 2026-11-28
* **Status:** accepted

## What happened
The first optimizer run for the 2026 Type I window returned C3 = 10.45 km²/s² at a transfer angle of
exactly 180.0000°, below the NASA handbook value of 11.11 km²/s² (NASA/TM-2010-216764, Table 2).

## Investigation (all measured)
1. **Fine scan at fixed departure** (2026-11-12.15 TDB): C3 ≈ 11.45–11.52 for arrival offsets of ±0.5 to ±3 d,
   but varies 10.42 → 17.25 within ±1e-4 d (~9 s) of the 180° crossing. The plane inclination swings
   0.03° → 4.7° over the same interval.
2. **Cause:** Mars lies 4.8e-5 rad (10") from the ecliptic at that arrival — it crosses its orbital node within
   hours of the epoch at which the in-plane transfer angle passes 180°. Near 180° the plane normal is
   r1 x r2 / |r1 x r2| with |r1 x r2| → 0, so the plane is set by tiny out-of-plane offsets and rotates over
   seconds of epoch change. This is a real feature of the patched-conic Lambert model, not round-off
   (|sin θ| at the extreme point was 5e-7, far above the 1e-12 singularity threshold).
3. **The low-C3 region is broad, not a spike:** a 0.25-day scan shows C3 ≈ 10.6–10.9 across days of
   departure/arrival near 180°. Replicating the handbook's 2-day grid at all four parity alignments gives
   Type I minima of 10.70–10.91 km²/s² — still below 11.11.
4. **Handbook boundary hypothesis:** Table 2 lists the *same* dates (11/14/26 → 8/9/27) for Type I minimum C3
   and minimum arrival v∞, the signature of a minimum pinned to a region boundary. That point has a
   transfer angle of 176.84°. Restricting ARES to θ ≤ 176.84° reproduces both handbook entries: C3 11.093
   (ref 11.11), v∞ 2.9145 km/s (ref 2.915), departure within 0.19 d of 11/14, arrival within 0.44 d of 8/9.
   ARES therefore agrees with the handbook model; the handbook's Type I region evidently stops ≈3.2° short
   of 180°. The reason for that boundary is not stated in the TM and remains an inference.

## Decision
* `transfer_config_t%min_sin_angle = 1e-3` (θ within ≈0.057° of 180°/0°): such transfers are flagged
  `ill_conditioned`, excluded from optimisation and marked status 8 in porkchop grids (never silently dropped).
* The validation suite records the unrestricted near-nodal optimum as **NOT VALIDATED** (no external
  reference) and tests the boundary hypothesis as the like-for-like comparison.

## Remaining uncertainty
Operational usefulness of near-nodal ballistic transfers needs a sensitivity metric (∂v∞/∂t) and a
broken-plane / DSM model before ARES can recommend them. Planned (ROADMAP: trajectory optimizer).
