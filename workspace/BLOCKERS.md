# Blockers and Open Decisions

| # | Item | Impact | Needed from |
|---|---|---|---|
| B-1 | ~~Project licence not chosen~~ **resolved 2026-11-28: MIT** (`LICENSE`) | — | — |
| B-2 | Blender not installed | 3D asset pipeline (spec §8.3) cannot start | install Blender |
| B-3 | PySide6 / VTK not installed; Python 3.14 wheel availability unverified | GUI milestone | research + install |
| B-4 | HDF5 (library + h5py) not installed | large-array storage (spec §12) | install / ADR |
| B-5 | Only one Fortran compiler available | compiler matrix (spec §11.5) | install ifx and/or LLVM flang |
| B-6 | Curtis textbook values unverifiable | 2 regression checks remain UNVERIFIED RECALL | access to the book |
| B-7 | ~~Horizons tables end 2045-01-01~~ **resolved 2026-11-29**: native SPK reader, DE440s 1849–2150 | — | — |
| B-9 | gfortran 16.2 MinGW runtime defect (unformatted read corrupts internal reads) | worked around (D-011); other compilers untested | optional: report upstream with the 20-line reproducer (owner decision) |
| B-8 | IERS Leap_Second.dat expires 2027-06-28 | UTC conversions after that date | re-download |
