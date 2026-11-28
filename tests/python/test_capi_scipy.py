"""Cross-implementation validation through the C ABI.

1. ARES DOP853 / DP5(4) vs SciPy solve_ivp (independent implementation of the same published
   methods and step-size controller). If the implementations are equivalent, the number of
   function evaluations and accepted/rejected steps must agree and final states must agree to
   near round-off.
2. Python binding smoke tests (transfer, porkchop batch, error propagation).

Run:  python -I -m unittest discover -s tests/python -v      (from the project root)
Writes tests/reports/test_capi_scipy.json.
"""
from __future__ import annotations

import json
import math
import sys
import unittest
from pathlib import Path

import numpy as np
from scipy.integrate import solve_ivp

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "python"))
import ares  # noqa: E402
from ares import core  # noqa: E402

MU = 398600.435507
RESULTS: list[dict] = []


def _record(name, status, measured, threshold, unit="", note=""):
    RESULTS.append({"name": name, "status": status, "measured": measured, "threshold": threshold,
                    "unit": unit, "note": note})


def _orbit(e, p, nu=0.2):
    # perifocal -> inertial with fixed angles (same as ARES coe_to_rv)
    inc, raan, argp = 1.1, 0.4, 4.9
    r = p/(1 + e*math.cos(nu))
    rpf = np.array([r*math.cos(nu), r*math.sin(nu), 0.0])
    vpf = math.sqrt(MU/p)*np.array([-math.sin(nu), e + math.cos(nu), 0.0])
    co, so, cw, sw, ci, si = (math.cos(raan), math.sin(raan), math.cos(argp), math.sin(argp),
                              math.cos(inc), math.sin(inc))
    q = np.array([[co*cw - so*sw*ci, -co*sw - so*cw*ci, so*si],
                  [so*cw + co*sw*ci, -so*sw + co*cw*ci, -co*si],
                  [sw*si, cw*si, ci]])
    return np.concatenate([q @ rpf, q @ vpf])


def _rhs(t, y):
    r = y[:3]
    return np.concatenate([y[3:], -MU*r/np.linalg.norm(r)**3])


class TestScipyEquivalence(unittest.TestCase):
    CASES = [("LEO e=0.001", 0.001, 6878.0), ("GTO e=0.73", 0.73, 11600.0), ("HEO e=0.95", 0.95, 13000.0)]

    def _compare(self, method_ares, method_scipy, rtol, atol):
        for name, e, p in self.CASES:
            y0 = _orbit(e, p)
            a = p/(1 - e*e)
            tf = 3*2*math.pi*math.sqrt(a**3/MU)
            ya, cnt = ares.ode_twobody(MU, y0, tf, method_ares, rtol, atol)
            sol = solve_ivp(_rhs, (0.0, tf), y0, method=method_scipy, rtol=rtol, atol=atol)
            ys = sol.y[:, -1]
            dpos = float(np.linalg.norm(ya[:3] - ys[:3]) / a)
            same_nfev = cnt["nfev"] == sol.nfev
            label = f"{method_scipy} {name}"
            _record(f"{label}: nfev ARES={cnt['nfev']} SciPy={sol.nfev}", "PASS" if same_nfev else "FAIL",
                    float(abs(cnt["nfev"] - sol.nfev)), 0.0, "evaluations",
                    "identical step sequence expected for identical algorithms")
            ok = dpos <= 1e-9
            _record(f"{label}: final position difference / a", "PASS" if ok else "FAIL", dpos, 1e-9)
            self.assertTrue(same_nfev, f"{label}: nfev {cnt['nfev']} vs {sol.nfev}")
            self.assertLessEqual(dpos, 1e-9, label)

    def test_dop853(self):
        self._compare(core.ODE_DOP853, "DOP853", 1e-10, 1e-10)

    def test_dp54(self):
        self._compare(core.ODE_DP54, "RK45", 1e-9, 1e-9)


class TestBinding(unittest.TestCase):
    def test_version(self):
        self.assertTrue(ares.version().startswith("0.1"))
        _record("binding version string", "PASS", 1.0, 1.0)

    def test_transfer_matches_handbook_point(self):
        cfg = ares.MissionConfig(ephem_model=core.EPHEM_TABLE, park_alt_km=407.0)
        # NASA/TM-2010-216764 Table 2: 10/31/26 -> 8/19/27, C3 9.144 km^2/s^2
        jd1 = ares.utc_to_tdb(2461344.5)
        jd2 = ares.utc_to_tdb(2461636.5)
        tr = ares.transfer(cfg, jd1, jd2)
        d = abs(tr["c3_km2s2"] - 9.144)
        _record("binding transfer at handbook 2026 Type II dates: |C3 - 9.144|",
                "PASS" if d <= 0.05 else "FAIL", d, 0.05, "km^2/s^2")
        self.assertLessEqual(d, 0.05)

    def test_porkchop_batch_and_status(self):
        cfg = ares.MissionConfig(ephem_model=core.EPHEM_TABLE)
        pc = ares.porkchop(cfg, ares.utc_to_tdb(2461300.5), 1.0, 120, 120.0, 2.0, 160)
        self.assertEqual(pc["c3"].shape, (160, 120))
        valid = pc["status"] == 0
        cmin = float(np.nanmin(np.where(valid, pc["c3"], np.nan)))
        # minimum must agree with the optimizer to grid resolution (~0.05)
        opt = ares.optimize(cfg, 2461300.5, 2461419.5, 120.0, 438.0, core.OBJ_C3)
        d = cmin - opt["c3_km2s2"]
        ok = -1e-9 <= d <= 0.1
        _record("porkchop grid min vs optimizer min (grid >= optimum)", "PASS" if ok else "FAIL", d, 0.1,
                "km^2/s^2")
        self.assertTrue(ok)

    def test_error_propagates(self):
        with self.assertRaises(ares.AresError) as ctx:
            ares.lambert(MU, [7000, 0, 0], [14000, 0, 0], 3600.0)   # 0-deg transfer: singular
        self.assertEqual(ctx.exception.code, 8)
        _record("binding raises AresError(8) on singular Lambert geometry", "PASS", 1.0, 1.0)


def tearDownModule():
    rep = ROOT / "tests" / "reports"
    rep.mkdir(parents=True, exist_ok=True)
    counts = {s: sum(1 for r in RESULTS if r["status"] == s) for s in ("PASS", "FAIL", "WARNING")}
    (rep / "test_capi_scipy.json").write_text(json.dumps(
        {"suite": "test_capi_scipy", "counts": counts, "checks": RESULTS}, indent=2), encoding="utf-8")


if __name__ == "__main__":
    unittest.main(verbosity=2)
