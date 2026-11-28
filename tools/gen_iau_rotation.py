"""Generate fortran/ephemeris/ares_iau_rotation_data.f90 from the NAIF text PCK pck00011.tpc.

The constants (IAU WGCCRE 2015 report, Archinal et al. 2018, as packaged by NAIF) are copied as their
decimal text, so the Fortran literals are exactly the kernel's values. Nothing is typed by hand.

SPICE text-kernel semantics used (NAIF "PCK Required Reading"):
  RA  = RA0 + RA1 T + RA2 T^2 + sum_k NUT_PREC_RA[k]  * sin(theta_k)      T: Julian centuries TDB from J2000
  DEC = DEC0 + DEC1 T + DEC2 T^2 + sum_k NUT_PREC_DEC[k] * cos(theta_k)
  W   = PM0 + PM1 d + PM2 d^2   + sum_k NUT_PREC_PM[k]  * sin(theta_k)      d: days TDB from J2000
  theta_k = A_k + B_k T (+ C_k T^2 when BODYn_MAX_PHASE_DEGREE = 2); angles of the system barycentre n.

Usage: python -I tools/gen_iau_rotation.py [path/to/pck00011.tpc]
"""
from __future__ import annotations

import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "data" / "ephemeris" / "kernels" / "pck00011.tpc"
DST = ROOT / "fortran" / "ephemeris" / "ares_iau_rotation_data.f90"
BODIES = [10, 199, 299, 399, 301, 499, 599, 699, 799, 899]   # Sun, planets, Moon
NAMES = {10: "Sun", 199: "Mercury", 299: "Venus", 399: "Earth", 301: "Moon", 499: "Mars", 599: "Jupiter",
         699: "Saturn", 799: "Uranus", 899: "Neptune"}
MAXANG = 30


def parse(text: str) -> dict[str, list[str]]:
    """Assignments inside \\begindata blocks: NAME = ( v v ... ) or NAME = v. Values kept as text."""
    out: dict[str, list[str]] = {}
    data = []
    on = False
    for line in text.splitlines():
        s = line.strip()
        if s == "\\begindata":        # SPICE: the token must stand alone on its line (prose mentions it too)
            on = True
            continue
        if s == "\\begintext":
            on = False
            continue
        if on:
            data.append(line)
    blob = "\n".join(data)
    seen: set[str] = set()
    for m in re.finditer(r"([A-Z0-9_]+)\s*(\+?=)\s*(\([^)]*\)|\S+)", blob):
        name, op, val = m.group(1), m.group(2), m.group(3).strip("()")
        toks = [t for t in re.split(r"[\s,]+", val) if t]
        if any(t.startswith("'") for t in toks):
            continue
        toks = [t.replace("D", "E").replace("d", "e") for t in toks]
        if op == "=" and name in seen:
            raise SystemExit(f"{name} assigned twice in data blocks")
        seen.add(name)
        out[name] = out.get(name, []) + toks if op == "+=" else toks
    return out


def lit(t: str) -> str:
    t = t.lstrip("+")
    if not re.search(r"[.eE]", t):
        t += ".0"
    return t + "_dp"


def emit_array(name: str, decl: str, vals: list[str], shape: str | None = None) -> list[str]:
    items = [lit(v) for v in vals]
    lines, cur = [], ""
    for it in items:
        if len(cur) + len(it) + 2 > 96:
            lines.append(cur.rstrip())
            cur = ""
        cur += it + ", "
    lines.append(cur.rstrip(", "))
    body = (" &\n      ").join(lines)
    if shape:
        return [f"  {decl} :: {name}({shape.strip('[]')}) = reshape([ &\n      {body}], {shape})"]
    return [f"  {decl} :: {name} = [ &\n      {body}]"]


