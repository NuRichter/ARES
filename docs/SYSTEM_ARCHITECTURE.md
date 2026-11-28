# ARES — System Architecture (as built, milestone 1)

```
            ┌──────────────────────────┐        ┌──────────────────────────────┐
  user ───► │ ares CLI (app/)          │        │ Python layer (python/ares)   │ ◄── scripts, tests,
            │ ephem/transfer/optimize/ │        │ ctypes, lazy DLL load        │     future GUI / ML
            │ porkchop, JSON/CSV out   │        └──────────────┬───────────────┘
            └────────────┬─────────────┘                       │ batched C ABI calls
                         │ static link                ┌────────▼─────────┐
                         ▼                            │ ares_capi.dll    │ fortran/capi
            ┌─────────────────────────────────────────┴──────────────────┴───┐
            │                 ares_core (Fortran 2018, OpenMP)               │
            │ core: kinds · constants · status · time · version              │
            │ mathematics: vec        orbital: kepler · lambert              │
            │ ephemeris: approx · table · facade (lazy table cache)          │
            │ integration: rk_tableaux (generated) · ode                      │
            │ physics: dynamics       optimization: neldermead                │
            │ trajectory: transfer (patched conic, porkchop, optimizer)       │
            │ io: JSON/number formatting                                      │
            └──────────────────────────────┬──────────────────────────────────┘
                                           │ reads
                                 data/ (ephemeris CSV, leap seconds)
```

Not yet built (no code exists): GUI, backend service, database, HDF5 storage, environment models,
terrain, ML, 3D visualisation, assets. See ROADMAP.md.

## Source layout
```
app/                 CLI
fortran/<subsystem>/ scientific core (one module per file)
fortran/capi/        C ABI
python/ares/         ctypes binding
tests/unit|scenarios|scientific_validation|python/
tests/reports/       JSON results (generated)
benchmarks/          performance programs
tools/               data conversion, coefficient generation, reference verification
data/                downloaded datasets with provenance
docs/                documentation, ADRs, research
workspace/           execution log, milestone, blockers, recovery
```

## Concurrency model
OpenMP `parallel do collapse(2)` over porkchop/optimizer grids. Ephemeris tables are preloaded before the
parallel region; lazy loads are serialised with a named critical section. Results are deterministic across
thread counts (verified byte-identical).
