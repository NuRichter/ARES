# Reference Software Audit

Audit date 2026-11-28. Metadata from the GitHub REST API (`gh api repos/<owner>/<repo>`); licence terms
confirmed by reading the licence files or README where GitHub reports `NOASSERTION`/none.
**Scope of this pass:** licence, language, activity and dependency constraints. Architecture study of each
code base is a separate, later task and is marked as such — nothing below claims a code review.

| Project | Licence (verified how) | Lang | Last push | Constraint for ARES |
|---|---|---|---|---|
| NASA GMAT (`nasa/GMAT`) | Apache-2.0 (GitHub SPDX) | C++ | 2026-11-10 | Permissive. Methods may be studied and re-implemented; code reuse would need Apache-2.0 notices. |
| NASA EMTG (`nasa/EMTG`) | NASA Open Source Agreement (README line 11) | C++ | 2024-11-08 | README: "all, except … SNOPT, are free software"; "configured to work best with SNOPT 7.6". ARES must not depend on SNOPT (spec §4). Bundles Boost 1.79 and CSPICE. |
| NASA Trick (`nasa/trick`) | NOSA 1.3 (LICENSE file) | C++ | 2026-11-20 | NOSA terms differ from MIT; study only, no code reuse. |
| NASA 42 (`ericstoneking/42`) | `License/` directory present; terms **not yet read** | C | 2026-10-21 | Treat as unknown until read. |
| NASA WorldWind Java | Apache-2.0 (root `Apache License 2.0.pdf`, README §License) | Java | 2026-10-31 | Permissive; bundles GDAL, JOGL, Jackson with own licences. |
| NASA WebWorldWind | GitHub: none; not yet read | JS | 2025-09-20 | Unknown. |
| OpenSpace | MIT (LICENSE.md read) | C++ | 2026-11-26 | Compatible with ARES MIT. |
| Basilisk (`AVSLab/basilisk`) | ISC (GitHub SPDX) | C | 2026-11-27 | Permissive. |
| Tudat (`tudat-team/tudat`) | BSD-3-Clause | C++ | archived | Archived; successor tudatpy (BSD-3, active 2026-11-28). |
| Orekit (`CS-SI/Orekit`, GitLab primary) | Apache-2.0 | Java | 2026-11-28 | Permissive; already cited for the TDB−TT convention. |
| NAIF SPICE | NAIF "Rules Regarding Use of SPICE" (page read): provisions "collectively provide a SPICE Software License"; acknowledgement encouraged | C/Fortran | — | Allowed as an **optional** backend (spec §4); native Fortran core stays independent. Redistribution clauses to be read in full before bundling. |
| PyVista | MIT | Python | 2026-11-25 | Candidate for 3D (GUI milestone). |
| ParaView | BSD-3-Clause | C++ | 2026-11-28 | Reference for scientific-visualisation UX. |
| CesiumJS | Apache-2.0 | JS | 2026-11-26 | Optional web visualisation only. |
| Blender | GPL (COPYING read) | C++ | 2026-11-28 | Use as an external tool via scripts; do not link GPL code into ARES. Assets produced with Blender are not GPL-encumbered by that use. |

## Policy derived from the audit
1. ARES implements methods from publications; it does not copy third-party source code.
2. When an equation or coefficient table is taken from a permissively licensed project, the project is
   credited in `THIRD_PARTY_NOTICES.md` (done for SciPy).
3. No dependency on commercial solvers (SNOPT) or GPL libraries in the ARES binaries.

## Pending (next passes)
* Architecture study: GMAT mission-sequence/resource model, EMTG phase/journey structure, Basilisk message
  passing, Tudat/tudatpy environment models — with links to the specific source files read.
* Read 42 and WebWorldWind licence terms; read the SPICE redistribution rules in full.
