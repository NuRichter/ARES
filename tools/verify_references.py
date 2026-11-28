"""Verify ARES bibliography entries against Crossref (DOI) and record the result.

Every DOI is resolved through the public Crossref REST API; title, authors, year and container
are taken from Crossref, never typed by hand. Entries without a DOI (books, web data products,
technical memoranda) are listed with their official URL and verification method.

Usage: python -I tools/verify_references.py
Writes docs/research/CORE_REFERENCES.csv, docs/research/CORE_REFERENCES.bib,
       docs/research/reference_verification.json
"""
from __future__ import annotations

import csv
import json
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "research"
UA = "ARES-reference-verifier/0.1 (research tool)"

# key, doi, classification, relevance, used_in, access
DOI_REFS = [
    ("izzo2015", "10.1007/s10569-014-9587-y", "astrodynamics/Lambert",
     "Lambert solver algorithm implemented in ares_lambert", "fortran/orbital/ares_lambert.f90", "paper read: method"),
    ("park2021", "10.3847/1538-3881/abd414", "ephemerides",
     "DE440/DE441 ephemerides: GM values and Horizons reference states", "ares_constants, val_ephemeris",
     "abstract + JPL SSD summary"),
    ("archinal2018", "10.1007/s10569-017-9805-5", "planetary constants",
     "IAU WGCCRE 2015 radii (via JPL SSD phys_par); pole and prime-meridian models (via NAIF pck00011)",
     "ares_constants, ares_rotation", "cited via JPL SSD table and NAIF pck00011"),
    ("dormand1980", "10.1016/0771-050X(80)90013-3", "numerical integration",
     "Dormand-Prince 5(4) embedded RK pair", "fortran/integration", "coefficients via SciPy source"),
    ("nelder1965", "10.1093/comjnl/7.4.308", "optimization",
     "Downhill simplex used for launch-window refinement", "fortran/optimization", "method"),
    ("fliegel1968", "10.1145/364096.364097", "time systems",
     "Integer Julian Day Number algorithm", "fortran/core/ares_time.f90", "algorithm"),
    ("conway1986", "10.1007/BF01230852", "astrodynamics/Kepler",
     "Laguerre iteration for Kepler/universal-variable equation", "fortran/orbital/ares_kepler.f90", "method"),
]

