#!/usr/bin/env bash
#
# mayhem/build.sh — builds Basilisk's standalone C/C++ utilities and file-loader modules (no CMake/conan/
# SWIG/Python layer: the harnessed code only needs Eigen and the header-only messaging layer) in two ways:
#   1) sanitized (ASan+UBSan, DWARF 3) fuzz harnesses + -standalone reproducers  -> /mayhem/fuzz_*
#   2) the project's own gtest suites with NORMAL flags                          -> build/mayhem-test/
# Dependencies: Eigen and GoogleTest are apt packages baked into the image; CSPICE (a fuzz target itself) is built
# from the pinned source the Dockerfile caches under /opt/toolchains/deps/cspice-67/src, MuJoCo likewise under
# /opt/toolchains/deps/mujoco-<version>. Nothing is fetched here.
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
 $S/simulation/environment/dentonFluxModel/dentonFluxModel.cpp
 $S/simulation/environment/_GeneralModuleFiles/planetRadiationBase.cpp
 $S/simulation/environment/_GeneralModuleFiles/atmosphereBase.cpp
 $S/simulation/environment/TabularAtmosphere/tabularAtmosphere.cpp
 $S/simulation/communication/linkBudget/linkBudget.cpp"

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

# CSPICE is a fuzz target (untrusted kernel files), so it is built here from the cached source with the fuzz
# flags (ASan + SanCov, DWARF 3), out of tree. UBSan is left off for it: it is f2c-generated code that shifts and
# casts in ways UBSan reports on every kernel. The library is linked only into fuzz_spice_kernel.
CSPICE=/opt/toolchains/deps/cspice-67/src
[ -f "$CSPICE/include/SpiceUsr.h" ] || { echo "missing $CSPICE (the Dockerfile caches it)"; exit 1; }
CSP="$FUZZ_OBJ/cspice"; mkdir -p "$CSP"
CSP_SAN=$(echo "$SANITIZER_FLAGS" | sed 's/-fsanitize=address,undefined/-fsanitize=address/')
ls "$CSPICE"/src/cspice/*.c "$CSPICE"/src/csupport/*.c | xargs -P "$MAYHEM_JOBS" -I{} bash -c \
  "$CC -std=gnu89 -w -DNON_UNIX_STDIO -I$CSPICE/include -O1 -fPIC $CSP_SAN $DEBUG_FLAGS $COV_FLAGS -c {} -o $CSP/\$(basename {} .c)_\$(basename \$(dirname {})).o"
rm -f "$CSP/libcspice.a"; ar rcs "$CSP/libcspice.a" "$CSP"/*.o

# MuJoCo is a fuzz target too (untrusted MJCF models): built from the cached source + dependency tarballs with the
# fuzz flags, out of tree under build/ (gitignored); it yields libmujoco.so, linked only into fuzz_mujoco_model.
MJ=/opt/toolchains/deps/mujoco-$(cat libs/mujoco/version.txt)
[ -f "$MJ/src/CMakeLists.txt" ] || { echo "missing $MJ (the Dockerfile caches it)"; exit 1; }
MJB=build/mayhem-mujoco
# Relaxed for MuJoCo only: nonnull-attribute and pointer-overflow. Its memcpy/memset(NULL, .., 0) and NULL+0 on empty arrays (first hits
# engine_util_misc.c:2066 and engine_core_constraint.c:579, reached by small ordinary models) abort almost any model with an empty array,
# although a zero-length access touches no memory. ASan and every other UBSan check stay on and halting.
MJ_RELAX=""; case "$SANITIZER_FLAGS" in *undefined*) MJ_RELAX="-fno-sanitize=nonnull-attribute,pointer-overflow";; esac
rm -rf "$MJB" "$MJB-deps"
# CMake copies a custom CMakeLists.txt into one dependency's source dir, so the (read-only) cached sources are
# copied to a writable scratch dir under build/ first.
cp -r "$MJ/deps" "$MJB-deps"
FCDIRS=""
for n in ccd qhull tinyxml2 tinyobjloader miniz lodepng marchingcubecpp; do
  FCDIRS="$FCDIRS -DFETCHCONTENT_SOURCE_DIR_$(echo $n | tr a-z A-Z)=$PWD/$MJB-deps/$n"
done
cmake -S "$MJ/src" -B "$MJB" -G Ninja -DCMAKE_BUILD_TYPE=None \
  -DCMAKE_C_FLAGS="-O1 -fPIC $SANITIZER_FLAGS $MJ_RELAX $DEBUG_FLAGS $COV_FLAGS" \
  -DCMAKE_CXX_FLAGS="-O1 -fPIC $SANITIZER_FLAGS $MJ_RELAX $DEBUG_FLAGS $COV_FLAGS" \
  -DBUILD_SHARED_LIBS=OFF -DMUJOCO_ENABLE_LTO=OFF -DMUJOCO_HARDEN=OFF -DMUJOCO_BUILD_EXAMPLES=OFF \
  -DMUJOCO_BUILD_SIMULATE=OFF -DMUJOCO_BUILD_TESTS=OFF -DMUJOCO_TEST_PYTHON_UTIL=OFF \
  $FCDIRS \
  -DFETCHCONTENT_FULLY_DISCONNECTED=ON > "$MJB.configure.log" 2>&1 || { tail -40 "$MJB.configure.log"; exit 1; }
cmake --build "$MJB" --target mujoco -j "$MAYHEM_JOBS" > "$MJB.build.log" 2>&1 || { tail -40 "$MJB.build.log"; exit 1; }
# MuJoCo's CMake always builds libmujoco as a shared library (its dependencies are linked into it statically); it
# stays under build/ inside the image, found through an absolute rpath, so nothing under /opt/toolchains is a .so.
MJSO=$(find "$PWD/$MJB" -name 'libmujoco.so' | head -1)
[ -n "$MJSO" ] || { echo "libmujoco.so was not built"; exit 1; }

for h in fuzz_orbital_motion fuzz_attitude_linalg fuzz_space_weather fuzz_waypoint_reference fuzz_denton_flux fuzz_bspline_geodetic \
         fuzz_albedo_grid fuzz_link_budget_tables fuzz_tabular_atmosphere fuzz_spice_kernel fuzz_mujoco_model; do
  HINC=""; HLIB=""
  if [ "$h" = fuzz_spice_kernel ]; then HINC="-I$CSPICE/include"; HLIB="$CSP/libcspice.a"; fi
  if [ "$h" = fuzz_mujoco_model ]; then HINC="-I$MJ/src/include"; HLIB="$MJSO -Wl,-rpath,$(dirname "$MJSO") -lpthread"; fi
  $CXX -std=c++17 $INC $HINC -Imayhem/harnesses -O1 $SANITIZER_FLAGS $DEBUG_FLAGS $COV_FLAGS -c "mayhem/harnesses/$h.cpp" -o "$X/$h.o"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$X/$h.o" $LIBOBJS $HLIB "$X/lsan_off.o" -lm -o "/mayhem/$h"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$X/$h.o" "$X/standalone_main.o" $LIBOBJS $HLIB "$X/lsan_off.o" -lm -o "/mayhem/$h-standalone"
done

# ---------- 2) the project's own unit tests, normal flags ----------
TEST_OBJ=build/mayhem-test
rm -rf "$TEST_OBJ"
# -O0 (upstream's default CMake build has no optimisation): at -O1 clang turns safeSqrt's branch into a select that raises FE_INVALID, which the safeSquareRoot regression checks.
objs "$TEST_OBJ" -O0 -fPIC $COVERAGE_FLAGS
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
tbuild test_gaussMarkov $T/test_gaussMarkov.cpp
tbuild test_avsEigenMRP $T/test_avsEigenMRP.cpp
tbuild test_avsEigenSupport $T/test_avsEigenSupport.cpp
tbuild test_bilinearInterpolation $T/test_bilinearInterpolation.cpp
tbuild test_messageAge $T/test_messageAge.cpp
tbuild test_stateExtrapolation $T/test_stateExtrapolation.cpp
tbuild test_utcTime $T/test_utcTime.cpp
tbuild test_bskLogging $T/test_bskLogging.cpp
tbuild test_unitTestComparators $T/test_unitTestComparators.cpp $T/test_unitTestComparatorsHeader.cpp $T/test_unitTestComparators_c.c
# The plain-C regression programs (upstream registers each case with add_test: `<binary> <case>`).
cbuild() { # <name> <sources...>   (linked against the project objects, like upstream's ArchitectureUtilities)
  local name="$1"; shift
  $CC -std=gnu11 $INC -I$T -O1 $COVERAGE_FLAGS "$@" $TESTLIBS -lstdc++ -lpthread -lm -o "$TEST_OBJ/$name"
}
cbuild test_linearAlgebraSafety $T/test_linearAlgebraSafety.c
cbuild test_linearAlgebraRoots $T/test_linearAlgebraRoots.c
cbuild test_linearAlgebraFactorizations $T/test_linearAlgebraFactorizations.c
cbuild test_linearAlgebraArithmetic $T/test_linearAlgebraArithmetic.c
# Contracts links the C implementation on its own with malloc & co. renamed, so a heap dependency fails the link.
$CC -std=gnu11 $INC -I$T -O1 $COVERAGE_FLAGS -Dmalloc=bskForbiddenMalloc -Dcalloc=bskForbiddenCalloc \
  -Drealloc=bskForbiddenRealloc -Dfree=bskForbiddenFree -Daligned_alloc=bskForbiddenAlignedAlloc \
  $T/test_linearAlgebraContracts.c $S/architecture/utilities/linearAlgebra.c -lm -o "$TEST_OBJ/test_linearAlgebraContracts"
