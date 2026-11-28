"""Build the data files for the ARES web demo from the native Fortran engine.

Every number in demo/web/data/ is computed here by the ARES Fortran engine through the Python
binding (python/ares -> ares_capi DLL). The web page performs no orbital mechanics of its own: it only
looks up, formats and draws these values. Re-run after any engine change:

    python -I demo/tools/build_demo_data.py

Outputs
  data/porkchop_2026.json   2026 window grid: C3, v_inf arrival, dv total, DLA, RLA, transfer angle, status
  data/transfers.json       highlighted transfers with sampled heliocentric arcs (Kepler propagation)
  data/orbits.json          Earth and Mars daily positions (DE441 tabulated ephemeris)
  data/opportunities.json   optimal C3 per opportunity 2026-2043 vs NASA/TM-2010-216764 Table 1
  data/validation.json      counts from tests/reports/*.json
  data/provenance.json      engine version, git commit, build time, sources
"""
from __future__ import annotations

import datetime as dt
import glob
import json
import math
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "python"))
import ares  # noqa: E402
from ares import core  # noqa: E402

OUT = ROOT / "demo" / "web" / "data"
GM_SUN = 132712440041.279419   # km^3/s^2, DE440 via JPL SSD (same value as ares_constants.f90)
JD_UNIX0 = 2440587.5


def jd_from_date(y: int, m: int, d: int) -> float:
    return (dt.datetime(y, m, d, tzinfo=dt.timezone.utc).timestamp() / 86400.0) + JD_UNIX0


def iso(jd_utc: float) -> str:
    t = dt.datetime.fromtimestamp((jd_utc - JD_UNIX0) * 86400.0, tz=dt.timezone.utc)
    return t.strftime("%Y-%m-%dT%H:%MZ")


def tdb_to_utc(jd_tdb: float) -> float:
    # UTC = TDB - (32.184 + 37 + TDB-TT) s; the periodic term (< 1.7 ms) is negligible at minute resolution
    return jd_tdb - (32.184 + 37.0) / 86400.0


def r3(x: float, n: int = 4):
    return None if x is None or not math.isfinite(x) else round(float(x), n)


CFG = ares.MissionConfig(ephem_model=core.EPHEM_TABLE, park_alt_km=200.0, peri_alt_km=400.0, apo_alt_km=400.0)


def transfer_record(tr: dict, label: str, note: str = "") -> dict:
    return {
        "label": label, "note": note,
        "departure_utc": iso(tdb_to_utc(tr["jd_dep_tdb"])), "arrival_utc": iso(tdb_to_utc(tr["jd_arr_tdb"])),
        "jd_dep_tdb": r3(tr["jd_dep_tdb"], 5), "jd_arr_tdb": r3(tr["jd_arr_tdb"], 5),
        "tof_days": r3(tr["tof_days"], 2), "c3_km2s2": r3(tr["c3_km2s2"]), "vinf_dep_kms": r3(tr["vinf_dep_kms"]),
        "dla_deg": r3(tr["dla_deg"], 2), "rla_deg": r3(tr["rla_deg"], 2), "vinf_arr_kms": r3(tr["vinf_arr_kms"]),
        "dv_dep_kms": r3(tr["dv_dep_kms"]), "dv_arr_kms": r3(tr["dv_arr_kms"]), "dv_total_kms": r3(tr["dv_total_kms"]),
        "transfer_angle_deg": r3(tr["transfer_angle_deg"], 3), "sma_km": r3(tr["sma_km"], 0), "ecc": r3(tr["ecc"], 5),
        "inc_deg": r3(tr["inc_deg"], 3),
    }


