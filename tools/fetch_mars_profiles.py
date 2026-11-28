"""Fetch measured Mars atmospheric profiles from the NASA Planetary Data System and convert them to the ARES
vertical-profile CSV format (fortran/atmosphere/ares_atm_profile.f90).

Mars Pathfinder ASI/MET derived EDL profiles, data set MPFL-M-ASIMET-4-DDR-EDL-V1.0 (PDS3, public):
density from accelerometers during entry, pressure by hydrostatic integration, temperature from the
ideal-gas law with the mean molecular weight of the Viking 1 UAMS (Magalhaes, Schofield & Seiff 1999,
J. Geophys. Res. 104(E4):8943). Altitude is above the landing site (Mars radius there 3389.72 km).

Raw label/table go to data/atmosphere/mars/raw/ (provenance, MD5 recorded); the CSV to data/atmosphere/mars/.
No API key or personal data is sent. Usage: python -I tools/fetch_mars_profiles.py
"""
from __future__ import annotations

import hashlib
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "atmosphere" / "mars" / "raw"
OUT = ROOT / "data" / "atmosphere" / "mars"
BASE = "https://pds.nasa.gov/data/mpfl-m-asimet-2-edr-surf-v1.0/mpam_0001/edl_ddr/"
FILES = {"edl_ddr.lbl": "0306c8f8cb50dd1e0026642c3fc2bb1e", "edl_ddr.tab": "e994b24cf0dbff00550b646c272b3f4d"}


def fetch(name: str, md5: str) -> bytes:
    dst = RAW / name
    if dst.exists() and hashlib.md5(dst.read_bytes()).hexdigest() == md5:
        return dst.read_bytes()
    req = urllib.request.Request(BASE + name, headers={"User-Agent": "ARES-profile-fetch/0.1"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    got = hashlib.md5(data).hexdigest()
    if got != md5:
        raise SystemExit(f"{name}: MD5 {got} differs from the value recorded at first retrieval ({md5})")
    RAW.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(data)
    return data


def main() -> None:
    for n, m in FILES.items():
        fetch(n, m)
    rows = []
    for line in (RAW / "edl_ddr.tab").read_text(encoding="ascii").splitlines():
        c = [x.strip() for x in line.split(",")]
        if len(c) != 15:
            raise SystemExit(f"unexpected row: {line[:60]}")
        alt, rho, p_mbar, t, m = float(c[2]), float(c[5]), float(c[6]), float(c[7]), float(c[8])
        rho_hi, rho_lo, t_hi, t_lo = float(c[9]), float(c[10]), float(c[13]), float(c[14])
        rows.append((alt, rho, p_mbar * 100.0, t, m, rho_hi, -rho_lo, t_hi, -t_lo, float(c[3]), float(c[4])))
    rows.sort(key=lambda r: r[0])
    lat = sum(r[9] for r in rows) / len(rows)
    out = OUT / "mpf_edl_profile.csv"
    with out.open("w", encoding="utf-8", newline="\n") as f:
        f.write("# Mars Pathfinder ASI/MET derived EDL profile, PDS MPFL-M-ASIMET-4-DDR-EDL-V1.0, 1997-07-04\n")
        f.write("# altitude above landing site (radius 3389.72 km); 3-sigma uncertainties; pressure converted mbar->Pa\n")
        f.write(f"# reference_radius_km=3389.72 mean_lat_deg={lat:.3f} rows={len(rows)}\n")
        f.write("alt_km,rho_kgm3,p_pa,t_k,m_amu,rho_3s_plus,rho_3s_minus,t_3s_plus,t_3s_minus\n")
        for r in rows:
            f.write(f"{r[0]:.3f},{r[1]:.4e},{r[2]:.4e},{r[3]:.3f},{r[4]:.3f},{r[5]:.4e},{r[6]:.4e},{r[7]:.4f},{r[8]:.4f}\n")
    print(f"{out.relative_to(ROOT)}: {len(rows)} rows, {rows[0][0]:.3f}..{rows[-1][0]:.3f} km")


if __name__ == "__main__":
    main()
