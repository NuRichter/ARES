"""Large-scale literature corpus for ARES (tens of thousands of papers), published up to 2026-11-29.

Pipeline (resumable; checkpoints in workspace/CHECKPOINTS/literature/):
  1. OpenAlex works search per topic query, relevance-sorted, cursor paging (200/page), filters:
     has DOI, not retracted, types article/review/book-chapter/report,
     publication date <= 2026-11-29.
  2. Title relevance gate: the title must contain at least one term of every keyword group of the topic.
  3. Global de-duplication by DOI and by normalised title; a paper matching several topics keeps all tags.
  4. Independent verification: DOIs are resolved in batches through the Crossref REST API
     (filter=doi:...,doi:...); a record is VERIFIED only if Crossref returns the DOI, the title similarity is
     >= 0.85 and the year agrees within 1. Others are kept in the corpus file with their status and are
     excluded from the verified count.
  5. Windows: pre-cutoff (< 2025-11-21), recent (2025-11-21..2026-11-21, the spec's research window),
     post-cutoff (2026-11-22..2026-11-29, consulted on the owner's request; reported separately per the
     Governing Addendum 6.4).
Only bibliographic metadata is stored (no abstracts). No personal contact data is sent to the APIs.

Usage:
  python -I tools/literature_corpus.py harvest [--per-query N]   (default 2000 screened per query)
  python -I tools/literature_corpus.py verify
  python -I tools/literature_corpus.py report
"""
from __future__ import annotations

import csv
import functools
import difflib
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CK = ROOT / "workspace" / "CHECKPOINTS" / "literature"
OUT = ROOT / "docs" / "research" / "corpus"
UA = "ARES-literature-corpus/0.1 (research tool)"
DATE_MAX = "2026-11-29"
RECENT = ("2025-11-21", "2026-11-21")

