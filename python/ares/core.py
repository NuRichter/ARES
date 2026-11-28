"""ctypes binding to the ARES native Fortran engine (ares_capi shared library).

Design (docs/adr/ADR-001): Python orchestrates; all numerics run in Fortran. Calls are coarse
and batched (a whole porkchop grid per call), so the cross-language overhead is negligible.
The library is loaded lazily on first use; importing this module costs nothing.
"""
from __future__ import annotations

import ctypes as C
import os
from dataclasses import dataclass
from pathlib import Path

import numpy as np

STATUS = {
    0: "OK",
    1: "invalid input argument",
    2: "iteration did not converge",
    3: "no solution exists for the given inputs",
    4: "input outside model validity range",
    5: "file or data error",
    6: "integrator exceeded maximum number of steps",
    7: "integrator step size fell below minimum",
    8: "geometric singularity / ill-conditioned transfer plane",
}

EPHEM_AUTO, EPHEM_APPROX, EPHEM_TABLE, EPHEM_SPK = 0, 1, 2, 3
FRAME_ECLIPJ2000, FRAME_ICRF = 1, 2
OBJ_C3, OBJ_VINF_ARR, OBJ_DV_TOTAL = 1, 2, 3
ODE_RK4, ODE_DP54, ODE_DOP853 = 1, 2, 3

_D = C.c_double
_I = C.c_int
_PD = np.ctypeslib.ndpointer(dtype=np.float64, flags="C_CONTIGUOUS")
_PI = np.ctypeslib.ndpointer(dtype=np.int32, flags="C_CONTIGUOUS")

_lib: C.CDLL | None = None


class AresError(RuntimeError):
    def __init__(self, code: int, where: str):
        super().__init__(f"{where}: ARES status {code} ({STATUS.get(code, 'unknown')})")
        self.code = code


def _project_root() -> Path:
    return Path(__file__).resolve().parents[2]


def _find_library() -> Path:
    env = os.environ.get("ARES_CAPI_LIB")
    if env:
        return Path(env)
    root = _project_root()
    for cand in (root / "build" / "ares_capi.dll", root / "build" / "ares_capi.so",
                 root / "build" / "libares_capi.so", root / "build" / "ares_capi.dylib"):
        if cand.exists():
            return cand
    raise FileNotFoundError("ares_capi shared library not found; build with CMake or set ARES_CAPI_LIB")


def lib() -> C.CDLL:
    """Load the native library on first use (lazy: no cost at import time)."""
    global _lib
    if _lib is not None:
        return _lib
    L = C.CDLL(str(_find_library()))
    L.ares_capi_version.argtypes = [C.c_char_p, _I]
    L.ares_set_data_dir.argtypes = [C.c_char_p, _I]
    L.ares_utc_to_tdb.argtypes = [_D, C.POINTER(_D)]
    L.ares_tdb_to_utc.argtypes = [_D, C.POINTER(_D)]
    L.ares_lambert_solve.argtypes = [_D, _PD, _PD, _D, _I, _I, _I, _PD, _PD]
    L.ares_kepler_propagate.argtypes = [_PD, _PD, _D, _D, _PD, _PD]
    L.ares_ode_twobody.argtypes = [_D, _PD, _D, _I, _D, _D, _I, _PD, _PI]
    L.ares_ephem_state.argtypes = [_I, _D, _I, _I, _PD, _PD, C.POINTER(_I)]
    L.ares_transfer_compute.argtypes = [_PD, _D, _D, _PD, _PD]
    L.ares_porkchop.argtypes = [_PD, _D, _D, _I, _D, _D, _I, _PD, _PD, _PD, _PI]
    L.ares_optimize.argtypes = [_PD, _I, _I, _D, _D, _D, _D, _PD, _PD]
    L.ares_body_info.argtypes = [_I, C.POINTER(_D), C.POINTER(_D), C.POINTER(_I)]
    L.ares_atm_ussa76_eval.argtypes = [_D, _PD]
    L.ares_body_orientation.argtypes = [_I, _D, _I, _PD, _PD]
    for name in ("ares_capi_version", "ares_set_data_dir", "ares_utc_to_tdb", "ares_tdb_to_utc",
                 "ares_lambert_solve", "ares_kepler_propagate", "ares_ode_twobody", "ares_ephem_state",
                 "ares_transfer_compute", "ares_porkchop", "ares_optimize", "ares_body_info", "ares_atm_ussa76_eval", "ares_body_orientation"):
        getattr(L, name).restype = _I
    data = os.environ.get("ARES_DATA_DIR", str(_project_root() / "data"))
    b = data.encode()
    L.ares_set_data_dir(b, len(b))
    _lib = L
    return L


