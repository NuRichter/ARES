# ARES — Environment Audit

Audit performed 2026-11-28 on the primary development workstation. Every value below was measured by a
command in this session; nothing is assumed.

## Hardware

| Component | Measured | Command |
|---|---|---|
| CPU | AMD Ryzen 5 9600X, 6 cores / 12 threads, base 3.9 GHz | `Get-CimInstance Win32_Processor` |
| SIMD | `-march=native` resolves to `znver5`; AVX2, FMA, AVX-512F enabled | `gfortran -march=native -Q --help=target` |
| RAM | 31.1 GiB usable (2 x 16 GiB DDR5-4800); ~17 GiB free at audit time | `Win32_ComputerSystem`, `Win32_PhysicalMemory` |
| GPU | NVIDIA GeForce RTX 5060 Ti, **16 311 MiB** VRAM (14 033 MiB free), compute capability 12.0, 180 W power limit, PCIe gen 5 | `nvidia-smi` |
| GPU driver | 621.24 (CUDA UMD 13.5) | `nvidia-smi` |
| iGPU | AMD Radeon Graphics (present, unused) | `Win32_VideoController` |
| Storage | C: 91 GB free of ~999 GB | `Get-PSDrive` |

## Operating system

Windows 11 Pro 10.0.26300. WSL2 present with two distributions (`rescue`, `qosw-build`), both stopped; no
ARES build has been attempted under WSL or native Linux yet.

## Toolchain

| Tool | Version | Notes |
|---|---|---|
| gfortran | 16.2.0 (WinLibs MinGW-w64 UCRT, POSIX threads) | Fortran 2018 used; OpenMP 5.2; built with `--enable-offload-targets=nvptx-none` (offload **not yet tested**) |
| gcc | 16.2.0 | |
| CMake | 4.4.4 | primary build system |
| Ninja | 1.13.2 | generator |
| fpm | not installed | see ADR-002 |
| Intel ifx / LLVM flang / nvfortran | not installed | compiler matrix currently 1 compiler |
| CUDA toolkit | nvcc 13.1.115 | not used by ARES yet |
| MPI | not installed (`mpiexec` missing) | |
| HDF5 | not installed (no `h5dump`, no `h5py`) | |
| Python | 3.14.10 | |
| git 2.56, GitHub CLI | present | |
| Blender | **not found** | asset pipeline blocked until installed (workspace/BLOCKERS.md) |
| Docker | not installed | optional per spec |

### Python packages present

numpy 2.5.4, scipy 1.18.1, pandas 3.1.1, matplotlib 3.11.2, scikit-learn 1.9.1, scikit-image 0.26.0,
torch 2.15.0+cu134 (`torch.cuda.is_available() == True`, device RTX 5060 Ti, CUDA 13.4), onnx 1.23.2,
onnxruntime 1.31.1, fastapi 0.162.4, numba, PyMuPDF.

Missing: PySide6, VTK, PyVista, h5py, pyarrow, pytest. PySide6/VTK wheel availability for Python 3.14
must be verified before the GUI milestone (ADR pending).

## Network / research tooling

Working: HTTPS to JPL SSD (Horizons API, SSD pages), NASA NTRS API, IERS, Crossref API, web search.
Browser automation tools are configured but were not needed.

## Resource-conscious defaults derived from the audit

* CPU parallelism: OpenMP, thread count from `OMP_NUM_THREADS` (default = 12 logical CPUs).
  Measured porkchop scaling: 7.75x at 12 threads (docs/PERFORMANCE_REPORT.md).
* GPU: not initialised by any ARES component. CUDA is only relevant for the future ML milestone.
* Idle: ARES is currently a CLI + library; no resident process, no background workers.
