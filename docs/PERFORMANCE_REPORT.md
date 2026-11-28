# ARES — Performance Report

Measured 2026-11-28, Ryzen 5 9600X (6C/12T), Windows 11, Release build (`-O2 -march=x86-64-v3`).

## Porkchop throughput (compute only) — `build/bench_porkchop.exe`

Grid: 2026 window, 0.25-day steps, 737 × 1601 = 1 179 937 Lambert transfers (DE441 tabulated ephemeris,
Hermite interpolation, Izzo Lambert, patched-conic Δv). Best of 3 runs.

| OpenMP threads | wall time [s] | transfers / s | speed-up |
|---:|---:|---:|---:|
| 1 | 0.488 | 2.42e6 | 1.00 |
| 2 | 0.247 | 4.78e6 | 1.98 |
| 4 | 0.130 | 9.08e6 | 3.75 |
| 6 | 0.092 | 1.28e7 | 5.30 |
| 12 | 0.063 | 1.87e7 | 7.75 |

Speed-up beyond 6 threads comes from SMT on 6 physical cores. 1-thread and 12-thread outputs are
byte-identical (checked with `cmp` on the CLI CSV), i.e. the parallel result is deterministic.

## CLI end-to-end porkchop (`ares porkchop`, 12 threads, same grid)

| Version | wall time | dominant cost |
|---|---:|---|
| initial (string-built CSV rows) | 13.3 s | output formatting |
| direct formatted records | 5.5 s | output formatting (100 MB CSV) |

Compute is ~1 % of CLI time; binary/HDF5 output is the next lever (ROADMAP).

## Idle behaviour
ARES has no resident process today: the CLI exits after each command and the Python binding loads the
DLL lazily on first call. Idle CPU/GPU usage is therefore zero by construction; no GPU context is created
by any ARES code. A resident GUI will need its own measurement.

## Not yet measured
Memory high-water marks, GPU anything, Monte Carlo batches, long n-body integrations.