# (key, domain, query, [[any-of], ...])
TOPICS = [
    # ---------------- astrodynamics & mission design
    ("lambert", "astrodynamics", "Lambert problem orbit boundary value", [["lambert"]]),
    ("kepler_eq", "astrodynamics", "Kepler equation solution orbit", [["kepler"]]),
    ("orbit_prop", "astrodynamics", "orbit propagation method accuracy", [["orbit", "orbital", "propagat"], ["propagat", "integrat", "prediction", "method"]]),
    ("perturbations", "astrodynamics", "orbital perturbations third body solar radiation pressure J2", [["perturb", "j2", "third-body", "third body", "radiation pressure", "zonal"]]),
    ("nbody", "astrodynamics", "N-body problem gravitational simulation", [["n-body", "many-body", "three-body", "3-body", "few-body"]]),
    ("cr3bp", "astrodynamics", "circular restricted three-body problem periodic orbits", [["three-body", "3-body", "cr3bp", "halo", "lyapunov orbit", "libration"]]),
    ("trajopt", "astrodynamics", "spacecraft trajectory optimization", [["trajector", "transfer"], ["optimi", "optimal"]]),
    ("lowthrust", "astrodynamics", "low-thrust trajectory optimization electric propulsion", [["low-thrust", "low thrust", "continuous thrust", "solar electric", "solar sail"]]),
    ("direct_coll", "astrodynamics", "direct collocation pseudospectral trajectory optimization", [["collocation", "pseudospectral", "direct transcription", "direct method", "shooting"]]),
    ("gravity_assist", "astrodynamics", "gravity assist flyby trajectory", [["gravity assist", "gravity-assist", "flyby", "fly-by", "swing-by", "swingby"]]),
    ("interplanetary", "astrodynamics", "interplanetary trajectory design mission", [["interplanetary", "heliocentric", "deep space", "deep-space"], ["trajector", "transfer", "mission", "design"]]),
    ("mars_missions", "astrodynamics", "Mars mission trajectory design launch window", [["mars", "martian"], ["trajector", "transfer", "mission", "launch", "arrival", "orbit insertion"]]),
    ("porkchop", "astrodynamics", "launch window porkchop plot C3 departure energy", [["launch window", "launch opportunit", "porkchop", "departure energy", "c3"]]),
    ("crewed_mars", "astrodynamics", "human Mars mission architecture", [["human", "crewed", "manned", "crew"], ["mars", "martian"]]),
    ("cislunar", "astrodynamics", "cislunar trajectory lunar transfer", [["cislunar", "lunar", "moon", "earth-moon"], ["trajector", "transfer", "orbit"]]),
    ("asteroid_missions", "astrodynamics", "asteroid rendezvous mission trajectory", [["asteroid", "comet", "small bod", "near-earth object", "neo"], ["trajector", "mission", "rendezvous", "transfer"]]),
    ("outer_planets", "astrodynamics", "outer planet mission Jupiter Saturn trajectory", [["jupiter", "saturn", "uranus", "neptune", "outer planet", "jovian"], ["trajector", "mission", "tour", "orbit"]]),
    ("bplane", "astrodynamics", "B-plane targeting hyperbolic approach", [["b-plane", "b plane", "hyperbolic", "approach", "targeting"]]),
    ("orbit_det", "astrodynamics", "orbit determination spacecraft tracking filter", [["orbit determination", "state estimation", "tracking", "kalman", "batch least squares"], ["orbit", "spacecraft", "satellite", "deep space"]]),
    ("navigation", "astrodynamics", "deep space navigation autonomous optical", [["navigation"], ["deep space", "deep-space", "interplanetary", "autonomous", "optical", "spacecraft", "x-ray pulsar"]]),
    ("tcm", "astrodynamics", "trajectory correction maneuver statistical", [["correction maneuver", "trajectory correction", "midcourse", "mid-course", "station keeping", "station-keeping"]]),
    ("guidance", "astrodynamics", "spacecraft guidance and control algorithm", [["guidance"], ["spacecraft", "space", "orbit", "entry", "landing", "ascent", "rendezvous"]]),
    ("aerocapture", "astrodynamics", "aerocapture aerobraking orbit insertion", [["aerocapture", "aerobrak", "aeroassist", "orbit insertion"]]),
    ("uncertainty", "astrodynamics", "orbit uncertainty propagation", [["uncertaint", "monte carlo", "polynomial chaos", "covariance", "dispersion"], ["orbit", "trajector", "spacecraft", "astrodynamic", "conjunction"]]),
    ("ephemerides", "astrodynamics", "planetary ephemeris development", [["ephemer"]]),
    ("ref_frames", "astrodynamics", "celestial reference frame time scale astrometry", [["reference frame", "reference system", "time scale", "barycentric", "icrf", "earth rotation"]]),
    ("gravity_field", "astrodynamics", "planetary gravity field model spherical harmonics", [["gravity field", "gravitational field", "geopotential", "spherical harmonic", "geoid"]]),
    # ---------------- numerical methods & computing
    ("rk_methods", "numerics", "Runge-Kutta method error estimation step size", [["runge-kutta", "runge kutta", "dormand", "embedded"]]),
    ("symplectic", "numerics", "symplectic integrator Hamiltonian", [["symplectic", "geometric integrat", "variational integrat"]]),
    ("collocation_int", "numerics", "implicit Runge-Kutta Gauss-Legendre collocation integrator", [["gauss-legendre", "gauss legendre", "implicit runge", "picard", "chebyshev"]]),
    ("ode_solvers", "numerics", "ordinary differential equation solver numerical accuracy", [["ordinary differential", "ode solver", "initial value problem", "stiff"]]),
    ("optimization_nlp", "numerics", "nonlinear programming optimization algorithm sparse", [["nonlinear programming", "sequential quadratic", "interior point", "nelder-mead", "simplex method", "evolutionary", "genetic algorithm", "particle swarm"]]),
    ("gpu_hpc", "computing", "GPU accelerated scientific computing simulation", [["gpu", "cuda", "graphics processing"], ["simulat", "comput", "numerical", "solver"]]),
    ("fortran", "computing", "Fortran scientific software parallel", [["fortran"]]),
    ("openmp_mpi", "computing", "OpenMP MPI parallel performance scientific", [["openmp", "mpi", "parallel computing", "high-performance computing", "high performance computing"]]),
    ("space_software", "computing", "spacecraft trajectory design software tool mission analysis",
     [["software", "toolkit", "library", "tool", "code", "framework", "package"],
      ["trajector", "orbit", "mission", "spacecraft", "astrodynam", "ephemer", "spice", "gmat"]]),
    ("sci_software", "computing", "astrodynamics software open source library", [["software", "toolkit", "library", "framework", "tool"], ["astrodynamic", "orbit", "mission analysis", "spacecraft", "space mission", "trajectory"]]),
    ("sci_vis", "computing", "scientific visualization 3D rendering", [["visualization", "visualisation", "rendering", "virtual reality"], ["scientific", "space", "planet", "orbit", "terrain", "astronom"]]),
    # ---------------- propulsion & vehicles
    ("chem_prop", "propulsion", "liquid rocket engine performance combustion", [["rocket", "propellant", "combustion", "thruster", "engine"], ["liquid", "solid", "hybrid", "chemical", "bipropellant", "monopropellant", "performance"]]),
    ("elec_prop", "propulsion", "electric propulsion Hall thruster ion engine", [["electric propulsion", "hall thruster", "hall-effect", "ion thruster", "ion engine", "plasma thruster"]]),
    ("nuclear_prop", "propulsion", "nuclear thermal propulsion nuclear electric", [["nuclear thermal", "nuclear electric", "nuclear propulsion", "fission propulsion"]]),
    ("launch_vehicles", "propulsion", "launch vehicle ascent trajectory staging", [["launch vehicle", "ascent", "multistage", "multi-stage", "booster", "reusable rocket"]]),
    ("finite_burn", "propulsion", "finite burn maneuver modeling", [["finite burn", "finite-burn", "impulsive", "maneuver"], ["model", "planning", "optim", "spacecraft"]]),
    # ---------------- EDL
    ("entry", "edl", "atmospheric entry trajectory hypersonic vehicle", [["entry", "re-entry", "reentry"], ["atmospher", "hypersonic", "trajector", "vehicle", "capsule", "mars", "planet"]]),
    ("aerothermo", "edl", "aerothermodynamics heat flux thermal protection", [["aerothermo", "heat flux", "heating", "thermal protection", "ablat", "heat shield"]]),
    ("hypersonic", "edl", "hypersonic flow shock CFD", [["hypersonic"]]),
    ("parachute", "edl", "supersonic parachute decelerator Mars", [["parachute", "decelerator", "inflatable"]]),
    ("retroprop", "edl", "supersonic retropropulsion powered descent", [["retropropulsion", "powered descent", "propulsive landing"]]),
    ("landing", "edl", "planetary landing precision terrain relative navigation", [["landing", "lander", "touchdown"], ["planet", "mars", "lunar", "moon", "precision", "terrain", "hazard"]]),
    # ---------------- Mars environment
    ("mars_atm", "environment", "Mars atmosphere density temperature structure", [["mars", "martian"], ["atmospher", "density", "temperature", "thermospher", "ionospher", "upper atmosphere"]]),
    ("mars_gcm", "environment", "Mars general circulation model climate simulation", [["mars", "martian"], ["general circulation", "gcm", "climate model", "mesoscale", "large-eddy", "large eddy", "simulation"]]),
    ("mars_climate", "environment", "Mars climate seasonal cycle", [["mars", "martian"], ["climate", "season", "polar", "ice", "frost", "water cycle", "co2"]]),
    ("mars_dust", "environment", "Mars dust storm dust devil aerosol", [["dust", "aerosol", "dust devil", "opacity", "optical depth"], ["mars", "martian"]]),
    ("mars_wind", "environment", "Mars winds boundary layer meteorology", [["wind", "meteorolog", "boundary layer", "pressure", "weather"], ["mars", "martian"]]),
    ("mars_meteo_obs", "environment", "Mars surface meteorology lander rover measurements pressure temperature wind",
     [["mars", "martian"], ["meteorolog", "wind", "pressure", "temperature", "weather", "boundary layer"]]),
    ("mars_mcd_gram", "environment", "Mars Climate Database Mars-GRAM engineering model", [["climate database", "mars-gram", "marsgram", "mars gram", "mcd"]]),
    # ---------------- Earth environment
    ("earth_atm_models", "environment", "atmospheric density model thermosphere satellite drag", [["thermospher", "atmospheric density", "density model", "upper atmosphere", "satellite drag", "nrlmsis", "msis", "jacchia", "dtm"]]),
    ("standard_atm", "environment", "standard atmosphere reference model", [["standard atmosphere", "reference atmosphere", "international standard atmosphere", "us standard"]]),
    ("launch_weather", "environment", "launch weather constraints lightning winds aloft", [["launch"], ["weather", "lightning", "wind", "atmospher", "upper-level", "climatolog"]]),
    ("turbulence", "environment", "atmospheric turbulence wind shear flight", [["turbulence", "wind shear", "gust"], ["atmospher", "flight", "vehicle", "aircraft", "launch"]]),
    ("ionosphere", "environment", "ionosphere effects radio propagation space weather", [["ionospher"]]),
    # ---------------- terrain & surface
    ("dem", "terrain", "digital elevation model planetary topography", [["elevation model", "dem", "dtm", "topograph", "altimetry", "laser altimeter"]]),
    ("mola_hirise", "terrain", "MOLA HiRISE CTX Mars topography stereo", [["mola", "hirise", "ctx", "hrsc", "stereo", "photoclinometry"], ["mars", "martian", "topograph", "dem", "dtm"]]),
    ("craters", "terrain", "crater detection morphology automatic", [["crater"]]),
    ("hazard", "terrain", "landing site hazard detection slope roughness", [["hazard", "landing site", "roughness", "slope", "rock abundance", "boulder"]]),
    ("surface_geology", "terrain", "Mars surface geology mineralogy regolith", [["mars", "martian", "planetary", "lunar"], ["geolog", "mineral", "regolith", "soil", "sediment", "stratigraph"]]),
    ("terrain_mesh", "terrain", "terrain mesh level of detail rendering", [["terrain", "mesh", "level of detail", "lod", "heightmap"], ["render", "mesh", "level of detail", "real-time", "planet"]]),
    # ---------------- space environment
    ("gcr_spe", "space_env", "galactic cosmic rays solar particle events radiation dose", [["cosmic ray", "solar particle", "solar energetic", "radiation dose", "dosimetry", "radiation environment"]]),
    ("shielding", "space_env", "space radiation shielding spacecraft", [["shield"], ["radiation", "cosmic", "space"]]),
    ("solar_wind", "space_env", "solar wind interplanetary magnetic field", [["solar wind", "interplanetary magnetic", "coronal mass ejection", "heliospher"]]),
    ("space_weather", "space_env", "space weather forecasting", [["space weather", "geomagnetic storm", "solar flare"]]),
    ("micrometeoroid", "space_env", "micrometeoroid orbital debris environment model", [["micrometeoroid", "meteoroid", "debris", "dust impact", "hypervelocity impact"]]),
    ("sc_thermal", "space_env", "spacecraft thermal control analysis", [["thermal"], ["spacecraft", "satellite", "space", "radiator", "orbit"]]),
    ("solar_irradiance", "space_env", "solar irradiance spectral variability", [["irradiance", "insolation", "solar radiation", "solar spectrum"]]),
    # ---------------- data assimilation & environment numerics
    ("data_assim", "environment", "data assimilation atmospheric model ensemble", [["data assimilation", "reanalysis", "ensemble kalman", "4d-var", "4dvar"]]),
    ("weather_nwp", "environment", "numerical weather prediction model", [["numerical weather", "weather prediction", "forecast model", "nwp"]]),
    # ---------------- machine learning
    ("ml_traj", "ml", "machine learning trajectory spacecraft", [["learning", "neural"], ["trajector", "spacecraft", "orbit", "astrodynamic", "guidance", "mission"]]),
    ("rl_guidance", "ml", "reinforcement learning guidance control spacecraft", [["reinforcement learning", "deep rl", "policy"], ["spacecraft", "guidance", "landing", "control", "orbit"]]),
    ("pinn", "ml", "physics-informed neural networks", [["physics-informed", "physics informed", "pinn"]]),
    ("surrogate", "ml", "surrogate model neural network simulation", [["surrogate", "emulator", "reduced-order", "reduced order"]]),
    ("neural_ode", "ml", "neural operator neural ODE dynamical systems", [["neural ode", "neural operator", "fourier neural", "deeponet", "koopman"]]),
    ("terrain_ml", "ml", "deep learning planetary surface classification segmentation", [["deep learning", "convolutional", "neural network", "segmentation", "machine learning"], ["mars", "lunar", "planetary", "crater", "terrain", "rover"]]),
    ("anomaly", "ml", "anomaly detection spacecraft telemetry", [["anomaly", "fault detection", "fault diagnosis"], ["spacecraft", "satellite", "telemetry", "space"]]),
    ("llm_rag", "ml", "large language model retrieval-augmented generation scientific", [["language model", "llm", "retrieval-augmented", "retrieval augmented"]]),
]