def _check(code: int, where: str) -> None:
    if code != 0:
        raise AresError(code, where)


def version() -> str:
    buf = C.create_string_buffer(64)
    lib().ares_capi_version(buf, 64)
    return buf.value.decode()


def utc_to_tdb(jd_utc: float) -> float:
    out = _D()
    _check(lib().ares_utc_to_tdb(jd_utc, C.byref(out)), "utc_to_tdb")
    return out.value


def lambert(mu: float, r1, r2, tof: float, nrev: int = 0, prograde: bool = True,
            lowpath: bool = True) -> tuple[np.ndarray, np.ndarray]:
    v1 = np.zeros(3); v2 = np.zeros(3)
    _check(lib().ares_lambert_solve(mu, np.ascontiguousarray(r1, float), np.ascontiguousarray(r2, float),
                              tof, nrev, int(prograde), int(lowpath), v1, v2), "lambert")
    return v1, v2


def kepler_propagate(r0, v0, dt: float, mu: float) -> tuple[np.ndarray, np.ndarray]:
    r = np.zeros(3); v = np.zeros(3)
    _check(lib().ares_kepler_propagate(np.ascontiguousarray(r0, float), np.ascontiguousarray(v0, float),
                                       dt, mu, r, v), "kepler_propagate")
    return r, v


def ode_twobody(mu: float, y0, t1: float, method: int = ODE_DOP853, rtol: float = 1e-10,
                atol: float = 1e-10, rk4_steps: int = 1000) -> tuple[np.ndarray, dict]:
    y1 = np.zeros(6); counts = np.zeros(3, dtype=np.int32)
    _check(lib().ares_ode_twobody(mu, np.ascontiguousarray(y0, float), t1, method, rtol, atol,
                                  rk4_steps, y1, counts), "ode_twobody")
    return y1, {"nfev": int(counts[0]), "naccept": int(counts[1]), "nreject": int(counts[2])}


def atmosphere_ussa76(z_km: float) -> dict:
    """U.S. Standard Atmosphere 1976 (valid -5..86 km geometric)."""
    out = np.zeros(10)
    _check(lib().ares_atm_ussa76_eval(z_km, out), "atmosphere_ussa76")
    keys = ("z_km", "h_km", "t_k", "tm_k", "p_pa", "rho_kgm3", "a_ms", "mu_kgms", "nu_m2s", "g_ms2")
    return {"model": "USSA1976", **{k: float(v) for k, v in zip(keys, out)}}


def body_orientation(naif: int, jd_tdb: float, mean: bool = False) -> dict:
    """IAU 2015 pole (RA, Dec), prime meridian W and its rate; matrix ICRF -> body-fixed (true model only)."""
    out = np.zeros(4)
    m = np.zeros(9)
    _check(lib().ares_body_orientation(naif, jd_tdb, int(mean), out, m), "body_orientation")
    res = {"model": "IAU2015 mean" if mean else "IAU2015 true", "pole_ra_deg": float(out[0]),
           "pole_dec_deg": float(out[1]), "w_deg": float(out[2]), "wdot_deg_per_day": float(out[3])}
    if not mean:
        res["icrf_to_body_fixed"] = m.reshape(3, 3, order="F")
    return res