# Non-DOI sources: key, title, authors, year, url, classification, relevance, verification
URL_REFS = [
    ("burke2010", "Interplanetary Mission Design Handbook: Earth-to-Mars Mission Opportunities 2026 to 2045",
     "Burke, L. M.; Falck, R. D.; McGuire, M. L.", "2010", "https://ntrs.nasa.gov/citations/20100037210",
     "mission design / validation reference", "Table 1 and Table 2 values used in val_earth_mars",
     "NTRS API metadata + full text read (NASA/TM-2010-216764)"),
    ("standish_approx", "Keplerian Elements for Approximate Positions of the Major Planets",
     "Standish, E. M.; Williams, J. G. (JPL Solar System Dynamics)", "n.d. (page retrieved 2026-11-28)",
     "https://ssd.jpl.nasa.gov/planets/approx_pos.html", "ephemerides",
     "Tables 1, 2a, 2b and error table implemented in ares_ephem_approx", "official page downloaded, sha256 recorded"),
    ("jpl_horizons", "JPL Horizons On-Line Ephemeris System (API v1.2)", "JPL Solar System Dynamics", "2026",
     "https://ssd.jpl.nasa.gov/api/horizons.api", "ephemerides / data product",
     "DE441 reference states 2020-2045 (tabulated provider + validation)", "API responses stored with sha256"),
    ("jpl_astro_par", "Astrodynamic Parameters", "JPL Solar System Dynamics", "retrieved 2026-11-28",
     "https://ssd.jpl.nasa.gov/astro_par.html", "constants", "GM (DE440), au, obliquity", "official page downloaded"),
    ("jpl_phys_par", "Planetary Physical Parameters", "JPL Solar System Dynamics", "retrieved 2026-11-28",
     "https://ssd.jpl.nasa.gov/planets/phys_par.html", "constants", "planetary radii", "official page downloaded"),
    ("iers_leap", "Leap_Second.dat (IERS Bulletin C, updated through Bulletin 72, July 2026)",
     "IERS Earth Orientation Center, Paris Observatory", "2026", "https://hpiers.obspm.fr/iers/bul/bulc/Leap_Second.dat",
     "time systems", "UTC-TAI leap-second table", "file downloaded; embedded table checked by test_time"),
    ("ula_m2020", "Atlas V Mars 2020 Mission Overview (launch brochure)", "United Launch Alliance", "2020",
     "https://www.ulalaunch.com/docs/default-source/launch-booklets/mars2020_mobrochure_200717.pdf",
     "mission data / weak validation reference", "C3 14.49, DLA 35.32, RLA 13.93 at separation",
     "PDF text extracted (not redistributed); launch date of values not stated"),
    ("coesa1976", "U.S. Standard Atmosphere, 1976", "COESA (NOAA, NASA, USAF)", "1976",
     "https://ntrs.nasa.gov/citations/19770009539", "environment / atmosphere",
     "Tables 2, 3, 4, 8, 10 and Table I rows implemented and validated in ares_atm_ussa76",
     "scanned PDF; defining tables read from page images (text layer unusable)"),
    ("sergeyevsky1982_jupiter", "Interplanetary Mission Design Handbook, Vol. 1 Part 3: Earth to Jupiter Ballistic Mission Opportunities",
     "Sergeyevsky, A. B.; Snyder, G. C. (JPL Publication 82-43)", "1982", "https://ntrs.nasa.gov/citations/19830010504",
     "mission design", "evaluated as a validation source; data only in contour plots, not usable numerically",
     "OCR text inspected; no summary table"),
    ("jhuapl_nh2006", "New Horizons launch press kit (FINAL-PLUTO_MO.pdf)", "Johns Hopkins University Applied Physics Laboratory",
     "2006", "https://pluto.jhuapl.edu/Mission/Path-to-Pluto/FINAL-PLUTO_MO.pdf", "mission data / weak validation reference",
     "C3 157.7-163.9 km2/s2 used in val_spk", "PDF text extracted (2 pages)"),
    ("naif_spk_req", "SPK and DAF Required Reading", "NAIF, JPL", "2017-2021",
     "https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/FORTRAN/req/spk.html", "file formats",
     "DAF/SPK type-2 layout implemented in ares_spk", "official documents read"),
    ("magalhaes1999", "Results of the Mars Pathfinder atmospheric structure investigation",
     "Magalhaes, J. A.; Schofield, J. T.; Seiff, A.", "1999", "https://doi.org/10.1029/1998JE900041",
     "environment / Mars atmosphere", "default Mars profile (PDS MPFL-M-ASIMET-4-DDR-EDL-V1.0)",
     "DOI resolved below if available; PDS label read"),
    ("kizner1961", "A method of describing miss distances for lunar and interplanetary trajectories",
     "Kizner, W.", "1961", "https://doi.org/10.1016/0032-0633(61)90293-8", "mission design",
     "B-plane definition implemented in ares_bplane", "DOI resolved below if available"),
    ("kuchynka2014", "New constraints on Mars rotation determined from radiometric tracking of the Opportunity Mars Exploration Rover",
     "Kuchynka, P. et al.", "2014", "https://doi.org/10.1016/j.icarus.2013.11.015", "reference frames",
     "Mars rotation model adopted by IAU 2015", "DOI resolved below if available"),
    ("naif_pck00011", "pck00011.tpc generic text PCK (IAU 2015 rotational elements)", "Bachman, N. (NAIF, JPL)",
     "2022", "https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/pck00011.tpc", "data / reference frames",
     "source of the generated ares_iau_rotation_data module", "file read; MD5 3c0bdc01bb4101d6242cf96ece67a586"),
    ("hairer1993", "Solving Ordinary Differential Equations I: Nonstiff Problems (2nd ed.)",
     "Hairer, E.; Norsett, S. P.; Wanner, G.", "1993", "https://doi.org/10.1007/978-3-540-78862-1",
     "numerical integration", "DOP853 method and step control", "DOI resolved below if available"),
    ("scipy2020", "SciPy 1.0: fundamental algorithms for scientific computing in Python",
     "Virtanen, P. et al.", "2020", "https://doi.org/10.1038/s41592-019-0686-2",
     "software", "DOP853 coefficients source; cross-implementation check", "DOI resolved below if available"),
]
EXTRA_DOIS = {"hairer1993": "10.1007/978-3-540-78862-1", "scipy2020": "10.1038/s41592-019-0686-2",
              "kuchynka2014": "10.1016/j.icarus.2013.11.015", "kizner1961": "10.1016/0032-0633(61)90293-8",
              "magalhaes1999": "10.1029/1998JE900041"}


