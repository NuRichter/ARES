# UI Reference Research (pass 1)

Date 2026-11-28. Purpose: Governing Addendum §4 — study how real engineering software presents complex
information **before** any ARES interface is designed. Only sources actually read are summarised; access
status is stated for each. No screenshots are reproduced (licensing); links point to the originals.

## Sources

| ID | Source | Access | Authority |
|---|---|---|---|
| S1 | NASA GMAT user guide DocBook sources: `doc/help/src/Using_UserInterfaces.xml`, `Using_ResourcesTree.xml`, `Using_MissionTree.xml`, `Using_CommandSummary.xml`, `Using_OutputTree.xml`, `Using_ScriptEditor.xml` in https://github.com/nasa/GMAT (commit `fba14dc422`) | read in full | official (Apache-2.0) |
| S2 | NASA-STD-3001 Vol. 2 Rev. C (2022-04-08), Human Factors, Habitability and Environmental Health, https://www.nasa.gov/wp-content/uploads/2020/10/2022-04-08_nasa-std-3001_vol_2_rev_c_final.pdf (sha256 857edeeb…) | read: §10 crew-interface requirements V2 10000–10121, Table 33 | official NASA standard |
| S3 | W3C WCAG 2.2, https://www.w3.org/TR/WCAG22/ | read: SC 1.4.1, 1.4.3, 1.4.11 | W3C Recommendation |
| S4 | QGIS 3.44 user manual, GUI chapter, https://docs.qgis.org/latest/en/docs/user_manual/introduction/qgis_gui.html | read (menus/toolbars verbatim; panel table, locator and status bar via fetch summary) | official |
| S5 | ParaView documentation (docs.paraview.org v6.1 basic usage, displaying data; properties-panel reference) | **search-result summary only** — pages not opened | official, indirect |
| S6 | ISA blog "The High-Performance HMI" (https://blog.isa.org/the-high-performance-hmi) and trade articles on ISA-101 | **search-result summary only**; the ISA-101.01 standard text was not accessed | secondary |
| — | Blender manual (docs.blender.org) | **not accessed** — HTTP 403 to automated fetch | — |
| — | GMAT documentation mirror (documentation.help) | not accessed — HTTP 403 | — |
| — | STK, FreeFlyer, OpenSpace, VisIt, mission-control displays | **not yet researched** (pass 2) | — |
| — | Krug, *Don't Make Me Think*; Norman, *The Design of Everyday Things* | named by the Addendum; books not consulted in this pass | — |

## Findings per reference

### S1 — GMAT (closest domain analogue)
* **Two interchangeable representations:** GUI and script "are interchangeable and each supports most of the
  functionality". Only one script is the **active script**, shown with a bold name and an "Active Script"
  status indicator; edits on either side need explicit synchronisation ("Save,Sync,Run").
* **Resources vs. sequence:** a *Resources tree* holds objects (spacecraft, hardware, solvers…) in folders by
  category, added by right-click on the folder; a separate *Mission tree* is the **ordered, hierarchical
  command sequence**, executed top to bottom, with control-logic children and view filters.
* **Results attached to commands:** *Command Summary* shows state after a command (Cartesian, spherical,
  Keplerian; for hyperbolas **B-plane, DLA, RLA**). It is empty until the mission has run, and shows an
  abbreviated summary when elements are singular.
* **Outputs:** *Output tree* lists report files and plots; closing a plot window needs a re-run to restore it.
* **Feedback:** toolbar Run / Pause / Stop; a **Message Window** receives warnings, errors and progress (e.g.
  detailed script syntax errors); the status bar shows a **Busy** indicator while running and cursor
  latitude/longitude over ground tracks. The Mission tree can be undocked.

### S2 — NASA-STD-3001 Vol. 2 Rev. C (requirements directly applicable to a desktop tool)
* V2 10005/10006/10009/10010: standardised interfaces, nomenclature, operating methods and layouts.
* V2 10007: "Each program shall establish display standards, an icon library, and a labeling plan."
* V2 10008: "Units of measure shall be consistent across like items."
* V2 10013/10014: actions and commands with different outcomes must be distinguishable.
* V2 10015/10016: cognitive aids to reduce memory demand; cue saliency proportional to importance/urgency.
* V2 10017/10018: system health/status available; "System messages shall be specific and informative."
* V2 10020: "unique feedback when a data parameter is stale, missing, or unavailable."
* V2 10021: positive indication of control activation.
* V2 10027/10028: prevent inadvertent operation; allow recovery from it.
* V2 10031/10032: most important/frequent controls in the most prominent zone; group by function.
* V2 10060–10063: labels where needed, consistent, placed on or adjacent to the item.
* V2 10080: confirmation before critical, hazardous or destructive commands.
* V2 10118/10119: **red = highest alert level, yellow = second highest.**
* V2 10001: target NASA-modified System Usability Scale ≥ 85 (a measurable acceptance criterion).
* Table 33: character contrast ≥ 0.2 (Weber); character height ≥ 0.25° visual angle, ≥ 0.4° preferred
  ("0.25 deg is 10-point type at 32 in").

### S3 — WCAG 2.2
* 1.4.3: text contrast ≥ 4.5:1 (large text ≥ 3:1). 1.4.11: UI components and states ≥ 3:1.
* 1.4.1: colour must not be the only means of conveying information.

### S4 — QGIS
* Five regions: menu bar, toolbars, **panels**, map view, status bar. Panels/toolbars can be shown, hidden and
  moved anywhere; Ctrl+1…Ctrl+9 toggle the main panels; "Toggle Map Only" hides all chrome.
* **Locator** (Ctrl+K) searches layers, features and actions, with prefix filters (e.g. `l cad`).
* Status bar: progress for long operations, cursor coordinates (units/precision configurable), scale, rotation,
  **CRS button**, render toggle, and a messages button opening the log panel.

### S5 — ParaView (indirect)
* Three default areas: Pipeline Browser, Properties/Information tabs, render views. Properties edits for
  sources/filters require **Apply**; view properties apply immediately; an Advanced toggle reveals expert
  parameters; panels are dockable; views live in splittable layout cells.

### S6 — High-performance HMI (indirect)
* Muted (grey) backgrounds with colour reserved for alarms/abnormal states; consistent layouts; display
  hierarchy. Treated as a direction to test, not as a verified ISA-101 requirement.

## Cross-cutting patterns (seen in ≥ 2 independent sources)
1. Object inventory (tree/browser) separate from the ordered process (mission sequence / pipeline) — S1, S5.
2. Explicit run state and a dedicated message/log area — S1, S4, S2 (V2 10017/10018).
3. Dockable, toggleable panels with a "focus on the main view" mode — S1, S4, S5.
4. Command search — S4 (locator); also required by the ARES spec §14 ("searchable commands").
5. Frame/units always visible — S4 (CRS in status bar), S2 (V2 10008), S1 (Command Summary per coordinate system).
6. Colour reserved for alert severity, never the sole cue — S2 (V2 10118/10119), S3 (1.4.1), S6.
7. Progressive disclosure of expert parameters — S5 (Advanced toggle); Addendum §2.2.

## Derived ARES UI requirements (traceable; to be refined in INTERACTION_SPECIFICATION.md)
| ID | Requirement | Basis |
|---|---|---|
| UIR-01 | Left: *Mission inventory* (spacecraft, bodies, models). Centre: views. A separate ordered *Mission sequence* (departure → cruise → TCM → arrival) | S1, pattern 1 |
| UIR-02 | Every computed result names its frame, time scale, ephemeris model and units next to the number | S2 V2 10008, S4, ARES ADR-003 (model reported) |
| UIR-03 | Run controls with real states (idle / running / cancelling / done / failed) driven by engine status codes; no synthetic progress | S1, S2 V2 10017/10021, Addendum §2.3 |
| UIR-04 | A message panel receives ARES status messages verbatim (e.g. "ill-conditioned transfer plane (status 8)") | S1 Message Window, S2 V2 10018 |
| UIR-05 | Stale or unavailable values shown distinctly (e.g. outside ephemeris span) | S2 V2 10020 |
| UIR-06 | Red only for highest alert, amber for second; every alert also has text/icon | S2 V2 10118/10119, S3 1.4.1 |
| UIR-07 | Text ≥ 4.5:1, UI components ≥ 3:1 contrast, in light and dark themes | S3 1.4.3, 1.4.11 |
| UIR-08 | Minimum UI text 0.25° visual angle (≈10 pt at 81 cm), 0.4° preferred for primary numbers | S2 Table 33 |
| UIR-09 | Command search (Ctrl+K) over all actions and objects | S4, spec §14 |
| UIR-10 | Expert parameters behind an "Advanced" disclosure; defaults visible | S5, Addendum §2.2 |
| UIR-11 | Confirmation only for destructive actions (delete mission, overwrite results); everything else undoable | S2 V2 10027/10028/10080, Addendum §2.1 |
| UIR-12 | Results panel per sequence step, empty with an explanation until run (GMAT Command Summary pattern) | S1 |
| UIR-13 | Usability acceptance: NASA-modified SUS ≥ 85 when real participants are available; until then label evaluations "simulated" | S2 V2 10001, Addendum §2.4 |

## Next research pass
STK and FreeFlyer documentation, OpenSpace UI, VisIt, a mission-control console reference (e.g. NASA
publications on MCC display design via NTRS), Blender manual via a browser session, and the two books named
in the Addendum.