SELECT = "id,doi,display_name,publication_date,cited_by_count,open_access,primary_location,authorships,type"

# Tier A = the title itself names a space, planetary, aerospace or orbital subject; Tier B = method or
# environment papers whose title does not (often relevant methods, sometimes off-domain applications).
TIER_A_TERMS = (
    "space", "orbit", "spacecraft", "satellite", "planet", "mars", "martian", "lunar", "moon", "venus", "jupiter",
    "saturn", "asteroid", "comet", "rocket", "launch", "trajector", "interplanetary", "heliospher",
    "solar wind", "astrodynam", "astronaut", "rover", "lander", "landing", "re-entry", "reentry",
    "hypersonic", "aerocapture", "aerobrak", "thruster", "propulsion", "ephemer", "celestial", "geodes", "cubesat",
    "smallsat", "small satellite", "hermean", "atmospheric entry", "entry vehicle", "entry, descent", "space mission",
    "mission design", "mission analysis", "attitude control", "attitude determination", "attitude estimation",
    "gravity field", "thermospher", "ionospher", "magnetospher", "cosmic ray", "solar energetic", "solar particle",
    "crater", "regolith", "mola", "hirise", "deep space", "cislunar", "three-body", "n-body", "kepler", "lambert",
    "gravity assist", "flyby", "fly-by", "aerospace", "atmospheric density", "upper atmosphere",
    "orbital debris", "space debris", "meteoroid", "solar sail", "parachute", "retropropulsion", "heat shield",
)
SPACE_CTX = list(TIER_A_TERMS)
_G = {k: g for k, _, _, g in TOPICS}
# Gate revisions after the first precision sample (docs/research/corpus/PRECISION_SAMPLE_v1.csv, 2026-11-29):
# generic or substring-unsafe keys let off-domain titles through (quantum many-body, tactile reference frames,
# hyperbolic-plane geometry, landslide debris, PV irradiance forecasting, ...). Applied topics now also need a
# space/aerospace context term. Gates are re-applied in merge(), so revisions take effect without re-harvesting.
REVISED_GATES = {
    "lambert": [["lambert"], ["problem", "orbit", "transfer", "trajector", "two-point", "boundary value",
                              "rendezvous", "targeting", "intercept"]],
    "kepler_eq": [["kepler"], ["equation", "orbit", "propagat", "anomaly", "two-body", "universal variable",
                               "elliptic", "hyperbolic"]],
    "perturbations": [_G["perturbations"][0], ["orbit", "satellite", "spacecraft", "celestial", "planet", "asteroid",
                                               "lunar", "trajector", "geopotential", "ephemer"]],
    "nbody": [["n-body", "three-body", "3-body"], ["gravit", "orbit", "celestial", "planet", "astro", "solar system",
                                                   "star", "galax", "kepler", "integrat"]],
    "cr3bp": [["three-body", "3-body", "cr3bp", "halo orbit", "lyapunov orbit", "libration"],
              ["orbit", "restricted", "libration", "lagrang", "earth-moon", "sun-earth", "spacecraft", "trajector",
               "periodic", "celestial", "cr3bp"]],
    "direct_coll": [_G["direct_coll"][0], ["trajector", "optimal control", "orbit", "spacecraft", "mission", "launch",
                                           "ascent", "entry", "landing", "rocket", "thrust", "space"]],
    "porkchop": [_G["porkchop"][0], SPACE_CTX],
    "bplane": [["b-plane", "b plane", "hyperbolic", "approach", "targeting", "flyby", "fly-by", "encounter"],
               SPACE_CTX + ["arrival"]],
    "ref_frames": [_G["ref_frames"][0], SPACE_CTX + ["astronom", "geodes", "vlbi", "gnss", "gps", "pulsar", "star"]],
    "gravity_field": [_G["gravity_field"][0], SPACE_CTX + ["earth", "grace", "goce", "gravimetr"]],
    "rk_methods": [["runge-kutta", "runge kutta", "dormand"]],
    "optimization_nlp": [_G["optimization_nlp"][0], SPACE_CTX + ["trajector"]],
    "launch_vehicles": [_G["launch_vehicles"][0], SPACE_CTX],
    "aerothermo": [_G["aerothermo"][0], SPACE_CTX],
    "parachute": [_G["parachute"][0], SPACE_CTX + ["supersonic", "drop test"]],
    "earth_atm_models": [[k for k in _G["earth_atm_models"][0] if k != "density model"]],
    "hazard": [_G["hazard"][0], SPACE_CTX],
    "micrometeoroid": [_G["micrometeoroid"][0], [k for k in SPACE_CTX if "debris" not in k] + ["leo", "geo"]],
    "solar_irradiance": [_G["solar_irradiance"][0], SPACE_CTX + ["top of atmosphere", "total solar", "solar cycle",
                                                                 "solar variability", "spectral irradiance"]],
    "weather_nwp": [_G["weather_nwp"][0], ["launch", "rocket", "aviation", "aerospace", "upper-air", "upper air",
                                           "stratospher", "mesospher", "wind profile", "mars", "martian", "planet",
                                           "space"]],
    "data_assim": [_G["data_assim"][0], ["atmospher", "weather", "climate", "wind", "ionospher", "thermospher", "mars",
                                         "martian", "planet", "space", "orbit", "satellite"]],
    "llm_rag": [_G["llm_rag"][0], ["scientific", "science", "engineering", "technical", "simulation", "physics", "code",
                                   "software", "aerospace", "space", "literature"]],
}
TOPICS = [(k, d, q, REVISED_GATES.get(k, g)) for k, d, q, g in TOPICS]
GATES = {k: g for k, _, _, g in TOPICS}


