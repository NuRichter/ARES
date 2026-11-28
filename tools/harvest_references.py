"""Harvest and verify the ARES literature collections (general 300 + environmental 200).

Pipeline per topic
  1. OpenAlex search (type=article, has DOI, not retracted), relevance-sorted; optional publication
     window for the "recent" quota (2025-11-21 .. 2026-11-21).
  2. Relevance gate on the TITLE: every keyword group must match at least one term.
  3. Older papers need >= MIN_CITES citations (favours established work); recent papers do not.
  4. Global de-duplication by DOI and by normalised title (across both collections and the core set).
  5. Independent verification: each DOI is resolved through Crossref; the Crossref title must match the
     OpenAlex title (similarity >= 0.85) and the year must agree within 1. Failures are excluded and logged.

Honesty rules: entries are "metadata-verified, title-screened"; none is marked as fully reviewed.
Abstracts are not stored (copyright). No personal contact data is sent to the APIs.

Usage: python -I tools/harvest_references.py
"""
from __future__ import annotations

import csv
import difflib
import json
import re
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "research"
UA = "ARES-reference-harvester/0.1 (research tool)"
RECENT = ("2025-11-21", "2026-11-21")
CUTOFF = "2026-11-21"
MIN_CITES = 5

# (key, collection, category, query, [[any-of], [any-of], ...], n_total, n_recent)
TOPICS = [
    # ---------------- general collection (300) ----------------
    ("lambert", "general", "Lambert / boundary-value problem", "Lambert problem orbital transfer solver",
     [["lambert"]], 15, 5),
    ("trajopt", "general", "Trajectory optimization", "low-thrust trajectory optimization interplanetary",
     [["trajector", "transfer"], ["optimi", "optimal"]], 30, 10),
    ("mars_design", "general", "Interplanetary mission design (Earth-Mars)", "Earth Mars transfer mission design trajectory",
     [["mars", "martian", "interplanetary"], ["transfer", "trajector", "mission", "launch"]], 25, 10),
    ("gravity_assist", "general", "Gravity assist / flyby", "gravity assist flyby trajectory design",
     [["gravity assist", "gravity-assist", "flyby", "fly-by", "swing-by"]], 15, 5),
    ("integrators", "general", "Numerical integration for orbit propagation",
     "numerical integration orbit propagation Runge-Kutta symplectic",
     [["orbit", "orbital", "propagat", "n-body", "celestial"], ["integrat", "runge", "symplectic", "propagat"]], 25, 8),
    ("ephemerides", "general", "Ephemerides, reference frames, time scales", "planetary ephemeris reference frame time scale",
     [["ephemer", "reference frame", "time scale", "barycentric", "celestial reference"]], 15, 4),
    ("navigation", "general", "Orbit determination, navigation, trajectory correction",
     "spacecraft orbit determination navigation deep space trajectory correction maneuver",
     [["orbit determination", "navigation", "correction maneuver", "trajectory correction", "tracking"],
      ["spacecraft", "deep space", "orbit", "interplanetary", "satellite"]], 25, 10),
    ("propulsion", "general", "Spacecraft propulsion", "spacecraft propulsion electric chemical thruster performance",
     [["propulsion", "thruster", "rocket engine"]], 25, 10),
    ("montecarlo", "general", "Uncertainty propagation / Monte Carlo",
     "uncertainty propagation orbital dynamics Monte Carlo",
     [["uncertaint", "monte carlo", "dispersion", "covariance"], ["orbit", "orbital", "trajector", "spacecraft", "astrodynamic"]], 20, 8),
    ("ml_traj", "general", "Machine learning for trajectory design",
     "machine learning neural network spacecraft trajectory design",
     [["learning", "neural", "deep"], ["trajector", "orbit", "spacecraft", "astrodynamic", "guidance"]], 30, 15),
    ("sciml", "general", "Scientific ML / physics-informed networks for dynamics",
     "physics-informed neural network dynamical systems",
     [["physics-informed", "physics informed", "surrogate", "operator learning", "neural ode"]], 15, 6),
    ("hpc", "general", "GPU / HPC scientific computing", "GPU acceleration orbit propagation parallel computing",
     [["gpu", "parallel", "high-performance", "high performance", "openmp", "cuda", "fortran"]], 20, 6),
    ("ascent", "general", "Launch vehicles, staging, finite burns", "launch vehicle ascent trajectory multistage rocket",
     [["launch vehicle", "rocket", "ascent", "multistage", "multi-stage", "finite burn"]], 15, 5),
    ("software", "general", "Mission-analysis and visualization software",
     "open source astrodynamics software mission analysis tool",
     [["software", "toolkit", "tool", "framework", "library"], ["astrodynamic", "mission", "spacecraft", "orbit", "space"]], 15, 3),
    ("capture", "general", "Orbit insertion, aerocapture, capture", "Mars orbit insertion aerocapture capture",
     [["insertion", "aerocapture", "capture", "aerobrak"]], 10, 4),
    # ---------------- environmental collection (200, spec section 3.2) ----------------
    ("env_mars_atm", "environmental", "Mars atmospheric modeling", "Mars atmosphere general circulation model density",
     [["mars", "martian"], ["atmospher", "density", "circulation", "climate database", "gram"]], 30, 8),
    ("env_earth_atm", "environmental", "Earth atmosphere and launch weather", "standard atmosphere model thermosphere density launch weather",
     [["atmospher", "thermospher", "weather", "wind", "density"], ["model", "launch", "standard", "empirical", "drag"]], 20, 5),
    ("env_terrain", "environmental", "Planetary surface and terrain modeling", "Mars digital elevation model topography HiRISE MOLA",
     [["topograph", "elevation", "terrain", "dtm", "dem", "mola", "hirise"]], 25, 6),
    ("env_mars_climate", "environmental", "Mars climate and meteorology", "Mars climate meteorology seasonal",
     [["mars", "martian"], ["climate", "meteorolog", "season", "weather", "boundary layer"]], 20, 5),
    ("env_edl", "environmental", "Atmospheric entry and aerodynamics", "atmospheric entry aerothermodynamics hypersonic heating capsule",
     [["entry", "hypersonic", "aerothermo", "heat shield", "descent", "landing"]], 25, 7),
    ("env_dust", "environmental", "Dust storms and suspended particles", "Mars dust storm dust devil aerosol",
     [["dust", "aerosol"], ["mars", "martian", "storm", "devil"]], 15, 4),
    ("env_radiation", "environmental", "Radiation and space weather", "space radiation galactic cosmic rays solar particle events spacecraft",
     [["radiation", "cosmic ray", "solar particle", "space weather", "solar energetic"]], 15, 4),
    ("env_thermal", "environmental", "Solar radiation and thermal environments", "spacecraft thermal environment solar irradiance",
     [["thermal", "irradiance", "insolation", "solar radiation"], ["spacecraft", "surface", "mars", "planet", "environment"]], 15, 4),
    ("env_geology", "environmental", "Planetary geology and surface materials", "Mars surface geology regolith mineralogy",
     [["mars", "martian", "regolith", "planetary"], ["geolog", "regolith", "mineral", "soil", "crater", "surface"]], 15, 4),
    ("env_numerics", "environmental", "Numerical environmental simulation and data assimilation",
     "data assimilation planetary atmosphere numerical simulation",
     [["data assimilation", "reanalysis", "numerical simulation", "mesoscale", "large-eddy", "large eddy"]], 20, 5),
]

