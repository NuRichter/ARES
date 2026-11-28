# Dataset Catalog

All datasets below are in `data/`, were downloaded on 2026-11-28 via the official endpoints, and are
checked by tests.

| Path | Source | Content | Integrity | Licence / use |
|---|---|---|---|---|
| `data/ephemeris/raw/approx_pos.html` (+ `approx_pos_tables.txt`) | https://ssd.jpl.nasa.gov/planets/approx_pos.html | Keplerian elements Tables 1, 2a, 2b; error table | sha256 9f7b30ca81cc548a879565bb3f70e6899a38ff5877cb1ff16bb04892f9c4d742 | JPL/Caltech public web content; values transcribed into code |
| `data/ephemeris/horizons/horizons_{1,2,3,4,5,399,499}_helio_eclip.txt` | JPL Horizons API v1.2 | heliocentric states, ecliptic J2000, 2020-01-01..2036-01-01, 20 d | API text kept verbatim | JPL Horizons output (DE441) |
| `data/ephemeris/horizons_daily/horizons_{3,399,499}_daily.txt` | JPL Horizons API v1.2 | same frame, 2020-01-01..2045-01-01, 1 d (9 133 rows) | sha256 in `processed/*.csv` headers | as above |
| `data/ephemeris/processed/*.csv`, `data/ephemeris/validation/*.csv` | `tools/horizons_to_csv.py` | ARES CSV (jd_tdb, x..vz) with provenance header | source sha256 embedded | derived |
| `data/ephemeris/kernels/de440s.bsp` (**not committed**; `python -I tools/fetch_kernels.py`) | https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/planets/de440s.bsp | JPL DE440 short span 1849-12-26..2150-01-22; 14 type-2 segments (bodies 1–10, 199, 299, 301, 399) | MD5 3917ee56769db332790c751e2168843d (NAIF aa_checksums.txt), 32 726 016 bytes | JPL/NAIF public data product |
| `data/time/Leap_Second.dat` | https://hpiers.obspm.fr/iers/bul/bulc/Leap_Second.dat | TAI−UTC table, Bulletin C 72, expires 2027-06-28 | parsed by test_time | IERS public product |
| `data/planetary/raw/astro_par.html`, `phys_par.html` | JPL SSD | GM (DE440), radii | values transcribed into `ares_constants.f90` | JPL/Caltech public web content |

Horizons query parameters: `EPHEM_TYPE=VECTORS, CENTER=500@10, REF_PLANE=ECLIPTIC, REF_SYSTEM=ICRF,
OUT_UNITS=KM-S, VEC_TABLE=2, CSV_FORMAT=YES`. Mars (499) comes from satellite solution mar099 on DE441.

**Expiry to track:** `Leap_Second.dat` expires 2027-06-28 — re-download before then.