def main() -> None:
    raw = SRC.read_bytes()
    md5 = hashlib.md5(raw).hexdigest()
    kv = parse(raw.decode("utf-8"))
    ra, dec, pm, nang, ang, nra, ndec, npm = [], [], [], [], [], [], [], []
    for b in BODIES:
        sysid = b // 100 if b >= 100 else 0
        def three(key):
            v = kv[f"BODY{b}_{key}"]
            return (v + ["0"] * 3)[:3]
        ra += three("POLE_RA"); dec += three("POLE_DEC"); pm += three("PM")
        a = kv.get(f"BODY{sysid}_NUT_PREC_ANGLES", []) if sysid else []
        deg = int(kv.get(f"BODY{sysid}_MAX_PHASE_DEGREE", ["1"])[0]) if sysid else 1
        per = deg + 1
        n = len(a) // per
        if n > MAXANG:
            raise SystemExit(f"body {b}: {n} angles > MAXANG")
        rows = []
        for k in range(MAXANG):
            if k < n:
                c = a[k * per:(k + 1) * per]
                rows += (c + ["0"] * 3)[:3]
            else:
                rows += ["0", "0", "0"]
        ang += rows
        nang.append(n)
        for key, acc in (("NUT_PREC_RA", nra), ("NUT_PREC_DEC", ndec), ("NUT_PREC_PM", npm)):
            v = kv.get(f"BODY{b}_{key}", [])
            if len(v) > n:
                raise SystemExit(f"body {b}: {key} has {len(v)} terms but only {n} angles")
            acc += (v + ["0"] * MAXANG)[:MAXANG]
    nb = len(BODIES)
    out = [
        "!> GENERATED FILE - do not edit. Source: NAIF text PCK " + SRC.name + f" (MD5 {md5}),",
        "!> IAU WGCCRE 2015 rotational elements (Archinal et al., Celest. Mech. Dyn. Astr. 130:22, 2018) as",
        "!> packaged by NAIF (N. Bachman, 2022-12-27). Generator: tools/gen_iau_rotation.py.",
        "!> Units: RA/DEC deg, deg/century^k; PM deg, deg/day^k; phase angles deg, deg/century^k.",
        "module ares_iau_rotation_data",
        "  use ares_kinds, only: dp",
        "  implicit none",
        "  private",
        f"  integer, parameter, public :: IAU_NBODY = {nb}, IAU_MAXANG = {MAXANG}",
        f"  character(len=*), parameter, public :: IAU_PCK_SOURCE = '{SRC.name} MD5 {md5}'",
        "  integer, parameter, public :: IAU_NAIF(IAU_NBODY) = [" + ", ".join(str(b) for b in BODIES) + "]",
        "  integer, parameter, public :: IAU_NANG(IAU_NBODY) = [" + ", ".join(str(n) for n in nang) + "]",
        "  ! bodies: " + ", ".join(f"{b} {NAMES[b]}" for b in BODIES),
    ]
    out += emit_array("IAU_RA", "real(dp), parameter, public", ra, "[3, IAU_NBODY]")
    out += emit_array("IAU_DEC", "real(dp), parameter, public", dec, "[3, IAU_NBODY]")
    out += emit_array("IAU_PM", "real(dp), parameter, public", pm, "[3, IAU_NBODY]")
    out += emit_array("IAU_ANG", "real(dp), parameter, public", ang, "[3, IAU_MAXANG, IAU_NBODY]")
    out += emit_array("IAU_NUT_RA", "real(dp), parameter, public", nra, "[IAU_MAXANG, IAU_NBODY]")
    out += emit_array("IAU_NUT_DEC", "real(dp), parameter, public", ndec, "[IAU_MAXANG, IAU_NBODY]")
    out += emit_array("IAU_NUT_PM", "real(dp), parameter, public", npm, "[IAU_MAXANG, IAU_NBODY]")
    out += ["end module ares_iau_rotation_data", ""]
    DST.write_text("\n".join(out), encoding="utf-8", newline="\n")
    print(f"wrote {DST.relative_to(ROOT)} ({nb} bodies; angles per body {dict(zip(BODIES, nang))})")
    for b in (499, 599):
        print(b, kv[f"BODY{b}_POLE_RA"], kv[f"BODY{b}_PM"])


if __name__ == "__main__":
    main()