SELECT = "id,doi,display_name,publication_date,cited_by_count,open_access,primary_location,authorships,type"

# Top-up queries (used with --append) for categories that fell short in the main pass. Same gates,
# same verification; the quota is the remaining shortfall computed from the existing CSVs.
TOPUP = [
    ("integrators", "general", "Numerical integration for orbit propagation", "orbit propagator numerical method accuracy",
     [["orbit", "orbital", "propagat", "n-body", "celestial", "trajector"], ["integrat", "runge", "symplectic", "propagat", "numerical"]]),
    ("integrators", "general", "Numerical integration for orbit propagation", "symplectic integrator N-body simulation",
     [["symplectic", "integrator", "runge-kutta", "runge kutta"]]),
    ("navigation", "general", "Orbit determination, navigation, trajectory correction", "autonomous navigation spacecraft deep space",
     [["navigation", "orbit determination"], ["spacecraft", "deep space", "interplanetary", "lunar", "cislunar", "orbit"]]),
    ("ml_traj", "general", "Machine learning for trajectory design", "reinforcement learning spacecraft guidance",
     [["learning", "neural"], ["spacecraft", "guidance", "trajector", "orbit", "landing", "space"]]),
    ("sciml", "general", "Scientific ML / physics-informed networks for dynamics", "physics-informed machine learning orbital dynamics",
     [["physics-informed", "physics informed", "neural", "surrogate", "machine learning"], ["dynamic", "orbit", "trajector", "gravit", "astrodynamic"]]),
    ("hpc", "general", "GPU / HPC scientific computing", "GPU accelerated astrodynamics simulation",
     [["gpu", "parallel", "high-performance", "high performance", "openmp", "cuda", "fortran", "accelerat"]]),
    ("propulsion", "general", "Spacecraft propulsion", "electric propulsion Hall thruster performance",
     [["propulsion", "thruster", "rocket"]]),
    ("ascent", "general", "Launch vehicles, staging, finite burns", "launch vehicle trajectory optimization ascent guidance",
     [["launch vehicle", "rocket", "ascent", "booster", "multistage"]]),
    ("software", "general", "Mission-analysis and visualization software", "spacecraft simulation software framework",
     [["software", "framework", "toolkit", "library", "simulator", "simulation tool"], ["space", "orbit", "spacecraft", "mission", "astrodynamic"]]),
    ("capture", "general", "Orbit insertion, aerocapture, capture", "aerocapture guidance planetary orbit insertion",
     [["insertion", "aerocapture", "capture", "aerobrak"]]),
    ("montecarlo", "general", "Uncertainty propagation / Monte Carlo", "orbit uncertainty propagation polynomial chaos Gaussian mixture",
     [["uncertaint", "polynomial chaos", "gaussian mixture", "monte carlo", "covariance"]]),
    ("env_mars_atm", "environmental", "Mars atmospheric modeling", "Martian atmosphere temperature profile observations",
     [["mars", "martian"], ["atmospher", "temperature", "thermospher", "ionospher"]]),
    ("env_earth_atm", "environmental", "Earth atmosphere and launch weather", "upper atmosphere density model satellite drag",
     [["atmospher", "thermospher", "density", "drag", "wind", "weather"]]),
    ("env_terrain", "environmental", "Planetary surface and terrain modeling", "lunar planetary terrain hazard detection landing site",
     [["terrain", "topograph", "hazard", "landing site", "elevation", "slope", "roughness"]]),
    ("env_mars_climate", "environmental", "Mars climate and meteorology", "Mars water cycle CO2 seasonal cap",
     [["mars", "martian"], ["climate", "season", "water", "co2", "polar", "frost", "ice"]]),
    ("env_edl", "environmental", "Atmospheric entry and aerodynamics", "Mars entry descent landing parachute retropropulsion",
     [["entry", "descent", "landing", "parachute", "retropropulsion", "aerodynamic", "hypersonic"]]),
    ("env_dust", "environmental", "Dust storms and suspended particles", "Martian dust lifting optical depth",
     [["dust", "aerosol", "optical depth", "opacity"]]),
    ("env_radiation", "environmental", "Radiation and space weather", "radiation environment Mars surface dose RAD",
     [["radiation", "dose", "cosmic", "solar particle", "space weather"]]),
    ("env_thermal", "environmental", "Solar radiation and thermal environments", "planetary surface temperature thermal model",
     [["thermal", "temperature", "irradiance", "insolation", "heat"], ["surface", "spacecraft", "mars", "lunar", "planet", "regolith"]]),
    ("env_geology", "environmental", "Planetary geology and surface materials", "Mars crater morphology surface units mapping",
     [["mars", "martian", "planetary", "lunar"], ["geolog", "crater", "mineral", "regolith", "surface", "sediment"]]),
    ("env_numerics", "environmental", "Numerical environmental simulation and data assimilation", "Mars general circulation model simulation",
     [["model", "simulation", "assimilation", "reanalysis"], ["mars", "martian", "atmospher", "climate"]]),
]


