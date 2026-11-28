"""Generate fortran/integration/ares_rk_tableaux.f90 from SciPy's published coefficients.

Coefficient provenance
  * Dormand-Prince 5(4): Dormand & Prince (1980), J. Comput. Appl. Math. 6(1):19-26,
    doi:10.1016/0771-050X(80)90013-3. Values as in scipy.integrate._ivp.rk.RK45.
  * DOP853: Hairer, Norsett & Wanner, "Solving Ordinary Differential Equations I", 2nd ed.,
    Springer 1993. Values as in scipy/integrate/_ivp/dop853_coefficients.py, which states they
    were taken from Hairer's Fortran DOP853 code.
SciPy is BSD-3-Clause licensed (see THIRD_PARTY_NOTICES.md). The coefficients are read from the
installed SciPy *source text* and emitted verbatim (string form) so no digits are lost.

Usage:  python -I tools/gen_rk_tableaux.py <output.f90>
"""
from __future__ import annotations

import ast
import sys
from fractions import Fraction
from pathlib import Path

import scipy  # noqa: F401  (location of the installed package)
from scipy.integrate._ivp import rk as _rk


def dop853_from_source() -> dict:
    src = Path(_rk.__file__).with_name("dop853_coefficients.py").read_text(encoding="utf-8")
    tree = ast.parse(src)
    a: dict[tuple[int, int], str] = {}
    c: list[str] = []
    e3_adj: dict[int, str] = {}
    e5: dict[int, str] = {}
    for node in tree.body:
        if not isinstance(node, ast.Assign) or len(node.targets) != 1:
            if isinstance(node, ast.AugAssign) and isinstance(node.target, ast.Subscript):
                name = node.target.value.id
                idx = node.target.slice.value
                if name == "E3":
                    e3_adj[idx] = ast.get_source_segment(src, node.value)
            continue
        tgt = node.targets[0]
        if isinstance(tgt, ast.Name) and tgt.id == "C":
            lst = node.value.args[0]
            c = [ast.get_source_segment(src, el) for el in lst.elts]
        elif isinstance(tgt, ast.Subscript) and isinstance(tgt.value, ast.Name):
            name = tgt.value.id
            sl = tgt.slice
            if name == "A" and isinstance(sl, ast.Tuple):
                i, j = (int(ast.literal_eval(x)) for x in sl.elts)
                a[(i, j)] = ast.get_source_segment(src, node.value)
            elif name == "E5":
                e5[int(ast.literal_eval(sl))] = ast.get_source_segment(src, node.value)
    return {"A": a, "C": c, "E3adj": e3_adj, "E5": e5}


def fstr(s: str) -> str:
    """Python float literal text -> Fortran real(dp) literal text."""
    s = s.strip()
    neg = s.startswith("-")
    if neg:
        s = s[1:]
    if "e" in s or "E" in s:
        mant, exp = s.lower().split("e")
        if "." not in mant:
            mant += ".0"
        out = f"{mant}e{int(exp)}_dp"
    else:
        if "." not in s:
            s += ".0"
        out = f"{s}_dp"
    return ("-" if neg else "") + out


def frac_str(fr: Fraction) -> str:
    if fr.denominator == 1:
        return f"{fr.numerator}.0_dp"
    return f"({fr.numerator}.0_dp/{fr.denominator}.0_dp)"


def emit_array(name: str, vals: list[str], shape: tuple[int, ...]) -> str:
    # one value per line keeps every line under the 132-column free-form limit
    body = ", &\n    ".join(vals)
    if len(shape) == 1:
        return f"  real(dp), parameter, public :: {name}({shape[0]}) = [ &\n    {body} ]\n"
    dims = ",".join(str(s) for s in shape)
    return (f"  real(dp), parameter, public :: {name}({dims}) = reshape([ &\n    {body} ], "
            f"[{dims}])\n")


def main(out: Path) -> None:
    # --- Dormand-Prince 5(4): exact rationals (SciPy stores them as Python fractions in rk.py)
    rk45 = _rk.RK45
    a5 = [[Fraction(x).limit_denominator(10**7) for x in row] for row in rk45.A]
    # verify rational reconstruction is exact to double precision
    for row_f, row in zip(a5, rk45.A):
        for fr, x in zip(row_f, row):
            assert float(fr) == float(x), (fr, x)
    c5 = [Fraction(x).limit_denominator(10**7) for x in rk45.C]
    b5 = [Fraction(x).limit_denominator(10**7) for x in rk45.B]
    e5 = [Fraction(x).limit_denominator(10**7) for x in rk45.E]
    for fr, x in zip(c5 + b5 + e5, list(rk45.C) + list(rk45.B) + list(rk45.E)):
        assert float(fr) == float(x), (fr, x)
    n5 = rk45.n_stages  # 6
    a5_full = [frac_str(a5[i][j]) if j < len(a5[i]) else "0.0_dp" for j in range(n5) for i in range(n5)]

    # --- DOP853 from source text
    d = dop853_from_source()
    ns = 12
    a8 = [["0.0_dp"] * ns for _ in range(ns)]
    for (i, j), v in d["A"].items():
        if i < ns and j < ns:
            a8[i][j] = fstr(v)
    b8 = ["0.0_dp"] * ns
    for (i, j), v in d["A"].items():
        if i == ns and j < ns:
            b8[j] = fstr(v)
    c8 = [fstr(v) for v in d["C"][:ns]]
    # E3 = B - adjustments at indices 0, 8, 11
    e3 = []
    for j in range(ns):
        if j in d["E3adj"]:
            e3.append(f"({b8[j]} - {fstr(d['E3adj'][j])})")
        else:
            e3.append(b8[j])
    e5d = [fstr(d["E5"][j]) if j in d["E5"] else "0.0_dp" for j in range(ns)]
    a8_colmajor = [a8[i][j] for j in range(ns) for i in range(ns)]

    lines = [
        "!> ARES by NuRichter — Runge-Kutta Butcher tableaux. GENERATED FILE: do not edit.",
        "!> Generator: tools/gen_rk_tableaux.py (reads SciPy " + scipy.__version__ + " source, BSD-3-Clause).",
        "!> DP5(4): Dormand & Prince 1980, doi:10.1016/0771-050X(80)90013-3.",
        "!> DOP853: Hairer, Norsett & Wanner, Solving ODEs I, 2nd ed., Springer 1993.",
        "module ares_rk_tableaux",
        "  use ares_kinds, only: dp",
        "  implicit none",
        "  private",
        f"  integer, parameter, public :: DP5_NS = {n5}",
        emit_array("DP5_C", [frac_str(x) for x in c5], (n5,)),
        emit_array("DP5_A", a5_full, (n5, n5)),
        emit_array("DP5_B", [frac_str(x) for x in b5], (n5,)),
        emit_array("DP5_E", [frac_str(x) for x in e5], (n5 + 1,)),
        f"  integer, parameter, public :: D8_NS = {ns}",
        emit_array("D8_C", c8, (ns,)),
        emit_array("D8_A", a8_colmajor, (ns, ns)),
        emit_array("D8_B", b8, (ns,)),
        emit_array("D8_E3", e3, (ns,)),
        emit_array("D8_E5", e5d, (ns,)),
        "end module ares_rk_tableaux",
        "",
    ]
    out.write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print(f"wrote {out}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(__doc__)
        raise SystemExit(2)
    main(Path(sys.argv[1]))
