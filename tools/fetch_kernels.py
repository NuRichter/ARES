"""Download JPL planetary SPK kernels from NAIF and verify them.

Kernels are large binary data products and are NOT committed to git (see .gitignore). Each file is
checked against the MD5 published by NAIF in
https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/planets/aa_checksums.txt (retrieved 2026-11-29).

pck00011.tpc (IAU WGCCRE 2015 rotation constants, text) is also fetched; NAIF publishes no checksum file
for generic_kernels/pck/, so its MD5 is the one computed at first retrieval (2026-11-29).

Usage: python -I tools/fetch_kernels.py [de440s] [de442s] [pck00011]
"""
from __future__ import annotations

import hashlib
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "data" / "ephemeris" / "kernels"
BASE = "https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/planets/"
KERNELS = {
    # name: (file, md5 from NAIF aa_checksums.txt)
    "de440s": ("de440s.bsp", "3917ee56769db332790c751e2168843d"),
    "de442s": ("de442s.bsp", "cc49327e06088124c0e39d8dde9f0b58"),
    "pck00011": ("pck00011.tpc", "3c0bdc01bb4101d6242cf96ece67a586"),
}
BASES = {"pck00011": "https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/"}


def md5(path: Path) -> str:
    h = hashlib.md5()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def fetch(name: str) -> None:
    fname, expect = KERNELS[name]
    DEST.mkdir(parents=True, exist_ok=True)
    out = DEST / fname
    if out.exists() and md5(out) == expect:
        print(f"{fname}: present, MD5 OK")
        return
    tmp = out.with_suffix(".part")
    req = urllib.request.Request(BASES.get(name, BASE) + fname, headers={"User-Agent": "ARES-kernel-fetch/0.1"})
    with urllib.request.urlopen(req, timeout=120) as r, tmp.open("wb") as f:
        while True:
            b = r.read(1 << 20)
            if not b:
                break
            f.write(b)
    got = md5(tmp)
    if got != expect:
        tmp.unlink()
        raise SystemExit(f"{fname}: MD5 mismatch (got {got}, expected {expect}); file discarded")
    tmp.replace(out)
    print(f"{fname}: downloaded, {out.stat().st_size} bytes, MD5 OK")


if __name__ == "__main__":
    for n in (sys.argv[1:] or ["de440s"]):
        fetch(n)
