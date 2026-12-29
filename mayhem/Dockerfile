# syntax=docker/dockerfile:1.7
#
# Commit-image Dockerfile (SMALL form, PREFERRED) — builds ON TOP of the org C/C++ base
# image (ghcr.io/savantenvs/base). The base already provides debian + clang/llvm +
# libFuzzer/afl++ + the identities + the build-contract ENV, so this only adds the
# per-commit build (built on top of the prebuilt base, rather than building the toolchain in-image).
#
# Build (from the repo root):
#   DOCKER_BUILDKIT=1 docker build -f mayhem/Dockerfile \
#       --build-arg COMMIT=$(git rev-parse HEAD) \
#       [--build-arg SOURCE_DATE_EPOCH=$(date +%s)] \
#       -t mytag .

# The org base, pinned to a fixed DATE-tagged base (YYYYMMDD; shared by all integrations
# minted against it). Use the current dated tag; pin by digest in production: ...base@sha256:<digest>.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
# SOURCE_DATE_EPOCH stays an ARG (available to build.sh); do NOT bake it as an ENV — an
# empty value breaks clang ("must be a non-negative decimal integer") both here and for
# any in-image rebuild. build.sh unsets it when empty.
ARG SOURCE_DATE_EPOCH

# Sanitizer override: the base exports SANITIZER_FLAGS (ASan+UBSan, halting) as the default.
# To change it for a build (e.g. ASan-only, or add MSan): --build-arg SANITIZER_FLAGS="...".
# Declare it WITHOUT a default (no '='): an undefaulted ARG lets the base ENV flow through to
# build.sh when not passed, and an explicit --build-arg overrides it. (An empty default — `=` —
# would instead shadow the base ENV and silently wipe the sanitizers.)
ARG SANITIZER_FLAGS
# Coverage (optional, off by default): instrument the TEST build to measure how much of the project
# the suite exercises — --build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping".
# Empty by default (no effect on the normal oracle build); build.sh appends it to the test build only.
ARG COVERAGE_FLAGS=
# Build parallelism (optional). build.sh falls back to nproc when unset: --build-arg MAYHEM_JOBS=8
ARG MAYHEM_JOBS=