def body_info(naif: int) -> dict:
    gm = _D(); r = _D(); sysflag = _I()
    _check(lib().ares_body_info(naif, C.byref(gm), C.byref(r), C.byref(sysflag)), "body_info")
    return {"gm_km3s2": gm.value, "radius_km": r.value, "gm_is_system": bool(sysflag.value)}


def ephem_state(naif: int, jd_tdb: float, model: int = EPHEM_AUTO, frame: int = FRAME_ECLIPJ2000):
    r = np.zeros(3); v = np.zeros(3); used = _I()
    _check(lib().ares_ephem_state(naif, jd_tdb, model, frame, r, v, C.byref(used)), "ephem_state")
    return r, v, used.value


@dataclass
class MissionConfig:
    dep_body: int = 399
    arr_body: int = 499
    ephem_model: int = EPHEM_AUTO
    park_alt_km: float = 200.0
    peri_alt_km: float = 400.0
    apo_alt_km: float = 400.0
    capture: bool = True
    nrev: int = 0

    def pack(self) -> np.ndarray:
        return np.array([self.dep_body, self.arr_body, self.ephem_model, self.park_alt_km,
                         self.peri_alt_km, self.apo_alt_km, 1.0 if self.capture else 0.0, self.nrev],
                        dtype=np.float64)


_TR_KEYS = ("jd_dep_tdb", "jd_arr_tdb", "tof_days", "c3_km2s2", "vinf_dep_kms", "dla_deg", "rla_deg",
            "vinf_arr_kms", "arr_dec_deg", "arr_ra_deg", "dv_dep_kms", "dv_arr_kms", "dv_total_kms",
            "transfer_angle_deg", "sma_km", "ecc", "inc_deg", "ephem_used_dep", "ephem_used_arr",
            "dep_body_substituted", "evaluations")


def _unpack(out: np.ndarray, vecs: np.ndarray) -> dict:
    d = {k: float(out[i]) for i, k in enumerate(_TR_KEYS)}
    d["r1_km"], d["v1_kms"], d["r2_km"], d["v2_kms"] = (vecs[0:3].copy(), vecs[3:6].copy(),
                                                       vecs[6:9].copy(), vecs[9:12].copy())
    return d


def transfer(cfg: MissionConfig, jd_dep_tdb: float, jd_arr_tdb: float) -> dict:
    out = np.zeros(24); vecs = np.zeros(12)
    _check(lib().ares_transfer_compute(cfg.pack(), jd_dep_tdb, jd_arr_tdb, out, vecs), "transfer")
    return _unpack(out, vecs)


def optimize(cfg: MissionConfig, dep_lo: float, dep_hi: float, tof_lo: float, tof_hi: float,
             objective: int = OBJ_C3, transfer_type: int = 0) -> dict:
    out = np.zeros(24); vecs = np.zeros(12)
    _check(lib().ares_optimize(cfg.pack(), objective, transfer_type, dep_lo, dep_hi, tof_lo, tof_hi,
                               out, vecs), "optimize")
    return _unpack(out, vecs)


def porkchop(cfg: MissionConfig, jd_dep0: float, dep_step: float, n_dep: int, tof0: float,
             tof_step: float, n_tof: int) -> dict:
    """Batched grid. Returned arrays have shape (n_tof, n_dep); invalid points are NaN and
    'status' holds the ARES status (8 = ill-conditioned near-180 deg plane)."""
    shape = (n_tof, n_dep)
    c3 = np.empty(shape); va = np.empty(shape); dv = np.empty(shape)
    st = np.empty(shape, dtype=np.int32)
    _check(lib().ares_porkchop(cfg.pack(), jd_dep0, dep_step, n_dep, tof0, tof_step, n_tof,
                               c3, va, dv, st), "porkchop")
    return {"jd_dep": jd_dep0 + dep_step*np.arange(n_dep), "tof_days": tof0 + tof_step*np.arange(n_tof),
            "c3": c3, "vinf_arr": va, "dv_total": dv, "status": st}
