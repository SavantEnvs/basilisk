#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# RUN the project's own GoogleTest suites (src/architecture/utilities/tests), built by mayhem/build.sh with
# normal flags into build/mayhem-test/. Each gtest binary asserts known answers (orbit-element round trips,
# MRP/DCM conversions, matrix inverses, SVD, B-spline and interpolation values, ...). A binary that prints no
# gtest summary (missing, or neutered into a no-op) counts as one failure.
TESTDIR="$SRC/build/mayhem-test"
passed=0; failed=0; skipped=0
for t in test_orbitalMotion test_rigidBodyKinematics test_linearAlgebra test_saturate test_discretize \
         test_BSpline test_geodeticConversion test_linearInterpolation \
         test_gaussMarkov test_avsEigenMRP test_avsEigenSupport test_bilinearInterpolation test_messageAge \
         test_stateExtrapolation test_utcTime test_bskLogging test_unitTestComparators; do
  bin="$TESTDIR/$t"
  if [ ! -x "$bin" ]; then echo "missing test runner $bin (mayhem/build.sh should have built it)" >&2; failed=$((failed+1)); continue; fi
  out=$("$bin" 2>&1); rc=$?
  echo "$out" | tail -n 4
  p=$(echo "$out" | sed -n 's/^\[  PASSED  \] \([0-9]*\) test.*/\1/p' | tail -1)
  f=$(echo "$out" | sed -n 's/^\[  FAILED  \] \([0-9]*\) test.*/\1/p' | tail -1)
  sk=$(echo "$out" | sed -n 's/^\[  SKIPPED \] \([0-9]*\) test.*/\1/p' | tail -1)
  ran=$(echo "$out" | sed -n 's/^\[==========\] \([0-9]*\) test.* ran\..*/\1/p' | tail -1)
  if [ -z "$ran" ] || [ "${ran:-0}" -eq 0 ]; then failed=$((failed+1)); continue; fi
  passed=$((passed + ${p:-0})); failed=$((failed + ${f:-0})); skipped=$((skipped + ${sk:-0}))
  [ "$rc" -eq 0 ] || [ "${f:-0}" -gt 0 ] || failed=$((failed+1))
done

# The plain-C regression programs: upstream registers each case as `add_test(... <binary> <case>)` (see
# src/architecture/utilities/tests/CMakeLists.txt); a case passes iff the program exits 0 on it.
c_cases() { # <binary> <cases...>
  local name="$1" bin="$TESTDIR/$1"; shift
  if [ ! -x "$bin" ]; then echo "missing test runner $bin (mayhem/build.sh should have built it)" >&2; failed=$((failed+$#)); return; fi
  local c
  for c in "$@"; do
    if "$bin" "$c" >/dev/null 2>&1; then passed=$((passed+1)); else echo "FAILED: $name $c" >&2; failed=$((failed+1)); fi
  done
}
c_cases test_linearAlgebraSafety emptyOperations emptyReductions safeSquareRoot scratchLimits dimensionOverflow \
    submatrixBounds blockIndices emptyInnerProducts capacityBoundary largeProductInputs \
    outerProductOverlap largeOuterProduct submatrixOverlap largeSubmatrix \
    rectangularInverseBoundary squareMatrixConventions
c_cases test_linearAlgebraContracts singularInverse singularInverseGrowth inversePivotScales inverseRankBoundary \
    inverseConditionSingular inverseConditionBoundary inverseConditionScales arithmeticStorage \
    outerProductStorage submatrixTraversal perpendicularRange
c_cases test_linearAlgebraRoots cubicSmallTerm cubicSmallRealRoot cubicKnownRoots cubicComplexConvention cubicOverlap \
    eigenDiagonal eigenJacobiPairs eigenRotatedSpectra eigenNonsymmetric eigenOverlap
c_cases test_linearAlgebraFactorizations determinantKnown determinantBoundary determinantRange cofactorRange \
    nearlyDependentSquare inversePivoting inverseBoundary inverseOverlap inverseFailures cofactorSingular \
    cofactorOverlap leastSquaresKnown minimumNormKnown rectangularNearDependent rectangularPivoting \
    rectangularSquare rectangularOverlap rectangularRankFailure rectangularPolicies rectangularBoundary nonfiniteInverse
c_cases test_linearAlgebraArithmetic vElementwiseMultOverlap vAddOverlap vSubtractOverlap vScaleOverlap vNormalizeOverlap \
    v2AddOverlap v2SubtractOverlap v2ScaleOverlap v2NormalizeOverlap \
    v3AddOverlap v3SubtractOverlap v3ScaleOverlap v3NormalizeOverlap v6ScaleOverlap \
    mAddOverlap mSubtractOverlap mScaleOverlap m22AddOverlap m22SubtractOverlap m22ScaleOverlap \
    m33AddOverlap m33SubtractOverlap m33ScaleOverlap m66AddOverlap m66SubtractOverlap m66ScaleOverlap \
    largeArithmetic arithmeticDimensions maximumNonfinite normalizationPolicy sortNonfinite \
    sortThreeNonfinite sortPatterns fixedInverseNonfinite fixedInverseFinite \
    fixedInverseSingular fixedInverseRankBoundary fixedInversePivotScales multiplicationFamilies
emit_ctrf "gtest+c-regressions" "$passed" "$failed" "$skipped"