def arc(tr: dict, n: int = 160) -> list[list[float]]:
    pts = []
    tof = tr["tof_days"] * 86400.0
    for k in range(n + 1):
        r, _ = ares.kepler_propagate(tr["r1_km"], tr["v1_kms"], tof * k / n, GM_SUN)
        pts.append([round(r[0] / 1e6, 4), round(r[1] / 1e6, 4)])   # 1e6 km, ecliptic x-y
    return pts


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)

    # ---- 2026 porkchop grid (departure x time of flight), every cell via ares.transfer
    d0 = ares.utc_to_tdb(jd_from_date(2026, 8, 1))
    nd, nt, ds, ts, t0 = 93, 176, 2.0, 2.0, 100.0          # departures 2026-08-01..2027-01-27, TOF 100..450 d
    fields = ["c3", "vinf_arr", "dv_total", "dla", "rla", "angle", "status"]
    grid = {f: [] for f in fields}
    for j in range(nt):
        for i in range(nd):
            jd1 = d0 + i * ds
            jd2 = jd1 + t0 + j * ts
            try:
                tr = ares.transfer(CFG, jd1, jd2)
                st = 0
                ang = tr["transfer_angle_deg"]
                if abs(math.sin(math.radians(ang))) < 1e-3:
                    st = 8                                     # same conditioning guard as the engine (ADR-005)
                vals = [tr["c3_km2s2"], tr["vinf_arr_kms"], tr["dv_total_kms"], tr["dla_deg"], tr["rla_deg"], ang]
            except ares.AresError as e:
                st = e.code
                vals = [None] * 6
            for f, v in zip(fields[:-1], vals):
                grid[f].append(r3(v, 3) if f in ("c3", "vinf_arr", "dv_total") else r3(v, 2))
            grid["status"].append(st)
    pork = {"departure_start_utc": "2026-08-01", "jd_dep0_tdb": d0, "dep_step_days": ds, "n_dep": nd,
            "tof0_days": t0, "tof_step_days": ts, "n_tof": nt, "layout": "row-major by TOF: index = j*n_dep + i",
            "units": {"c3": "km^2/s^2", "vinf_arr": "km/s", "dv_total": "km/s", "dla": "deg", "rla": "deg",
                      "angle": "deg"},
            "frame": "heliocentric ecliptic J2000; DLA/RLA in ICRF",
            "mission": "Earth 200 km circular parking orbit -> Mars capture 400 km circular",
            "ephemeris": "JPL Horizons DE441, tabulated (ARES EPHEM_TABLE)", **grid}
    (OUT / "porkchop_2026.json").write_text(json.dumps(pork, separators=(",", ":")), encoding="utf-8")

    # ---- highlighted transfers
    transfers = []
    best2 = ares.optimize(CFG, d0, d0 + 180, 120.0, 420.0, core.OBJ_C3, 2)
    transfers.append({**transfer_record(best2, "2026 Type II minimum C3 (ARES optimum)",
                      "Grid scan + Nelder-Mead. NASA/TM-2010-216764: 9.144 km^2/s^2 on a 2-day grid."), "arc": arc(best2)})
    tI = ares.transfer(CFG, ares.utc_to_tdb(jd_from_date(2026, 11, 14)), ares.utc_to_tdb(jd_from_date(2027, 8, 9)))
    transfers.append({**transfer_record(tI, "2026 Type I at handbook dates (11/14/26 -> 8/9/27)",
                      "Handbook: C3 11.11 km^2/s^2, v_inf 2.915 km/s. Near-180 deg region discussed in ADR-005."),
                      "arc": arc(tI)})
    m2020 = ares.transfer(CFG, ares.utc_to_tdb(jd_from_date(2020, 7, 17) + 0.5),
                          ares.utc_to_tdb(jd_from_date(2021, 2, 18) + 20.73 / 24))
    transfers.append({**transfer_record(m2020, "Mars 2020 geometry (2020-07-17 -> 2021-02-18)",
                      "ULA brochure: C3 14.49, DLA 35.32, RLA 13.93 (launch date of those values inferred)."),
                      "arc": arc(m2020)})

    # ---- opportunities 2026-2043 vs handbook Table 1
    ref = [(2026, 9.144, 2), (2028, 8.928, 2), (2031, 8.237, 2), (2033, 7.781, 2), (2035, 10.19, 1),
           (2037, 14.84, 2), (2039, 12.17, 2), (2041, 9.818, 2), (2043, 8.969, 2)]
    c0 = jd_from_date(2026, 11, 5)
    opps = []
    for year, c3ref, ttype in ref:
        center = c0 + 779.94 * round((jd_from_date(year, 11, 5) - c0) / 779.94)
        lo = ares.utc_to_tdb(center - 110.0)
        best = ares.optimize(CFG, lo, lo + 220.0, 100.0, 460.0, core.OBJ_C3, ttype)
        rec = transfer_record(best, f"{year} Type {'I' if ttype == 1 else 'II'} minimum C3")
        rec.update({"year": year, "type": ttype, "c3_handbook": c3ref, "delta_c3": r3(best["c3_km2s2"] - c3ref)})
        opps.append(rec)
        transfers.append({**rec, "arc": arc(best)})
    (OUT / "opportunities.json").write_text(json.dumps(
        {"reference": "NASA/TM-2010-216764, Table 1 (Burke, Falck & McGuire 2010), https://ntrs.nasa.gov/citations/20100037210",
         "acceptance": "|dC3| <= 0.1 km^2/s^2 (PASS band used by tests/scientific_validation/val_earth_mars.f90)",
         "rows": opps}, indent=1), encoding="utf-8")
    (OUT / "transfers.json").write_text(json.dumps({"units": "arc points in 1e6 km, heliocentric ecliptic J2000 x-y",
                                                     "propagator": "ARES universal-variable Kepler (ares_kepler_propagate)",
                                                     "transfers": transfers}, separators=(",", ":")), encoding="utf-8")

    # ---- planet positions (daily), 2020-01-02 .. 2044-12-30
    start = ares.utc_to_tdb(jd_from_date(2020, 1, 2))
    days = int(jd_from_date(2044, 12, 30) - jd_from_date(2020, 1, 2))
    orbits = {"jd0_tdb": start, "step_days": 1.0, "units": "1e6 km, heliocentric ecliptic J2000 x-y",
              "ephemeris": "JPL Horizons DE441, tabulated (ARES EPHEM_TABLE)"}
    for naif, name in ((399, "earth"), (499, "mars")):
        xs = []
        for k in range(days + 1):
            r, _, _ = ares.ephem_state(naif, start + k, core.EPHEM_TABLE)
            xs.append([round(r[0] / 1e6, 3), round(r[1] / 1e6, 3)])
        orbits[name] = xs
    (OUT / "orbits.json").write_text(json.dumps(orbits, separators=(",", ":")), encoding="utf-8")

    # ---- validation counts
    suites = []
    for f in sorted(glob.glob(str(ROOT / "tests" / "reports" / "*.json"))):
        d = json.loads(Path(f).read_text(encoding="utf-8"))
        c = d["counts"]
        suites.append({"suite": d["suite"], "PASS": c.get("PASS", 0), "FAIL": c.get("FAIL", 0),
                       "WARNING": c.get("WARNING", 0), "NOT_VALIDATED": c.get("NOT_VALIDATED", 0)})
    (OUT / "validation.json").write_text(json.dumps({"suites": suites}, indent=1), encoding="utf-8")

    commit = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--short", "HEAD"], capture_output=True,
                            text=True).stdout.strip()
    (OUT / "provenance.json").write_text(json.dumps({
        "engine": f"ARES {ares.version()} (Fortran 2018 core via C ABI)", "git_commit": commit,
        "built_utc": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%MZ"),
        "sources": [
            {"name": "JPL Horizons (DE441)", "url": "https://ssd.jpl.nasa.gov/horizons/"},
            {"name": "NASA/TM-2010-216764", "url": "https://ntrs.nasa.gov/citations/20100037210"},
            {"name": "IERS Bulletin C leap seconds", "url": "https://hpiers.obspm.fr/iers/bul/bulc/Leap_Second.dat"},
            {"name": "Izzo (2015) Lambert solver", "url": "https://doi.org/10.1007/s10569-014-9587-y"}],
    }, indent=1), encoding="utf-8")
    for p in sorted(OUT.glob("*.json")):
        print(f"{p.name:22s} {p.stat().st_size/1024:8.1f} KiB")


if __name__ == "__main__":
    main()
