# ARES web demo

Live: https://ares-demo-ivory.vercel.app

A static web page that presents results of the ARES engine: the 2026 Earth→Mars porkchop, highlighted
transfers with their heliocentric arcs, the 2026–2043 opportunities compared with NASA/TM-2010-216764, and the
test-suite status.

## Principles (same as the main development)
* **No numbers invented in the browser.** Every value in `web/data/*.json` is computed by the Fortran engine
  through the Python binding (`tools/build_demo_data.py`). The JavaScript only looks values up, formats and
  draws them; it contains no orbital mechanics. Where a value was not precomputed (e.g. the trajectory arc of an
  arbitrary porkchop cell) the page says so instead of approximating it.
* **Provenance on the page:** engine version, git commit and build time are shown (Data & provenance tab and the
  message bar); every result names its frame, time scale and ephemeris.
* **Researched UI rules** (`docs/design/UI_REFERENCE_RESEARCH.md`):

| Rule | Where in the demo |
|---|---|
| UIR-01 inventory vs ordered sequence | left panel: mission sequence + model; centre: views |
| UIR-02 frames/units/model with numbers | results panel, tooltips, axis titles |
| UIR-03 real states, no fake progress | playback shows precomputed days only; data-load failure shows an error, never placeholders |
| UIR-04 message panel | bottom message bar with engine status text |
| UIR-05 unavailable values distinct | porkchop legend class "no valid solution / ill-conditioned"; "—" for missing values |
| UIR-06 red/amber only for alerts | status dots only on non-zero FAIL/WARNING counts; chart colours from a separate validated palette |
| UIR-07 contrast | text tokens ≥ 4.5:1; chart palette validated (dataviz validator, both themes) |
| UIR-09 command search | Ctrl+K |
| UIR-10 progressive disclosure | "Advanced: orbit elements", table views in `<details>` |
| UIR-12 results empty until run/selected | results panel explains how to select |

* Charts follow the dataviz method: sequential single-hue ramp for C3 (favourable = highest contrast against the
  surface in both themes, C3 ≥ 30 not drawn and stated in the legend), categorical slots validated all-pairs
  (Earth, Mars, transfer), hover + keyboard access, table views.

## Rebuild the data
```
cmake --build build                      # engine + ares_capi.dll
python -I demo/tools/build_demo_data.py  # writes demo/web/data/*.json
```

## Run locally
```
python -I -m http.server 8765 --directory demo/web
```

## Deploy
Static site, no build step. Vercel project `ares-demo`: root directory `demo/web`, framework preset
"Other", no build/install command, Git-connected to `NuRichter/ARES` with production branch `main` — every
push to `main` redeploys. Data must be rebuilt locally (the engine is not run on Vercel) and committed.

## Third-party assets
IBM Plex Sans and IBM Plex Mono, loaded from Google Fonts — SIL Open Font License 1.1
(https://github.com/IBM/plex). No images, icons or 3D assets are used.
