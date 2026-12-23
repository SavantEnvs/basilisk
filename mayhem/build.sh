#!/usr/bin/env bash
#
# mayhem/build.sh — builds Basilisk's standalone C/C++ utilities and file-loader modules (no CMake/conan/
# SWIG/Python layer: the harnessed code only needs Eigen and the header-only messaging layer) in two ways:
#   1) sanitized (ASan+UBSan, DWARF 3) fuzz harnesses + -standalone reproducers  -> /mayhem/fuzz_*
#   2) the project's own gtest suites with NORMAL flags                          -> build/mayhem-test/
# Dependencies (Eigen, GoogleTest) are apt packages baked into the image; nothing is fetched here.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

SRC="${SRC:-/mayhem}"
cd "$SRC"
S=src
INC="-I$S -I/usr/include/eigen3"
# Sources of the code under test (everything the harnesses and the unit tests link). haslamBackgroundRadiation
# is left out: it needs cfitsio and is not reachable from any harness.
UTIL_C="orbitalMotion linearAlgebra rigidBodyKinematics svd signalCondition ukfUtilities"
UTIL_CXX="bskLogging BSpline discretize saturate geodeticConversion avsEigenSupport gauss_markov ItuRefAtmosphere keplerianOrbit"
MODULE_CXX="$S/architecture/_GeneralModuleFiles/sys_model.cpp $S/architecture/utilities/moduleIdGenerator/moduleIdGenerator.cpp
 $S/simulation/environment/spaceWeatherData/spaceWeatherData.cpp
 $S/fswAlgorithms/attGuidance/waypointReference/waypointReference.cpp
 $S/simulation/environment/dentonFluxModel/dentonFluxModel.cpp"

# objs <outdir> <flags...>: compile every library source into <outdir>/*.o (re-runnable: make-style skip is
# avoided on purpose, objects are rebuilt so an edited source is always picked up).
objs() {
  local out="$1"; shift
  mkdir -p "$out"
  local jobs=() f o
  for n in $UTIL_C; do jobs+=("c:$S/architecture/utilities/$n.c"); done
  for n in $UTIL_CXX; do jobs+=("x:$S/architecture/utilities/$n.cpp"); done
  for f in $MODULE_CXX; do jobs+=("x:$f"); done
  for j in "${jobs[@]}"; do
    f="${j#?:}"; o="$out/$(echo "${f#$S/}" | tr / _).o"
    if [ "${j%%:*}" = c ]; then echo "$CC -std=gnu11 $INC $* -c $f -o $o"; else echo "$CXX -std=c++17 $INC $* -c $f -o $o"; fi
  done | xargs -P "$MAYHEM_JOBS" -I{} bash -c '{}'
}

# ---------- 1) sanitized fuzz build ----------
FUZZ_OBJ=build/mayhem-fuzz
rm -rf "$FUZZ_OBJ"
# SanCov on every object (project + harness): -fsanitize=fuzzer-no-link adds the coverage instrumentation the
# libFuzzer engine (linked via $LIB_FUZZING_ENGINE) reads; the -standalone reproducers ignore it.
COV_FLAGS="-fsanitize=fuzzer-no-link"
objs "$FUZZ_OBJ" -O1 -fPIC $SANITIZER_FLAGS $DEBUG_FLAGS $COV_FLAGS
X="$FUZZ_OBJ/extra"; mkdir -p "$X"
LIBOBJS=$(ls "$FUZZ_OBJ"/*.o)
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$X/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$X/standalone_main.o"

for h in fuzz_orbital_motion fuzz_attitude_linalg fuzz_space_weather fuzz_waypoint_reference fuzz_denton_flux fuzz_bspline_geodetic; do
  $CXX -std=c++17 $INC -Imayhem/harnesses -O1 $SANITIZER_FLAGS $DEBUG_FLAGS $COV_FLAGS -c "mayhem/harnesses/$h.cpp" -o "$X/$h.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$X/$h.o" $LIBOBJS "$X/lsan_off.o" -lm -o "/mayhem/$h"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$X/$h.o" "$X/standalone_main.o" $LIBOBJS "$X/lsan_off.o" -lm -o "/mayhem/$h-standalone"
done

# ---------- 2) the project's own unit tests, normal flags ----------
TEST_OBJ=build/mayhem-test
rm -rf "$TEST_OBJ"
objs "$TEST_OBJ" -O1 -fPIC $COVERAGE_FLAGS
T=$S/architecture/utilities/tests
TESTLIBS=$(ls "$TEST_OBJ"/*.o)
tbuild() { # <name> <sources...>
  local name="$1"; shift
  local cobjs=() cxxobjs=() f
  for f in "$@"; do
    case "$f" in
      *.c) $CC -std=gnu11 $INC -I$T -O1 $COVERAGE_FLAGS -c "$f" -o "$TEST_OBJ/t_${name}_$(basename "$f").o"; cobjs+=("$TEST_OBJ/t_${name}_$(basename "$f").o");;
      *.cpp) $CXX -std=c++17 $INC -I$T -O1 $COVERAGE_FLAGS -c "$f" -o "$TEST_OBJ/t_${name}_$(basename "$f").o"; cxxobjs+=("$TEST_OBJ/t_${name}_$(basename "$f").o");;
    esac
  done
  $CXX $COVERAGE_FLAGS "${cxxobjs[@]}" "${cobjs[@]}" $TESTLIBS -lgtest -lgtest_main -lpthread -lm -o "$TEST_OBJ/$name"
}
tbuild test_orbitalMotion $T/test_orbitalMotion.cpp $T/test_orbitalMotion_c.c
tbuild test_rigidBodyKinematics $T/test_rigidBodyKinematics.cpp
tbuild test_linearAlgebra $T/test_linearAlgebra.cpp $T/test_linearAlgebraComparisons.cpp $T/test_linearAlgebraSvd.cpp
tbuild test_saturate $T/test_saturate.cpp
tbuild test_discretize $T/test_discretize.cpp
tbuild test_BSpline $T/test_BSpline.cpp
tbuild test_geodeticConversion $T/test_geodeticConversion.cpp
tbuild test_linearInterpolation $T/test_linearInterpolation.cpp
