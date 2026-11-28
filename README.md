# ARES by NuRichter

**Advanced Rocket & Interplanetary Engineering Simulator** — crafted by NuRichter Workspace.

Status: **milestone 1 (native scientific engine), version 0.1.0-dev.** This README describes what exists today.
The full programme (GUI, environment laboratory, terrain, ML, 3D) is planned in `docs/ROADMAP.md`.

**Live demo:** https://ares-demo-ivory.vercel.app — 2026 Earth→Mars porkchop, transfers and validation status, with
all numbers computed by the engine (see `demo/README.md`).

## What works now

* Native Modern Fortran (2018) engine: time scales (UTC/TAI/TT/TDB with IERS leap seconds), Kepler and
  universal-variable propagation, Izzo Lambert solver (multi-rev), RK4 / DP5(4) / DOP853 integrators,
  two-body and heliocentric n-body dynamics, a native JPL SPK reader (DE440s, 1849–2150; no SPICE
  dependency), DE441-tabulated and approximate ephemerides,
  patched-conic Earth→Mars transfer analysis, OpenMP porkchop grids, Type I/II launch-window optimisation.
* `ares` command-line tool and a self-contained C-ABI DLL with a Python (ctypes) binding.
* 149 automated checks pass (0 FAIL, 14 WARNING, 9 NOT VALIDATED), including comparison with the NASA
  Earth-to-Mars mission design handbook (NASA/TM-2010-216764), JPL Horizons DE441 and SciPy.

## Build and test (Windows, MinGW-w64 gfortran ≥ 16, CMake ≥ 3.24, Ninja)

```
python -I tools/fetch_kernels.py          # JPL DE440s kernel (32 MB, MD5-verified, not in git)
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
ctest --test-dir build
python -I -m unittest discover -s tests/python -v
```

Enable the per-commit verification hooks once per clone (build + all tests before every commit,
rejects AI/co-author attribution lines):

```
git config core.hooksPath .githooks
```

## Examples

```
build\ares optimize --dep-start 2026-09-01 --dep-end 2027-01-31 --tof-min 120 --tof-max 420 --type 2
build\ares transfer 2026-10-31 2027-08-19 --json
build\ares porkchop --dep-start 2026-08-01 --dep-end 2027-02-01 --tof-min 100 --tof-max 500 --out pc.csv
build\ares ephem 499 2026-11-28T12:00
build\ares bplane 2026-10-31 2027-08-19 --peri-alt 250 --inc 90
build\ares orient 499 2026-11-29
build\ares atm 11
```

The first command finds the 2026 Type II minimum-C3 transfer: departure 2026-10-31, arrival 2027-08-19,
C3 9.18 km²/s² (handbook: 9.144 on its 2-day grid). Epochs are UTC; results report which ephemeris was used.

```python
import sys; sys.path.insert(0, "python")
import ares
cfg = ares.MissionConfig(ephem_model=2)          # DE441 tabulated
best = ares.optimize(cfg, 2461284.5, 2461436.5, 120, 420, transfer_type=2)
print(best["c3_km2s2"], best["tof_days"])
```

## Documentation
* `docs/ENVIRONMENT_AUDIT.md` — measured hardware/software
* `docs/SYSTEM_ARCHITECTURE.md`, `docs/adr/` — decisions with evidence
* `docs/ASTRODYNAMICS.md` — models, equations, limitations
* `docs/TESTING_REPORT.md`, `docs/VALIDATION_PROTOCOL.md`, `docs/PERFORMANCE_REPORT.md`
* `docs/research/` — verified references (16 of a 500 target), datasets, decision log
* `workspace/` — execution log, current milestone, blockers, recovery guide

## Licence
MIT — see `LICENSE`. Third-party material and its licences: `THIRD_PARTY_NOTICES.md`.
ARES is an independent project and is not affiliated with NASA, JPL, ESA or ULA.
