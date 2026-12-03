#!/usr/bin/env bash
# Host side: build the container image and run one step in it. Linux x86_64, Podman or Docker.
#   build/dc1.sh sync                         fetch LineageOS 24.0 into $DC1_WORK/tree
#   build/dc1.sh build full|lite [user|userdebug]   build a system image → $DC1_WORK/out/<product>-<type>-<UTC>/
#   build/dc1.sh sign <out dir> <keys dir> [otatools.zip]   sign a user build with your keys (no network)
# DC1_WORK (default ./work) holds the tree, ccache and outputs: plan for ~400 GB free. Memory: 64 GB recommended; cap
# with DC1_MEMORY (container limit, e.g. 50g) and DC1_JOBS. Soong's high-memory steps (R8, kotlinc, metalava) size
# themselves from the host's RAM, not the container's limit: on a 64 GB host, NINJA_HIGHMEM_NUM_JOBS=2 and
# SOONG_NINJA=ninja kept a 50 GB limit from being hit.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mkdir -p "${DC1_WORK:-$HERE/work}" && cd "${DC1_WORK:-$HERE/work}" && pwd)
ENGINE=${DC1_ENGINE:-$(command -v podman || command -v docker)}
IMAGE=localhost/dc1-build
STEP=${1:?usage: dc1.sh sync | build full|lite [user|userdebug] | sign <out dir> <keys dir> [otatools.zip]}
shift
"$ENGINE" build -q -t "$IMAGE" "$HERE/build" >/dev/null
U=(); [ "$(basename "$ENGINE")" = podman ] && U=(--userns=keep-id --security-opt label=disable) || U=(--user "$(id -u):$(id -g)")
LIM=(); [ -n "${DC1_MEMORY:-}" ] && LIM=(--memory="$DC1_MEMORY")
ENV=(-e DC1_JOBS="${DC1_JOBS:-$(nproc)}" -e NINJA_HIGHMEM_NUM_JOBS="${NINJA_HIGHMEM_NUM_JOBS:-2}" -e SOONG_NINJA="${SOONG_NINJA:-ninja}")
[ -n "${DC1_PINS:-}" ] && ENV+=(-e DC1_PINS="$DC1_PINS")
[ -n "${DC1_SOONG_GB:-}" ] && ENV+=(-e DC1_SOONG_GB="$DC1_SOONG_GB")
case $STEP in
  sync)
    exec "$ENGINE" run --rm "${U[@]}" -v "$WORK:/work" -v "$HERE:/src:ro" "$IMAGE" bash /src/build/sync.sh ;;
  build)
    exec "$ENGINE" run --rm "${U[@]}" "${LIM[@]}" "${ENV[@]}" -v "$WORK:/work" -v "$HERE:/src:ro" "$IMAGE" \
      bash /src/build/build.sh "$@" ;;
  sign)
    OUT=$(cd "${1:?out dir}" && pwd) KEYS=$(cd "${2:?keys dir}" && pwd) OTA=${3:-$OUT/unsigned/otatools.zip}
    [ -f "$OUT/unsigned/target_files.zip" ] || { echo "$OUT/unsigned/target_files.zip missing (user builds only)" >&2; exit 1; }
    mkdir -p "$OUT/signed"
    # No network, inputs read-only, keys read-only; signed output in its own directory.
    exec "$ENGINE" run --rm --network=none "${U[@]}" -v "$OUT/unsigned/target_files.zip:/in/target_files.zip:ro" \
      -v "$(cd "$(dirname "$OTA")" && pwd)/$(basename "$OTA"):/in/otatools.zip:ro" -v "$KEYS:/keys:ro" \
      -v "$HERE/build/testcerts:/opt/aosp-testcerts:ro" \
      -v "$OUT/signed:/out" -v "$HERE:/src:ro" "$IMAGE" bash /src/build/sign.sh ;;
  *) echo "unknown step $STEP" >&2; exit 2 ;;
esac