class QuotaExhausted(RuntimeError):
    """The API's free daily budget is used up; stop instead of writing empty checkpoints."""


def get_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(6):
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            body = e.read()[:300].decode("utf-8", "replace")
            if e.code == 429 and "budget" in body.lower():
                raise QuotaExhausted(body) from e
            time.sleep(10 * (attempt + 1) if e.code == 429 else 3 * (attempt + 1))
        except Exception:  # noqa: BLE001
            time.sleep(3 * (attempt + 1))
    return {}


def _cr_record(it: dict, key: str, domain: str, hits: list[str]) -> dict:
    dp = ((it.get("issued") or {}).get("date-parts") or [[None]])[0]
    y = dp[0] if dp and dp[0] else None
    date = "" if not y else f"{y:04d}-{(dp[1] if len(dp) > 1 and dp[1] else 1):02d}-{(dp[2] if len(dp) > 2 and dp[2] else 1):02d}"
    au = it.get("author") or []
    fa = ""
    if au:
        fa = " ".join(x for x in (au[0].get("given", ""), au[0].get("family", "")) if x) or au[0].get("name", "")
    return {"doi": (it.get("DOI") or "").lower(), "title": (it.get("title") or [""])[0], "first_author": fa,
            "n_authors": len(au), "publication_date": date, "venue": (it.get("container-title") or [""])[0],
            "type": it.get("type", ""), "cited_by": it.get("is-referenced-by-count", 0), "oa": "",
            "openalex": "", "topic": key, "domain": domain, "matched": "|".join(hits), "source": "crossref"}


