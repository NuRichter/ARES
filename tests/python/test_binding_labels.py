"""Static guard: no bind(C) binding label may equal a Fortran module name.

gfortran 16.2 accepts such code silently but the resulting DLL entry point recurses into itself
(stack overflow when called). This happened twice (ares_lambert 2026-11-28, ares_atm_ussa76 2026-11-29),
so it is checked mechanically on every commit.
"""
from __future__ import annotations

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def scan():
    modules, labels = set(), {}
    for f in list(ROOT.joinpath("fortran").rglob("*.f90")) + list(ROOT.joinpath("fortran").rglob("*.F90")) + \
            list(ROOT.joinpath("app").rglob("*.f90")):
        txt = f.read_text(encoding="utf-8", errors="replace")
        for m in re.finditer(r"^\s*module\s+(?!procedure\b)([a-z_][a-z0-9_]*)\s*$", txt, flags=re.I | re.M):
            modules.add(m.group(1).lower())
        for m in re.finditer(r"bind\s*\(\s*c\s*,\s*name\s*=\s*['\"]([^'\"]+)['\"]", txt, flags=re.I):
            labels[m.group(1).lower()] = str(f.relative_to(ROOT))
    return modules, labels


class TestBindingLabels(unittest.TestCase):
    def test_no_label_equals_module_name(self):
        modules, labels = scan()
        clash = sorted(set(labels) & modules)
        rep = ROOT / "tests" / "reports"
        rep.mkdir(parents=True, exist_ok=True)
        (rep / "test_binding_labels.json").write_text(json.dumps({
            "suite": "test_binding_labels", "counts": {"PASS": int(not clash), "FAIL": int(bool(clash)), "WARNING": 0},
            "checks": [{"name": f"{len(labels)} bind(C) labels vs {len(modules)} module names", "status":
                        "PASS" if not clash else "FAIL", "measured": len(clash), "threshold": 0, "unit": "clashes",
                        "note": ", ".join(clash)}]}, indent=2), encoding="utf-8")
        self.assertGreater(len(labels), 5)
        self.assertEqual(clash, [], f"binding labels equal to module names: {clash}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