def get_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=40) as r:
                return json.load(r)
        except Exception:  # noqa: BLE001
            time.sleep(2 * (attempt + 1))
    return {}


def norm_title(t: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (t or "").lower()).strip()


def title_ok(title: str, groups: list[list[str]]) -> list[str] | None:
    t = (title or "").lower()
    hits = []
    for g in groups:
        m = [k for k in g if k in t]
        if not m:
            return None
        hits.append(m[0])
    return hits


def openalex(query: str, recent: bool, page: int) -> list[dict]:
    filt = "type:article,has_doi:true,is_retracted:false"
    if recent:
        filt += f",from_publication_date:{RECENT[0]},to_publication_date:{RECENT[1]}"
    else:
        filt += f",to_publication_date:{CUTOFF}"
    url = ("https://api.openalex.org/works?" + urllib.parse.urlencode(
        {"search": query, "filter": filt, "per-page": 100, "page": page, "select": SELECT}))
    return get_json(url).get("results", [])


def crossref_check(doi: str, title: str, year: int) -> tuple[bool, str, dict]:
    m = get_json("https://api.crossref.org/works/" + urllib.parse.quote(doi)).get("message")
    if not m:
        return False, "crossref: not found", {}
    ct = (m.get("title") or [""])[0]
    sim = difflib.SequenceMatcher(None, norm_title(ct), norm_title(title)).ratio()
    cy = 0
    for k in ("published-print", "published-online", "issued"):
        dp = m.get(k, {}).get("date-parts")
        if dp and dp[0] and dp[0][0]:
            cy = int(dp[0][0]); break
    if sim < 0.85:
        return False, f"title mismatch ({sim:.2f})", m
    if year and cy and abs(cy - year) > 1:
        return False, f"year mismatch ({cy} vs {year})", m
    return True, f"title sim {sim:.2f}", m


