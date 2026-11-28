"""Generate screening-level literature summaries from the verified reference CSVs.

Outputs (docs/research/):
  LITERATURE_REVIEW.md          general collection, per-category overview
  ENVIRONMENTAL_RESEARCH.md     environmental collection, per-category overview vs spec targets
  RECENT_RESEARCH_2025_2026.md  every reference published 2025-11-21..2026-11-21
  reference_counts.json         machine-readable counts

All numbers are computed from the CSVs. The text states plainly that entries are title-screened and
metadata-verified, not read in full.
"""
from __future__ import annotations

import csv
import json
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
R = ROOT / "docs" / "research"

ENV_TARGETS = {
    "Mars atmospheric modeling": 30, "Earth atmosphere and launch weather": 20,
    "Planetary surface and terrain modeling": 25, "Mars climate and meteorology": 20,
    "Atmospheric entry and aerodynamics": 25, "Dust storms and suspended particles": 15,
    "Radiation and space weather": 15, "Solar radiation and thermal environments": 15,
    "Planetary geology and surface materials": 15, "Numerical environmental simulation and data assimilation": 20,
}

HEADER = ("> **Screening level.** Every entry was found through OpenAlex, passed a title-keyword relevance gate,\n"
          "> and its DOI was independently resolved through Crossref (title and year cross-checked). No entry\n"
          "> in this file has been read in full; summaries below are computed from metadata only.\n")


def load(name: str) -> list[dict]:
    p = R / name
    if not p.exists():
        return []
    with p.open(encoding="utf-8") as f:
        return list(csv.DictReader(f))


def overview(rows: list[dict], targets: dict | None = None) -> str:
    by = defaultdict(list)
    for r in rows:
        by[r["classification"]].append(r)
    out = ["| Category | n | target | recent (2025-11-21..) | years | open access | top venues |",
           "|---|---:|---:|---:|---|---:|---|"]
    cats = list(targets) if targets else sorted(by)
    for c in cats:
        rs = by.get(c, [])
        if not rs:
            out.append(f"| {c} | 0 | {targets.get(c, '') if targets else ''} | 0 | — | — | — |")
            continue
        yrs = sorted(int(r["year"]) for r in rs if r["year"].isdigit())
        rec = sum(r["window"].startswith("2025") for r in rs)
        oa = sum(r["access"].startswith("open") for r in rs)
        ven = ", ".join(v for v, _ in Counter(r["venue"] for r in rs if r["venue"]).most_common(3))
        out.append(f"| {c} | {len(rs)} | {targets.get(c, '') if targets else ''} | {rec} | {yrs[0]}–{yrs[-1]} | "
                   f"{oa} | {ven} |")
    return "\n".join(out)


def most_cited(rows: list[dict], k: int = 3) -> str:
    by = defaultdict(list)
    for r in rows:
        by[r["classification"]].append(r)
    lines = []
    for c in sorted(by):
        top = sorted(by[c], key=lambda r: -int(r["cited_by"] or 0))[:k]
        lines.append(f"\n**{c}** — most-cited screened entries (citation counts from OpenAlex):")
        for r in top:
            lines.append(f"* {r['title']} ({r['year']}, {r['venue']}) — {r['cited_by']} citations — https://doi.org/{r['doi']}")
    return "\n".join(lines)


def main() -> None:
    core = load("CORE_REFERENCES.csv")
    gen = load("REFERENCES.csv")
    env = load("ENVIRONMENTAL_REFERENCES.csv")
    rec_gen = [r for r in gen if r["window"].startswith("2025")]
    rec_env = [r for r in env if r["window"].startswith("2025")]

    counts = {"core_used_in_code": len(core), "general_screened": len(gen), "environmental_screened": len(env),
              "general_total_incl_core": len(gen) + len(core), "total_unique": len(core) + len(gen) + len(env),
              "recent_general": len(rec_gen), "recent_environmental": len(rec_env),
              "fully_reviewed": sum(1 for r in core if "read" in r.get("access", ""))}
    (R / "reference_counts.json").write_text(json.dumps(counts, indent=2), encoding="utf-8")

    (R / "LITERATURE_REVIEW.md").write_text(
        "# Literature Review — general collection (screening level)\n\n" + HEADER +
        f"\nGeneral collection: {len(gen)} screened + {len(core)} core references used in code "
        f"(see CORE_REFERENCES.csv and RESEARCH_TO_IMPLEMENTATION_MAP.md). "
        f"{len(rec_gen)} screened entries fall in the 2025-11-21..2026-11-21 window.\n\n"
        + overview(gen) + "\n" + most_cited(gen) + "\n", encoding="utf-8", newline="\n")

    (R / "ENVIRONMENTAL_RESEARCH.md").write_text(
        "# Environmental Research — collection overview (screening level)\n\n" + HEADER +
        f"\nEnvironmental collection: {len(env)} of 200 targeted (spec §3.2 distribution).\n\n"
        + overview(env, ENV_TARGETS) + "\n" + most_cited(env) +
        "\n\n## Use in ARES\nNone of these papers has been implemented yet; the environment engine (milestone M3) "
        "will select its models from this collection and move the chosen papers into CORE_REFERENCES.csv after "
        "full-text review.\n", encoding="utf-8", newline="\n")

    lines = ["# Recent Research (2025-11-21 to 2026-11-21)\n", HEADER,
             f"\n{len(rec_gen)} general + {len(rec_env)} environmental entries. Publication dates are as reported by "
             "OpenAlex (may be online-first dates).\n"]
    for title, rows in (("General", rec_gen), ("Environmental", rec_env)):
        lines.append(f"\n## {title}\n")
        by = defaultdict(list)
        for r in rows:
            by[r["classification"]].append(r)
        for c in sorted(by):
            lines.append(f"\n### {c}\n")
            for r in sorted(by[c], key=lambda r: r["publication_date"]):
                lines.append(f"* {r['publication_date']} — {r['title']} — *{r['venue']}* — https://doi.org/{r['doi']}")
    (R / "RECENT_RESEARCH_2025_2026.md").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(counts))


if __name__ == "__main__":
    main()
