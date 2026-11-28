"""Convert JPL Horizons VECTORS (CSV_FORMAT=YES, VEC_TABLE=2) API text output into the
ARES tabulated-ephemeris CSV format.

Output format (one header block of '#' comment lines, then data rows):
    jd_tdb,x_km,y_km,z_km,vx_kms,vy_kms,vz_kms

Frame/center are copied from the Horizons header into the comment block so provenance
travels with the file. Usage:

    python -I tools/horizons_to_csv.py <input.txt> <output.csv>
"""
from __future__ import annotations

import hashlib
import sys
from pathlib import Path

KEEP_HEADER_PREFIXES = (
    "API VERSION", "API SOURCE", "Ephemeris /", "Target body name", "Center body name",
    "Center-site name", "Start time", "Stop  time", "Step-size", "Output units",
    "Output type", "Reference frame", "Calendar mode",
)


def convert(src: Path, dst: Path) -> int:
    raw = src.read_bytes()
    text = raw.decode("utf-8")
    lines = text.splitlines()
    try:
        soe = lines.index("$$SOE")
        eoe = lines.index("$$EOE")
    except ValueError as exc:
        raise SystemExit(f"{src}: no $$SOE/$$EOE markers (Horizons error?)") from exc

    header = [ln.strip() for ln in lines[:soe] if ln.strip().startswith(KEEP_HEADER_PREFIXES)]
    if not any("Ecliptic of J2000.0" in h for h in header):
        raise SystemExit(f"{src}: expected 'Ecliptic of J2000.0' reference frame")
    if not any("KM-S" in h for h in header):
        raise SystemExit(f"{src}: expected KM-S output units")

    rows = []
    for ln in lines[soe + 1:eoe]:
        parts = [p.strip() for p in ln.split(",")]
        # jd, calendar, x, y, z, vx, vy, vz, (trailing empty)
        vals = [parts[0]] + parts[2:8]
        floats = [float(v) for v in vals]  # validates every field
        rows.append(floats)

    for a, b in zip(rows, rows[1:]):
        if not b[0] > a[0]:
            raise SystemExit(f"{src}: epochs not strictly increasing at JD {b[0]}")

    sha = hashlib.sha256(raw).hexdigest()
    with dst.open("w", encoding="ascii", newline="\n") as f:
        f.write("# ARES tabulated ephemeris (heliocentric, Sun body center)\n")
        f.write(f"# converted-from: {src.name} sha256={sha}\n")
        for h in header:
            f.write(f"# {h}\n")
        f.write(f"# rows: {len(rows)}\n")
        f.write("jd_tdb,x_km,y_km,z_km,vx_kms,vy_kms,vz_kms\n")
        for r in rows:
            f.write(f"{r[0]:.9f},{r[1]:.15e},{r[2]:.15e},{r[3]:.15e},"
                    f"{r[4]:.15e},{r[5]:.15e},{r[6]:.15e}\n")
    return len(rows)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__)
        return 2
    n = convert(Path(argv[1]), Path(argv[2]))
    print(f"{argv[2]}: {n} rows")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
