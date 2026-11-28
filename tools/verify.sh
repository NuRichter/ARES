#!/bin/sh
# ARES verification: configure (if needed), build, run all Fortran suites and the Python suite.
# Used by .githooks/pre-commit and runnable by hand:  sh tools/verify.sh
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
if [ ! -f build/build.ninja ]; then
  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release >/dev/null
fi
echo "verify: building..."
cmake --build build >/dev/null
echo "verify: Fortran test suites..."
if ! ctest --test-dir build --output-on-failure >build/ctest_last.log 2>&1; then
  grep -E "FAIL|Failed" build/ctest_last.log >&2 || true
  echo "verify: FAILED (see build/ctest_last.log)" >&2
  exit 1
fi
grep -E "tests passed" build/ctest_last.log
echo "verify: Python binding + SciPy equivalence..."
if ! python -I -m unittest discover -s tests/python >build/pytest_last.log 2>&1; then
  tail -20 build/pytest_last.log >&2
  echo "verify: FAILED (see build/pytest_last.log)" >&2
  exit 1
fi
tail -1 build/pytest_last.log
echo "verify: OK"