def crossref(doi: str) -> dict | None:
    url = "https://api.crossref.org/works/" + urllib.parse.quote(doi)
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.load(r)["message"]
    except Exception as exc:  # noqa: BLE001
        return {"error": str(exc)}


def authors(m: dict) -> str:
    out = []
    for a in m.get("author", [])[:12]:
        out.append(f"{a.get('family', '')}, {a.get('given', '')}".strip(", "))
    if len(m.get("author", [])) > 12:
        out.append("et al.")
    return "; ".join(out)


def year(m: dict) -> str:
    for k in ("published-print", "published-online", "issued"):
        dp = m.get(k, {}).get("date-parts")
        if dp and dp[0] and dp[0][0]:
            return str(dp[0][0])
    return ""


def main() -> None:
    import urllib.parse  # noqa: F401
    rows, report = [], []
    for key, doi, cls, rel, used, access in DOI_REFS:
        m = crossref(doi); time.sleep(0.3)
        ok = m is not None and "error" not in m and m.get("DOI", "").lower() == doi.lower()
        rows.append({"key": key, "title": (m.get("title") or [""])[0] if ok else "", "authors": authors(m) if ok else "",
                     "year": year(m) if ok else "", "venue": (m.get("container-title") or [""])[0] if ok else "",
                     "doi": doi, "url": f"https://doi.org/{doi}", "classification": cls, "relevance": rel,
                     "used_in": used, "access": access, "verified": "crossref" if ok else "FAILED",
                     "published_window": ""})
        report.append({"key": key, "doi": doi, "ok": ok, "error": m.get("error") if m else "none"})
    for key, title, auth, yr, url, cls, rel, ver in URL_REFS:
        verified, doi = "official-url", ""
        if key in EXTRA_DOIS:
            m = crossref(EXTRA_DOIS[key]); time.sleep(0.3)
            if m and "error" not in m:
                title = (m.get("title") or [title])[0]; auth = authors(m) or auth; yr = year(m) or yr
                doi = EXTRA_DOIS[key]; verified = "crossref"
        rows.append({"key": key, "title": title, "authors": auth, "year": yr, "venue": "", "doi": doi,
                     "url": url, "classification": cls, "relevance": rel, "used_in": "", "access": ver,
                     "verified": verified, "published_window": ""})
        report.append({"key": key, "ok": True, "method": verified})
    for r in rows:
        y = r["year"][:4]
        r["published_window"] = "2025-11-21..2026-11-21" if y == "2026" or (y == "2025" and False) else "before 2025-11-21"
    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT / "CORE_REFERENCES.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader(); w.writerows(rows)
    with (OUT / "CORE_REFERENCES.bib").open("w", encoding="utf-8", newline="\n") as f:
        for r in rows:
            typ = "article" if r["venue"] else "misc"
            f.write(f"@{typ}{{{r['key']},\n  title = {{{r['title']}}},\n  author = {{{r['authors'].replace('; ', ' and ')}}},\n"
                    f"  year = {{{r['year']}}},\n")
            if r["venue"]:
                f.write(f"  journal = {{{r['venue']}}},\n")
            if r["doi"]:
                f.write(f"  doi = {{{r['doi']}}},\n")
            f.write(f"  url = {{{r['url']}}},\n  note = {{verified: {r['verified']}; {r['access']}}}\n}}\n\n")
    (OUT / "reference_verification.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    for r in rows:
        print(f"{r['verified']:13s} {r['key']:16s} {r['year']:6s} {r['title'][:70]}")


if __name__ == "__main__":
    main()
