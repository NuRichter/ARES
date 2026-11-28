# Recovery Guide

Rebuild everything from a clean checkout:

```
python -I tools/fetch_kernels.py                         # DE440s (val_spk is SKIPPED without it)
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
ctest --test-dir build                                   # 7 Fortran suites
python -I -m unittest discover -s tests/python -v        # binding + SciPy equivalence
build\bench_porkchop                                      # performance
```

Regenerate derived files:

```
python -I tools/gen_rk_tableaux.py fortran/integration/ares_rk_tableaux.f90
python -I tools/horizons_to_csv.py data/ephemeris/horizons_daily/horizons_499_daily.txt data/ephemeris/processed/horizons_499_daily.csv
python -I tools/verify_references.py
```

Re-download Horizons data: the exact query parameters are in docs/research/DATASET_CATALOG.md.
Tests read data via `ARES_DATA_DIR` (CTest sets it to `<repo>/data`).

Long-running experiments: none in progress; `workspace/CHECKPOINTS/` will hold resumable state when ML
training starts.

Per-commit verification: `git config core.hooksPath .githooks` enables `.githooks/pre-commit`
(runs `sh tools/verify.sh`: build + 7 CTest suites + Python suite) and `.githooks/commit-msg`.
