"""Fetch JPL Horizons reference data for validating ARES body orientation (IAU rotation models).

1. Pole / equator: Sun position relative to a planet centre, in ICRF (REF_PLANE=FRAME) and in the planet's
   "body equator and node of date" (REF_PLANE=BODY). The rotation between the two is the IAU pole model.
2. Prime meridian: Mars sub-Earth point (QUANTITIES 14, 21), apparent planetodetic west longitude and
   latitude seen from the geocentre, with one-way light time. Times in TT (TIME_TYPE=TT) so no
   leap-second or Delta-T assumption enters (observer tables accept only UT or TT).

Raw API responses are stored in data/frames/horizons/ (provenance), parsed CSV in data/frames/validation/.
No API key or personal data is sent. Usage: python -I tools/fetch_frame_validation.py
"""
from __future__ import annotations

import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "frames" / "horizons"
OUT = ROOT / "data" / "frames" / "validation"
API = "https://ssd.jpl.nasa.gov/api/horizons.api"
SPAN = dict(START_TIME="'1960-01-01'", STOP_TIME="'2140-01-01'", STEP_SIZE="'1500 d'")
CENTERS = [199, 299, 499, 599, 699, 799, 899]


def query(params: dict, name: str) -> list[list[str]]:
    q = {"format": "text", **params}
    url = API + "?" + urllib.parse.urlencode(q, safe="'@")
    req = urllib.request.Request(url, headers={"User-Agent": "ARES-frame-validation/0.1"})
    with urllib.request.urlopen(req, timeout=120) as r:
        text = r.read().decode("utf-8")
    RAW.mkdir(parents=True, exist_ok=True)
    (RAW / f"{name}.txt").write_text(text, encoding="utf-8", newline="\n")
    lines = text.splitlines()
    if "$$SOE" not in lines:
        raise SystemExit(f"{name}: no $$SOE in response:\n" + text[:800])
    rows = lines[lines.index("$$SOE") + 1:lines.index("$$EOE")]
    time.sleep(1.0)
    return [[c.strip() for c in row.split(",")] for row in rows]


def vectors(center: int, plane: str) -> list[list[str]]:
    return query({"COMMAND": "'10'", "CENTER": f"'@{center}'", "EPHEM_TYPE": "'VECTORS'", "REF_PLANE": f"'{plane}'",
                  "REF_SYSTEM": "'ICRF'", "VEC_TABLE": "'1'", "CSV_FORMAT": "'YES'", "OUT_UNITS": "'KM-S'",
                  "VEC_LABELS": "'NO'", **SPAN}, f"sun_from_{center}_{plane.lower()}")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for c in CENTERS:
        f, b = vectors(c, "FRAME"), vectors(c, "BODY")
        assert len(f) == len(b) and all(x[0] == y[0] for x, y in zip(f, b))
        with (OUT / f"bodyeq_{c}.csv").open("w", encoding="utf-8", newline="\n") as o:
            o.write(f"# Horizons: Sun relative to {c}; ICRF (FRAME) and body equator & node of date (BODY), km\n")
            o.write("jd_tdb,x_icrf,y_icrf,z_icrf,x_beq,y_beq,z_beq\n")
            for x, y in zip(f, b):
                o.write(",".join([x[0]] + x[2:5] + y[2:5]) + "\n")
        print(f"bodyeq_{c}.csv: {len(f)} epochs")
    rows = query({"COMMAND": "'499'", "CENTER": "'500@399'", "EPHEM_TYPE": "'OBSERVER'", "QUANTITIES": "'14,21'",
                  "TIME_TYPE": "'TT'", "CAL_FORMAT": "'JD'", "ANG_FORMAT": "'DEG'", "EXTRA_PREC": "'YES'",
                  "CSV_FORMAT": "'YES'", **SPAN}, "mars_subearth")
    with (OUT / "mars_subearth.csv").open("w", encoding="utf-8", newline="\n") as o:
        o.write("# Horizons: Mars sub-observer point from geocentre; apparent planetodetic, WEST longitude; IAU_MARS\n")
        o.write("jd_tt,lon_west_deg,lat_detic_deg,lt_min\n")
        for r in rows:
            vals = [c for c in r if c]
            o.write(",".join(vals[:4]) + "\n")
    print(f"mars_subearth.csv: {len(rows)} epochs")


if __name__ == "__main__":
    main()