def harvest_crossref(per_query: int) -> None:
    """Discovery through the Crossref REST API (no key, no personal data): relevance-sorted cursor paging.
    Records come from the DOI registry itself, so DOI/title/date are authoritative by construction."""
    CK.mkdir(parents=True, exist_ok=True)
    flt = (f"until-pub-date:{DATE_MAX},type:journal-article,type:proceedings-article,type:book-chapter,"
           "type:report,type:posted-content")
    sel = "DOI,title,author,issued,container-title,type,is-referenced-by-count"
    for key, domain, query, groups in TOPICS:
        ck = CK / f"{key}.json"
        if ck.exists():
            print(f"{key:18s} checkpoint present, skipped", flush=True)
            continue
        recs, cursor, screened = [], "*", 0
        while cursor and screened < per_query:
            url = "https://api.crossref.org/works?" + urllib.parse.urlencode(
                {"query.bibliographic": query, "filter": flt, "rows": 500, "cursor": cursor, "sort": "score",
                 "order": "desc", "select": sel})
            msg = get_json(url).get("message") or {}
            items = msg.get("items", [])
            if not items:
                break
            for it in items:
                screened += 1
                hits = gate((it.get("title") or [""])[0], groups)
                if hits is not None and it.get("DOI"):
                    recs.append(_cr_record(it, key, domain, hits))
            cursor = msg.get("next-cursor")
            time.sleep(1.5)
        if screened == 0:
            print(f"{key:18s} no response; checkpoint NOT written", flush=True)
            continue
        ck.write_text(json.dumps({"key": key, "query": query, "screened": screened, "source": "crossref",
                                  "records": recs}), encoding="utf-8")
        print(f"{key:18s} screened {screened:6d} kept {len(recs):6d} (crossref)", flush=True)