def main() -> None:
    import sys as _sys
    append = "--append" in _sys.argv
    seen_doi: set[str] = set()
    seen_title: set[str] = set()
    core = []
    core_csv = OUT / "CORE_REFERENCES.csv"
    if core_csv.exists():
        with core_csv.open(encoding="utf-8") as f:
            for r in csv.DictReader(f):
                core.append(r)
                if r.get("doi"):
                    seen_doi.add(r["doi"].lower())
                seen_title.add(norm_title(r["title"]))
    selected: list[dict] = []
    log = {"generated": time.strftime("%Y-%m-%d"), "topics": [], "rejected_crossref": []}
    targets = {t[0]: (t[5], t[6]) for t in TOPICS}
    plan = [(t[0], t[1], t[2], t[3], t[4], t[5], t[6]) for t in TOPICS]
    if append:
        for fn in ("REFERENCES.csv", "ENVIRONMENTAL_REFERENCES.csv"):
            with (OUT / fn).open(encoding="utf-8") as f:
                for r in csv.DictReader(f):
                    selected.append(r)
                    seen_doi.add(r["doi"].lower())
                    seen_title.add(norm_title(r["title"]))
        old = json.loads((OUT / "reference_harvest_log.json").read_text(encoding="utf-8"))
        log["topics"] = old.get("topics", [])
        log["rejected_crossref"] = old.get("rejected_crossref", [])
        plan = [(k, c, cat, q, g, None, None) for k, c, cat, q, g in TOPUP]

    for key, coll, cat, query, groups, n_total, n_recent in plan:
        if append:
            have_r = sum(1 for r in selected if r["key"].rsplit("_", 1)[0] == key and r["window"].startswith("2025"))
            have_o = sum(1 for r in selected if r["key"].rsplit("_", 1)[0] == key and not r["window"].startswith("2025"))
            tot, rec = targets[key]
            n_recent = max(0, rec - have_r)
            n_total = n_recent + max(0, (tot - rec) - have_o)
            if n_total == 0:
                continue
        quotas = [(True, n_recent), (False, n_total - n_recent)]
        tlog = {"key": key, "query": query, "groups": groups, "target": n_total, "target_recent": n_recent,
                "taken_recent": 0, "taken_older": 0, "screened": 0, "rejected_title": 0}
        for recent, quota in quotas:
            taken = 0
            for page in (1, 2, 3):
                if taken >= quota:
                    break
                for w in openalex(query, recent, page):
                    if taken >= quota:
                        break
                    tlog["screened"] += 1
                    doi = (w.get("doi") or "").replace("https://doi.org/", "").lower()
                    title = w.get("display_name") or ""
                    if not doi or doi in seen_doi or norm_title(title) in seen_title:
                        continue
                    hits = title_ok(title, groups)
                    if hits is None:
                        tlog["rejected_title"] += 1
                        continue
                    if not recent and (w.get("cited_by_count") or 0) < MIN_CITES:
                        continue
                    year = int((w.get("publication_date") or "0")[:4] or 0)
                    ok, why, m = crossref_check(doi, title, year)
                    time.sleep(0.15)
                    if not ok:
                        log["rejected_crossref"].append({"doi": doi, "title": title, "reason": why})
                        continue
                    seen_doi.add(doi); seen_title.add(norm_title(title))
                    auths = [a.get("author", {}).get("display_name", "") for a in w.get("authorships", [])]
                    src = ((w.get("primary_location") or {}).get("source") or {}).get("display_name", "")
                    oa = w.get("open_access") or {}
                    selected.append({
                        "key": f"{key}_{len(selected)+1:03d}", "collection": coll, "classification": cat,
                        "title": (m.get("title") or [title])[0], "authors": "; ".join(auths[:10]) + ("; et al." if len(auths) > 10 else ""),
                        "year": str(year), "publication_date": w.get("publication_date", ""), "venue": src,
                        "doi": doi, "url": f"https://doi.org/{doi}", "openalex_id": w.get("id", ""),
                        "cited_by": str(w.get("cited_by_count", 0)),
                        "access": ("open access: " + (oa.get("oa_url") or "")) if oa.get("is_oa") else "closed / not checked",
                        "review_status": "metadata-verified (OpenAlex+Crossref), title-screened; NOT fully reviewed",
                        "relevance": f"title matched {hits} for topic '{cat}'",
                        "verified": f"crossref ({why})",
                        "window": "2025-11-21..2026-11-21" if recent else "before 2025-11-21",
                    })
                    taken += 1
                time.sleep(0.2)
            tlog["taken_recent" if recent else "taken_older"] = taken
        log["topics"].append(tlog)
        print(f"{key:18s} recent {tlog['taken_recent']:3d}/{n_recent:3d}  older {tlog['taken_older']:3d}/{n_total-n_recent:3d}")

    fields = ["key", "collection", "classification", "title", "authors", "year", "publication_date", "venue", "doi",
              "url", "openalex_id", "cited_by", "access", "review_status", "relevance", "verified", "window"]
    def write(path_csv: Path, path_bib: Path, rows: list[dict]) -> None:
        with path_csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=fields, extrasaction="ignore")
            w.writeheader(); w.writerows(rows)
        with path_bib.open("w", encoding="utf-8", newline="\n") as f:
            for r in rows:
                tt = r["title"].replace("{", "").replace("}", "")
                f.write(f"@article{{{r['key']},\n  title = {{{tt}}},\n  author = {{{r['authors'].replace('; ', ' and ')}}},\n"
                        f"  year = {{{r['year']}}},\n  journal = {{{r['venue']}}},\n  doi = {{{r['doi']}}},\n"
                        f"  note = {{{r['review_status']}; {r['classification']}}}\n}}\n\n")
    general = [r for r in selected if r["collection"] == "general"]
    env = [r for r in selected if r["collection"] == "environmental"]
    write(OUT / "REFERENCES.csv", OUT / "REFERENCES.bib", general)
    write(OUT / "ENVIRONMENTAL_REFERENCES.csv", OUT / "ENVIRONMENTAL_REFERENCES.bib", env)
    log["counts"] = {"core": len(core), "general_harvested": len(general), "environmental": len(env),
                     "recent_general": sum(r["window"].startswith("2025") for r in general),
                     "recent_environmental": sum(r["window"].startswith("2025") for r in env),
                     "crossref_rejections": len(log["rejected_crossref"])}
    (OUT / "reference_harvest_log.json").write_text(json.dumps(log, indent=2), encoding="utf-8")
    print(json.dumps(log["counts"]))


if __name__ == "__main__":
    main()
