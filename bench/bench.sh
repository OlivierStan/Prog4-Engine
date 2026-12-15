#!/usr/bin/env bash
# =============================================================================
# bench.sh - measures the build times for ONE Linux test (B, C or D) in ONE session.
#
# Run it from the engine folder (the folder that has CMakeLists.txt in it):
#   PC=laptop RESULTS=/mnt/c/GradWork/results bash bench/bench.sh C 1 20
#
#   argument 1 = which test: B, C or D
#   argument 2 = session number (1, 2, 3, ...)
#   argument 3 = how many measured builds per build type (default 20)
#   PC         = name of the computer (desktop or laptop), used in the folder name
#   RESULTS    = folder where the results are saved
#
# What it does:
#   1. Prepares a build folder and builds everything once (NOT timed).
#   2. Writes down all tool versions (versions.txt).
#   3. Times three kinds of builds, in random order:
#        clean       - the engine and game files are rebuilt from zero (SDL is not)
#        incremental - one game file changed (Pengo/Main.cpp)
#        header      - one engine header changed (Minigin/GameObject.h, used by ~30 files)
#      Each kind: 2 warm-up builds (not counted) + N timed builds, using hyperfine.
# =============================================================================
set -euo pipefail

TEST=${1:?"which test? B, C or D"}
SESSION=${2:?"which session number?"}
RUNS=${3:-20}
WARMUP=2
PC=${PC:?"set PC=desktop or PC=laptop"}
RESULTS=${RESULTS:?"set RESULTS to the results folder"}

case $TEST in B|C|D) ;; *) echo "test must be B, C or D"; exit 1 ;; esac

SRC=$(pwd)                                   # the engine source
BUILD="$SRC/build-$TEST"                     # this test's own build folder
OUT="$RESULTS/$PC/$TEST/session$SESSION"     # where this session's results go
BENCH_DIR=$(cd "$(dirname "$0")" && pwd)     # folder of this script

[ -f "$SRC/CMakeLists.txt" ] || { echo "run this from the engine folder"; exit 1; }
if [ -e "$OUT" ]; then echo "results already exist: $OUT (pick another session number)"; exit 1; fi
mkdir -p "$OUT"

# --- 1. Prepare: configure and build everything once (not timed) -------------
# Same tools in every Linux test: clang 20, lld (linker) and llvm-ar (library tool).
if [ ! -f "$BUILD/build.ninja" ]; then
  cmake -S "$SRC" -B "$BUILD" -G Ninja -DCMAKE_BUILD_TYPE=Debug \
        -DCMAKE_C_COMPILER=clang-20 -DCMAKE_CXX_COMPILER=clang++-20 \
        -DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=lld \
        -DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=lld \
        -DCMAKE_MODULE_LINKER_FLAGS=-fuse-ld=lld \
        -DCMAKE_AR=/usr/bin/llvm-ar-20 -DCMAKE_RANLIB=/usr/bin/llvm-ranlib-20 \
        -DFETCHCONTENT_UPDATES_DISCONNECTED=ON
fi
ninja -C "$BUILD"        # make sure everything is up to date before timing starts

# --- 2. Write down versions and settings --------------------------------------
{
  echo "test=$TEST pc=$PC session=$SESSION runs=$RUNS warmup=$WARMUP"
  echo "date: $(date -Iseconds)"
  echo "commit: $(git -c safe.directory='*' -C "$SRC" rev-parse HEAD)"
  echo "source folder: $SRC"
  echo "ninja parallel jobs (default): $(( $(nproc) + 2 ))"
  bash "$BENCH_DIR/print-versions.sh"
} > "$OUT/versions.txt"

# --- 3. Time the three build types, in random order --------------------------
OBJ="$BUILD/CMakeFiles"
for TYPE in $(printf "clean\nincremental\nheader\n" | shuf); do
  case $TYPE in
    clean)       PREP="cmake -E rm -rf $OBJ/MiniginLib.dir $OBJ/minigin.dir $OBJ/imgui.dir" ;;
    incremental) PREP="cmake -E touch $SRC/Pengo/Main.cpp" ;;
    header)      PREP="cmake -E touch $SRC/Minigin/GameObject.h" ;;
  esac
  echo "=== $TEST $TYPE ($RUNS runs) ==="
  # -N: run ninja directly, without a shell in between (a shell would add its own time)
  # --prepare: runs before EVERY build (also warm-ups) and is NOT timed
  hyperfine -N --warmup "$WARMUP" --runs "$RUNS" \
            --prepare "$PREP" \
            --command-name "$TEST-$TYPE" \
            --export-json "$OUT/$TYPE.json" \
            "ninja -C $BUILD"
  # ninja's own log: per file how long it took, so compile and link time can be split later
  cp "$BUILD/.ninja_log" "$OUT/$TYPE.ninja_log"
done

echo "Done. Results are in $OUT"