def norm_title(t: str) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (t or "").lower()).strip()


@functools.lru_cache(maxsize=None)
def _word_re(k: str) -> re.Pattern:
    return re.compile(r"\b" + re.escape(k) + r"(?:s|es)?\b")


def kw_in(k: str, t: str) -> bool:
    """Keys of <= 4 characters match whole words only ('dem' must not hit 'academic', 'mpi' not 'empirical')."""
    return bool(_word_re(k).search(t)) if len(k) <= 4 else k in t


def gate(title: str, groups) -> list[str] | None:
    t = (title or "").lower()
    hits = []
    for g in groups:
        m = [k for k in g if kw_in(k, t)]
        if not m:
            return None
        hits.append(m[0])
    return hits


def window(date: str) -> str:
    if date >= "2026-11-22":
        return "post-cutoff"
    if RECENT[0] <= date <= RECENT[1]:
        return "recent"
    return "pre-cutoff"


def harvest(per_query: int) -> None:
    CK.mkdir(parents=True, exist_ok=True)
    filt = (f"has_doi:true,is_retracted:false,to_publication_date:{DATE_MAX},"
            "type:article|review|book-chapter|report")
    for key, domain, query, groups in TOPICS:
        ck = CK / f"{key}.json"
        if ck.exists():
            print(f"{key:18s} checkpoint present, skipped")
            continue
        # Basic page paging (OpenAlex serves up to 10 000 results per query this way without an API key;
        # cursor paging now requires a key, which would mean sending the owner's e-mail - not done).
        recs, screened, kept, page = [], 0, 0, 0
        while screened < per_query and page < 50:
            page += 1
            url = "https://api.openalex.org/works?" + urllib.parse.urlencode(
                {"search": query, "filter": filt, "per-page": 200, "page": page, "select": SELECT})
            d = get_json(url)
            res = d.get("results", [])
            if not res:
                break
            for w in res:
                screened += 1
                hits = gate(w.get("display_name") or "", groups)
                if hits is None:
                    continue
                auth = w.get("authorships") or []
                src = ((w.get("primary_location") or {}).get("source") or {}).get("display_name", "")
                recs.append({"doi": (w.get("doi") or "").replace("https://doi.org/", "").lower(),
                             "title": w.get("display_name") or "", "first_author":
                             (auth[0].get("author") or {}).get("display_name", "") if auth else "",
                             "n_authors": len(auth), "publication_date": w.get("publication_date") or "",
                             "venue": src or "", "type": w.get("type") or "", "cited_by": w.get("cited_by_count") or 0,
                             "oa": (w.get("open_access") or {}).get("oa_status") or "", "openalex": w.get("id", ""),
                             "topic": key, "domain": domain, "matched": "|".join(hits)})
                kept += 1
            if len(res) < 200:
                break
            time.sleep(0.12)
        ck.write_text(json.dumps({"key": key, "query": query, "screened": screened, "records": recs}), encoding="utf-8")
        print(f"{key:18s} screened {screened:6d} kept {kept:6d}", flush=True)


