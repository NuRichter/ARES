# ARES literature corpus (metadata, up to 2026-11-29)

A large **discovery corpus**: bibliographic metadata of papers relevant to the ARES domains, harvested from the
DOI registry. It is used to find work to read. It is **not** a reading list that has been reviewed, and it is
not the citation base: ARES cites only the curated, individually checked references in
`docs/research/REFERENCES.md`, `ENVIRONMENTAL_REFERENCES.md` and `CORE_REFERENCES.md`.

Generated 2026-11-29 by `tools/literature_corpus.py`.

## Result

| Quantity | Count |
|---|---|
| Queries (topics) | 84 |
| Records screened (relevance-ranked, ≤ 2,000 per query) | 167,600 |
| Unique records after title gates and de-duplication | 48,674 |
| Excluded: retraction / erratum / correction / withdrawal notices | 270 |
| Excluded: OpenAlex record not found in Crossref, or title mismatch | 4 + 3 |
| **Verified records in the corpus** | **48,397** |
| Tier A (title names a space, planetary, aerospace or orbital subject) | 32,213 |
| Tier B (method or environment paper; title does not name such a subject) | 16,184 |
| **Estimated in scope** (precision sample v2, below) | **≈ 39,500 (95 % range 34,400–42,000)** |

**Publication-date windows** (Crossref `issued` date):

| Window | All | Tier A |
|---|---|---|
| before 2025-11-21 | 44,468 | 30,130 |
| 2025-11-21 … 2026-11-21 (spec "recent" window) | 3,893 | 2,067 |
| **2026-11-22 … 2026-11-29 (after the spec cutoff)** | **36** | 16 |

The post-cutoff window is reported separately as the addendum requires. It is a lower bound: DOI deposits for
the most recent week are incomplete when the harvest runs.

**Domains** (a record can belong to several): astrodynamics 12,937 · space environment 6,527 · propulsion 5,300 ·
EDL 4,323 · terrain 4,090 · ML 4,058 · environment 4,047 · numerics 3,908 · computing 3,814.

## Method

1. **Discovery.** Crossref REST API, `query.bibliographic` with relevance ranking and cursor paging, filtered to
   `until-pub-date:2026-11-29` and to journal articles, proceedings papers, book chapters, reports and preprints.
   No API key or personal data is sent. Two topics (`lambert`, `kepler_eq`) were first harvested from OpenAlex
   before its free daily budget ran out. Those records were then checked against Crossref (title similarity
   ≥ 0.85, publication year ± 1).
2. **Title gates.** Every topic has keyword groups. A record is kept only if its title contains at least one term
   from every group. Keys of four characters or fewer match whole words only. Gates are re-applied when the corpus
   is merged, so a revised gate takes effect without a new harvest.
3. **De-duplication** by DOI, then by normalised title (the same paper as preprint and journal version is
   kept once). Topics and domains are merged.
4. **Exclusions.** Retraction, erratum, correction, expression-of-concern, withdrawal and editorial notices.
   Records whose DOI did not resolve or whose title did not match. JATS markup is stripped from titles.
5. **Tiering.** A record is Tier A if its title contains a term from `TIER_A_TERMS` (space, orbit, Mars, rover,
   hypersonic, thruster, …); otherwise it is Tier B.

## Precision (how much of it is actually relevant)

Precision was measured, not assumed. Random samples of 40 titles per tier were judged as **D** (in-domain),
**M** (a method ARES can use: numerics, ML, HPC, terrain processing) or **O** (off-domain). The judgements are
in `PRECISION_SAMPLE_v1.csv` and `PRECISION_SAMPLE_v2.csv`.

| Sample | Records | Tier A in scope | Tier B in scope |
|---|---|---|---|
| v1: first gates | 61,501 | 37/40 | 16/40 |
| v2: revised gates | 48,397 | 40/40 (Wilson 95 %: 0.91–1.00) | 18/40 (0.31–0.60) |

Sample v1 showed that generic or substring-unsafe gate keys let in off-domain titles: quantum many-body physics,
hyperbolic-plane geometry, tactile "reference frames", landslide "debris", photovoltaic irradiance forecasting,
`dem` inside "academic", `mpi` inside "empirical". The gates were revised (`REVISED_GATES` in the tool, applied
topic by topic). The revision removed 13,104 records, and sample v2 was drawn afterwards.

**Caveats on the judgements.** They were made by the assistant that built the tool, from titles only, without
abstracts. Use them as an estimate with the stated intervals, not as peer review. Tier B is roughly half
off-domain (PINN papers on neurons or soil, DEM papers on river runoff, generic ODE theory). Filter on
`tier = A` when you need a high-precision subset.

## Known limitations

* **Not exhaustive.** Each query is capped at the 2,000 highest-ranked records, and only titles are screened.
* **Thin coverage** remains for `sci_software` (2), `mars_wind` (2), `mars_mcd_gram` (17),
  `optimization_nlp` (22), `terrain_ml` (25) and `weather_nwp` (32). The targeted queries `mars_meteo_obs` (128)
  and `space_software` (231) were added to partly offset this.
* **Coverage gaps.** arXiv preprints without a DOI, and NTRS reports without a DOI, are not in Crossref.
  Classic NASA/JPL technical reports therefore stay in the curated lists.
* The `issued` date can be the online-first date, which shifts some records between windows by weeks.
* Tier terms miss some in-domain titles, for example "low-thrust many-revolution transfers" lands in Tier B.

## Files and reproduction

| File | Content |
|---|---|
| `LITERATURE_CORPUS.csv` | one row per record: DOI, title, first author, author count, date, venue, type, citation count, tier, domains, topics, matched gate terms, window, source, verification status |
| `corpus_summary.json` | counts by status, tier, window, domain, topic, year; precision-sample statistics |
| `PRECISION_SAMPLE_v1.csv`, `PRECISION_SAMPLE_v2.csv` | the judged random samples |

```
python -I tools/literature_corpus.py harvest-crossref   # discovery; checkpoints in workspace/CHECKPOINTS/literature/
python -I tools/literature_corpus.py verify             # Crossref check of OpenAlex-sourced records
python -I tools/literature_corpus.py report             # writes this directory
```

The checkpoints are git-ignored. A re-run of `harvest-crossref` reproduces the procedure, but not the exact
records: Crossref relevance ranking and its index change over time.
