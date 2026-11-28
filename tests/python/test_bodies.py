"""Body constant|GM|sun|([0-9.]+)s (fortran/core/ares_bodies.f90) checked against the JPL SSD pages stored in
data/planetary/raw/ (independent of the hand transcription in the Fortran source).

GM:     astro_par.html  'Planetary Masses' table (DE440)
Radii:  phys_par.html   equatorial radius column; sats_phys_par/ Moon mean radius
Sun:    'Center radii' line of the stored Horizons responses
"""
from __future__ import annotations

import html
import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "python"))
import ares  # noqa: E402
from ares.core import body_info as _bi  # noqa: E402,F401

RAW = ROOT / "data" / "planetary" / "raw"
RESULTS: list[dict] = []


def _text(path: Path) -> str:
    t = path.read_text(encoding="utf-8")
    t = re.sub(r"<script.*?</script>", "", t, flags=re.S)
    t = re.sub(r"<[^>]+>", "|", t)
    return html.unescape(re.sub(r"[\s|]+", "|", t))


def _gm_table() -> dict[str, float]:
    t = _text(RAW / "astro_par.html")
    out = {}
    for name in ("Mercury", "Venus", "Earth", "Moon", "Mars system", "Jupiter system", "Saturn system",
                 "Uranus system", "Neptune system"):
        m = re.search(r"\|" + re.escape(name).replace(r"\ ", r"\|") + r"\|([0-9]+\.[0-9]+)\|", t)
        if m:
            out[name] = float(m.group(1))
    m = re.search(r"heliocentric\|gravitational\|constant\|GM\|sun\|([0-9.]+)\|x\|10\|20", t)
    if m:
        out["Sun"] = float(m.group(1)) * 1e20 / 1e9   # m^3/s^2 -> km^3/s^2
    return out


def _radii() -> dict[str, float]:
    t = _text(RAW / "phys_par.html")
    out = {}
    for name in ("Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn", "Uranus", "Neptune"):
        m = re.search(r"\|" + name + r"\|([0-9]+\.?[0-9]*)\|", t)
        if m:
            out[name] = float(m.group(1))
    s = _text(RAW / "sats_phys_par.html")
    m = re.search(r"\|Earth\|Moon\|301\|[0-9.]+\|[0-9.]+\|DE440\|([0-9]+\.[0-9]+)\|", s)
    if m:
        out["Moon"] = float(m.group(1))
    hz = (ROOT / "data" / "ephemeris" / "horizons" / "horizons_499_helio_eclip.txt").read_text(encoding="utf-8")
    m = re.search(r"Center radii\s*:\s*([0-9]+\.?[0-9]*)", hz)
    if m:
        out["Sun"] = float(m.group(1))
    return out


CASES = [  # naif, GM key, radius key
    (10, "Sun", "Sun"), (199, "Mercury", "Mercury"), (299, "Venus", "Venus"), (399, "Earth", "Earth"),
    (301, "Moon", "Moon"), (499, "Mars system", "Mars"), (599, "Jupiter system", "Jupiter"),
    (699, "Saturn system", "Saturn"), (799, "Uranus system", "Uranus"), (899, "Neptune system", "Neptune"),
]


class TestBodies(unittest.TestCase):
    def test_against_jpl_pages(self):
        gm, rad = _gm_table(), _radii()
        for naif, gk, rk in CASES:
            b = ares.body_info(naif)
            self.assertIn(gk, gm, f"GM for {gk} not found on the JPL page")
            self.assertIn(rk, rad, f"radius for {rk} not found on the JPL page")
            dgm = abs(b["gm_km3s2"] - gm[gk]) / gm[gk]
            dr = abs(b["radius_km"] - rad[rk])
            for name, val, thr, unit in ((f"{naif} GM vs JPL page ({gk})", dgm, 1e-15, "relative"),
                                         (f"{naif} radius vs JPL page ({rk})", dr, 0.0, "km")):
                RESULTS.append({"name": name, "status": "PASS" if val <= thr else "FAIL", "measured": val,
                                "threshold": thr, "unit": unit, "note": "parsed from data/planetary/raw"})
            self.assertLessEqual(dgm, 1e-15, gk)
            self.assertEqual(dr, 0.0, rk)
            self.assertEqual(b["gm_is_system"], "system" in gk)

    def test_unknown_body_rejected(self):
        with self.assertRaises(ares.AresError):
            ares.body_info(12345)
        RESULTS.append({"name": "unknown NAIF id rejected", "status": "PASS", "measured": 1, "threshold": 1,
                        "unit": "", "note": ""})


def tearDownModule():
    rep = ROOT / "tests" / "reports"
    rep.mkdir(parents=True, exist_ok=True)
    counts = {s: sum(1 for r in RESULTS if r["status"] == s) for s in ("PASS", "FAIL", "WARNING")}
    (rep / "test_bodies.json").write_text(json.dumps({"suite": "test_bodies", "counts": counts, "checks": RESULTS},
                                                     indent=2), encoding="utf-8")


if __name__ == "__main__":
    unittest.main(verbosity=2)
