# Blockers and Open Decisions

| # | Item | Impact | Needed from |
|---|---|---|---|
| B-1 | Project licence not chosen (no LICENSE file) | repository is "all rights reserved" by default; blocks public release / contributions | owner decision |
| B-2 | Blender not installed | 3D asset pipeline (spec §8.3) cannot start | install Blender |
| B-3 | PySide6 / VTK not installed; Python 3.14 wheel availability unverified | GUI milestone | research + install |
| B-4 | HDF5 (library + h5py) not installed | large-array storage (spec §12) | install / ADR |
| B-5 | Only one Fortran compiler available | compiler matrix (spec §11.5) | install ifx and/or LLVM flang |
| B-6 | Curtis textbook values unverifiable | 2 regression checks remain UNVERIFIED RECALL | access to the book |
| B-7 | Horizons tables end 2045-01-01 | high-fidelity ephemeris span | native SPK reader (roadmap) |
| B-8 | IERS Leap_Second.dat expires 2027-06-28 | UTC conversions after that date | re-download |