def merge() -> list[dict]:
    by_doi: dict[str, dict] = {}
    seen_title: dict[str, str] = {}
    for f in sorted(CK.glob("*.json")):
        if f.name.startswith("_"):
            continue
        for r in json.loads(f.read_text(encoding="utf-8"))["records"]:
            doi, nt = r["doi"], norm_title(r["title"])
            if not doi or len(nt) < 8:
                continue
            hits = gate(re.sub(r"<[^>]+>", "", r["title"]), GATES.get(r["topic"], [[""]]))
            if hits is None:                 # fails the current (possibly revised) gate
                continue
            r = dict(r, matched="|".join(hits))
            if doi in by_doi:
                e = by_doi[doi]
                if r["topic"] not in e["topics"].split("|"):
                    e["topics"] += "|" + r["topic"]
                    if r["domain"] not in e["domains"].split("|"):
                        e["domains"] += "|" + r["domain"]
                continue
            if nt in seen_title:            # same paper under another DOI (e.g. preprint + journal)
                continue
            seen_title[nt] = doi
            r = dict(r)
            r["topics"] = r.pop("topic")
            r["domains"] = r.pop("domain")
            r["window"] = window(r["publication_date"])
            by_doi[doi] = r
    return list(by_doi.values())


def verify() -> None:
    recs = merge()
    vfile = CK / "_crossref.json"
    done = json.loads(vfile.read_text(encoding="utf-8")) if vfile.exists() else {}
    for r in recs:                                  # registry-sourced records: authoritative by construction
        if r.get("source") == "crossref":
            done[r["doi"]] = "registry"
    todo = [r for r in recs if r["doi"] not in done and "," not in r["doi"]]
    print(f"{len(recs)} unique records; {len(todo)} DOIs to verify", flush=True)
    batch = 40
    for i in range(0, len(todo), batch):
        chunk = todo[i:i + batch]
        flt = ",".join("doi:" + r["doi"] for r in chunk)
        url = "https://api.crossref.org/works?" + urllib.parse.urlencode(
            {"filter": flt, "rows": batch, "select": "DOI,title,issued"})
        items = (get_json(url).get("message") or {}).get("items", [])
        got = {it.get("DOI", "").lower(): it for it in items}
        for r in chunk:
            it = got.get(r["doi"])
            if not it:
                done[r["doi"]] = "not-found"
                continue
            ct = (it.get("title") or [""])[0]
            sim = difflib.SequenceMatcher(None, norm_title(ct), norm_title(r["title"])).ratio()
            dp = ((it.get("issued") or {}).get("date-parts") or [[None]])[0]
            cy = dp[0] if dp and dp[0] else None
            y = int(r["publication_date"][:4]) if r["publication_date"][:4].isdigit() else None
            if sim < 0.85:
                done[r["doi"]] = f"title-mismatch:{sim:.2f}"
            elif cy and y and abs(cy - y) > 1:
                done[r["doi"]] = f"year-mismatch:{cy}"
            else:
                done[r["doi"]] = "verified"
        if (i // batch) % 25 == 0:
            vfile.write_text(json.dumps(done), encoding="utf-8")
            print(f"  verified batches: {i // batch + 1}/{(len(todo) + batch - 1) // batch}", flush=True)
        time.sleep(0.25)
    vfile.write_text(json.dumps(done), encoding="utf-8")


def report() -> None:
    recs = merge()
    vfile = CK / "_crossref.json"
    done = json.loads(vfile.read_text(encoding="utf-8")) if vfile.exists() else {}
    notice = re.compile(r"^\s*(retraction|retracted|erratum|errata|correction|corrigendum|expression of concern|"
                        r"withdrawn|withdrawal|editorial)\b", re.I)
    for r in recs:
        r["crossref"] = done.get(r["doi"], "unchecked")
        r["title"] = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", r["title"])).strip()   # JATS tags in titles
        if notice.match(r["title"]):
            r["crossref"] = "excluded-notice"            # retraction/erratum/correction notices are not papers
        t = r["title"].lower()
        r["tier"] = "A" if any(kw_in(k, t) for k in TIER_A_TERMS) else "B"
    recs.sort(key=lambda r: (r["tier"], r["domains"].split("|")[0], r["publication_date"]), reverse=False)
    OUT.mkdir(parents=True, exist_ok=True)
    for r in recs:
        r.setdefault("source", "openalex")
    fields = ["doi", "title", "first_author", "n_authors", "publication_date", "venue", "type", "cited_by", "oa",
              "tier", "domains", "topics", "matched", "window", "source", "crossref", "openalex"]
    with (OUT / "LITERATURE_CORPUS.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields, extrasaction="ignore")
        w.writeheader(); w.writerows(recs)
    ver = [r for r in recs if r["crossref"] in ("verified", "registry")]
    st = Counter(r["crossref"].split(":")[0] for r in recs)
    by_dom = Counter(d for r in ver for d in r["domains"].split("|"))
    by_top = Counter(t for r in ver for t in r["topics"].split("|"))
    by_win = Counter(r["window"] for r in ver)
    years = Counter(r["publication_date"][:4] for r in ver)
    screened = {}
    for f in CK.glob("*.json"):
        if not f.name.startswith("_"):
            d = json.loads(f.read_text(encoding="utf-8")); screened[d["key"]] = d["screened"]
    tier = Counter(r["tier"] for r in ver)
    tier_win = Counter((r["tier"], r["window"]) for r in ver)
    summary = {"generated": time.strftime("%Y-%m-%d"), "date_max": DATE_MAX, "queries": len(TOPICS),
               "screened": sum(screened.values()), "unique_records": len(recs), "crossref_status": dict(st),
               "verified": len(ver), "verified_by_tier": dict(tier),
               "verified_by_tier_window": {f"{a}/{b}": n for (a, b), n in sorted(tier_win.items())},
               "verified_by_window": dict(by_win), "verified_by_domain": dict(by_dom),
               "verified_by_topic": dict(by_top), "verified_by_year": dict(sorted(years.items())),
               "open_access_verified": sum(1 for r in ver if r["oa"] not in ("", "closed"))}
    (OUT / "corpus_summary.json").write_text(json.dumps(summary, indent=1), encoding="utf-8")
    print(json.dumps({k: summary[k] for k in ("screened", "unique_records", "crossref_status", "verified",
                                               "verified_by_window", "verified_by_domain")}, indent=1))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "harvest"
    n = int(sys.argv[sys.argv.index("--per-query") + 1]) if "--per-query" in sys.argv else 2000
    if cmd == "harvest":
        try:
            harvest(n)
        except QuotaExhausted as e:
            print("OpenAlex free daily budget exhausted; stopping (no empty checkpoints written):", str(e)[:160])
    elif cmd == "harvest-crossref":
        harvest_crossref(n)
    elif cmd == "verify":
        verify()
    elif cmd == "report":
        report()