# If mayhem/build.sh needs EXTRA apt packages, install them as root before the build
# (re-pin to SOURCE_DATE_EPOCH first for reproducibility — repro-sources-list.sh ships
# in the base):
#   USER root
#   RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
#       apt-get update && apt-get install -yq --no-install-recommends <pkgs> \
#    && rm -rf /var/lib/apt/lists/*
#   USER mayhem
USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends libeigen3-dev libgtest-dev \
 && rm -rf /var/lib/apt/lists/*
# CSPICE (NAIF toolkit N0067, the version Basilisk's conan recipe pins) is fuzzed itself through its kernel
# loader, so it is cached as pinned source; build.sh builds it with the fuzz flags (SPEC §6.2 item 19).
ARG CSPICE_SHA256=60a95b51a6472f1afe7e40d77ebdee43c12bb5b8823676ccc74692ddfede06ce
RUN d=/opt/toolchains/deps/cspice-67 && mkdir -p "$d/src" \
 && curl -fsSL -o /tmp/cspice.tar.Z \
      https://naif.jpl.nasa.gov/pub/naif/toolkit/C/PC_Linux_GCC_64bit/packages/cspice.tar.Z \
 && echo "${CSPICE_SHA256}  /tmp/cspice.tar.Z" | sha256sum -c - \
 && gzip -dc /tmp/cspice.tar.Z | tar -xf - --strip-components=1 -C "$d/src" \
 && rm -f /tmp/cspice.tar.Z && chmod -R a+rX "$d"
# MuJoCo (version from libs/mujoco/version.txt) is fuzzed itself through its model loader. Basilisk's conan
# recipe uses the prebuilt shared library; a shared object cannot be cached (§6.2 item 19), so the pinned source
# and the pinned tarballs of its seven FetchContent dependencies are cached instead, and build.sh builds it from
# them with the fuzz flags, pointing CMake's FETCHCONTENT_SOURCE_DIR_<NAME> at the unpacked dependencies.
ARG MUJOCO_VER=3.17.0
ARG MUJOCO_SHA256=cc96b572d9b8cc257ea963546f39b91a93166f10a3d25839e841e922b84b3905
RUN d=/opt/toolchains/deps/mujoco-${MUJOCO_VER} && mkdir -p "$d/src" "$d/cache" \
 && curl -fsSL -o /tmp/mujoco.tgz https://github.com/google-deepmind/mujoco/archive/refs/tags/${MUJOCO_VER}.tar.gz \
 && echo "${MUJOCO_SHA256}  /tmp/mujoco.tgz" | sha256sum -c - \
 && tar -xzf /tmp/mujoco.tgz --strip-components=1 -C "$d/src" && rm -f /tmp/mujoco.tgz \
 && for e in \
      "ccd danfis/libccd 7931e764a19ef6b21b443376c699bbc9c6d4fba8 479994a86d32e2effcaad64204142000ee6b6b291fd1859ac6710aee8d00a482" \
      "qhull qhull/qhull d1c2fc0caa5f644f3a0f220290d4a868c68ed4f6 421177cc21a7dcb4c1bbc51f65bc16f21d1f157814116bb5c341d694e23d154d" \
      "tinyxml2 leethomason/tinyxml2 e6caeae85799003f4ca74ff26ee16a789bc2af48 ab1a6700074ab4d468e46535545bb33aa4a74d794ab514fac64cc297fc7a2545" \
      "tinyobjloader tinyobjloader/tinyobjloader 2945a967c5303b2c8c14174117c45f3302591150 988cc315f69c9319499fcb20e4feb54e058ea99d1b69d18e9a05984ce884f49c" \
      "miniz richgel999/miniz 77d0dce8627735138c51770d1799a1ef48f2117d baa14349e7c5efb4a493a03af7d2f29d0ef45d87d488567fe5360edb33f8b7ba" \
      "lodepng lvandeve/lodepng 22561883dd63fd1850f18e1f6adac321e4f609b0 f18bb3b6fb7e0cf8500fd84a46d9047b609a346be2e21609d20893d547182830" \
      "marchingcubecpp aparis69/MarchingCubeCpp f03a1b3ec29b1d7d865691ca8aea4f1eb2c2873d 227c10b2cffe886454b92a0e9ef9f0c9e8e001d00ea156cc37c8fc43055c9ca6"; do \
      set -- $e; \
      curl -fsSL -o "$d/cache/$1-$3.tar.gz" "https://github.com/$2/archive/$3.tar.gz" \
      && echo "$4  $d/cache/$1-$3.tar.gz" | sha256sum -c - || exit 1; \
    done \
 && for t in "$d"/cache/*.tar.gz; do n=$(basename "$t"); n=${n%%-*}; mkdir -p "$d/deps/$n" \
      && tar -xzf "$t" --strip-components=1 -C "$d/deps/$n"; done \
 && chmod -R a+rX "$d"
USER mayhem

# Anything the upstream build would download, or a library apt lacks or ships at the wrong version, is
# built once from pinned source into a static prefix under /opt/toolchains/deps/<name>-<version>/
# (root-owned, world-readable, no .so); build.sh just points at it, e.g. via PKG_CONFIG_PATH
# (SPEC §6.2 item 19). The source stays in $d/src and the build runs out of tree with -gdwarf-3, so
# backtraces show /opt/toolchains/deps/... paths and the harness binary stays DWARF <= 3. Example:
#   USER root
#   ARG JANSSON_VER=2.14.1
#   ARG JANSSON_SHA256=<sha256 of the tarball>
#   RUN d=/opt/toolchains/deps/jansson-${JANSSON_VER} && mkdir -p "$d/src" /tmp/dep-build \
#    && curl -fsSL -o /tmp/dep.tgz \
#         https://github.com/akheron/jansson/releases/download/v${JANSSON_VER}/jansson-${JANSSON_VER}.tar.gz \
#    && echo "${JANSSON_SHA256}  /tmp/dep.tgz" | sha256sum -c - \
#    && tar -xzf /tmp/dep.tgz --strip-components=1 -C "$d/src" && cd /tmp/dep-build \
#    && "$d/src/configure" --prefix="$d" --disable-shared --enable-static CFLAGS="-O2 -g -gdwarf-3" \
#    && make -j"$(nproc)" install \
#    && cd / && rm -rf /tmp/dep-build /tmp/dep.tgz && chmod -R a+rX "$d"
#   USER mayhem

# Source enters from the build CONTEXT (the CI checkout): the FULL repo (incl. .git
# history) is copied to /mayhem as `mayhem`; build.sh builds in place.
USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

# Anything a Dockerfile step materializes into the tree (downloaded fixtures, generated headers,
# vendored deps) MUST be committed or (re)created by build.sh: rlenv's patch grader runs
# `git clean -ffdX` before every graded build, so a gitignored, untracked file is gone by then and
# every honest patch scores zero (SPEC §6.2 item 16; verify-repo.sh checks it).
#
# OPTIONAL compile-cache pre-fill (SPEC §6.2 item 18). Bases minted with /opt/mayhem/ccache/prefill
# run the build under rlenv's pinned ccache, so the patch grader's first (otherwise cold) rebuild is
# warm — this is what keeps large C/C++ targets inside the build time limit. Older bases fall back to
# the plain build; a missing or stale pre-fill only costs a cold cache. Never enable ccache in
# build.sh or via ENV/PATH, and keep the compiler resolving by name (CC=clang) or nothing is cached.
RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

# Run the project's functional tests at build time IF the repo ships them (mayhem/test.sh is
# optional — omit it only when the repo has no tests meaningful for RL). A failing suite fails the
# image build, so the commit image is guaranteed to build AND pass its own tests.
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
