#!/usr/bin/env bash
# Inside the build container: build the DC-1 system image from a synced LineageOS 24.0 tree (build/sync.sh).
#   build.sh full|lite [user|userdebug] [release config]
# What goes in: LineageOS 24.0 with its own lineage_gsi_arm64 (Apache-2.0), our product (product/ → device/dc1/gsi),
# the DC-1 layer vendor/dc1 from the s10/dc1-lineage-gsi fork (Apache-2.0) at a pinned commit plus our delta
# (build/delta.sh), the fork's own framework patches, and our patches (patches/). Nothing from TrebleDroid or other
# unlicensed GSI patch sets.
# user (the release type): adb authorization on, and the signing inputs (target_files.zip + otatools.zip) for
# build/sign.sh. userdebug: adb open from first boot, test keys: for emulator/DSU testing only, never for a tablet.
# Output: /work/out/<product>-<type>-<UTC>/ with system.img (test keys), sha256sums.txt, build-info.txt, unsigned/.
# Paths: /src = this repository (read-only), /work/tree = the LineageOS tree, /work/fork = the fork checkout.
set -euo pipefail
FLAVOR=${1:?usage: build.sh full|lite [user|userdebug] [release]}
VARIANT=${2:-user}
case $FLAVOR in full) PRODUCT=lineage_dc1_gsi ;; lite) PRODUCT=lineage_dc1_gsi_lite ;;
  *) echo "flavor must be full or lite" >&2; exit 2 ;; esac
case $VARIANT in
  userdebug) export WITH_ADB_INSECURE=true DC1_DEBUG=1 ;;
  user) unset WITH_ADB_INSECURE; export DC1_DEBUG=0 ;;
  *) echo "type must be user or userdebug" >&2; exit 2 ;;
esac
SRC=/src T=/work/tree FORK=/work/fork
# The DC-1 fork commit this release builds vendor/dc1 from (s10/dc1-lineage-gsi main, 2026-11).
FORK_URL=${DC1_FORK_URL:-https://github.com/s10/dc1-lineage-gsi.git}
FORK_REV=${DC1_FORK_REV:-e4fa931188e5d2308de18dd0a5004644b7d6b1c0}
export HOME=/work/home CCACHE_DIR=/work/home/ccache USE_CCACHE=1 CCACHE_EXEC=/usr/bin/ccache CCACHE_COMPRESS=1 LC_ALL=C
# gsi-trim.xml leaves out projects that modules this target does not build still name (cuttlefish, the car emulator):
# tolerate those; a module that is built and lacks one still fails.
export ALLOW_MISSING_DEPENDENCIES=true
export GIT_AUTHOR_NAME="dc1 build" GIT_AUTHOR_EMAIL=nobody@localhost.invalid
export GIT_COMMITTER_NAME="dc1 build" GIT_COMMITTER_EMAIL=nobody@localhost.invalid
mkdir -p "$HOME" /work/out
[ -d "$T/.repo" ] || { echo "no synced tree at $T: run build/dc1.sh sync first" >&2; exit 1; }
ccache -M "${DC1_CCACHE_SIZE:-100G}" >/dev/null
cd "$T"

# Every project back to a clean base before patching, so re-runs start from the same state: the manifest's revisions,
# or with DC1_PINS (manifests/*.txt: "<path> <commit> <name>" per line) exactly those commits (fetched if missing).
if [ -n "${DC1_PINS:-}" ]; then
  echo ">> resetting $T to the pinned revisions in $DC1_PINS"
  grep -v '^#' "$DC1_PINS" | while read -r path rev _; do
    [ -d "$path" ] || { echo "build.sh: pinned project $path is not in the tree" >&2; exit 1; }
    g() { git -C "$path" "$@"; }
    g am --abort 2>/dev/null || true
    g cat-file -e "$rev^{commit}" 2>/dev/null || g fetch -q --depth=1 "$(g remote | head -1)" "$rev"
    g checkout -q --detach "$rev" && g reset -q --hard && g clean -qfd
  done
else
  echo ">> resetting $T to the manifest revisions"
  repo sync -l -q --force-remove-dirty
  repo forall -c 'git am --abort 2>/dev/null; git checkout -q --detach HEAD 2>/dev/null; git reset -q --hard "m/lineage-24.0" 2>/dev/null || true; git clean -qfd' >/dev/null 2>&1
fi

# patches/<project dir>/NNNN-*.patch: the directory names a tree path the way LineageOS/TrebleDroid patch sets do
# (platform_frameworks_base → frameworks/base). git am, else `patch` with fuzz, as upstream apply-patches scripts do.
project_of() {
  local t
  t=$(tr _ / <<<"$1" | sed -e 's;platform/;;g')
  case $t in build) t=build/make ;; esac
  echo "$t"
}
apply_one() { # project patch
  if git -C "$1" apply --check "$2" 2>/dev/null; then git -C "$1" am -q "$2"
  elif (cd "$1" && patch -f -p1 --no-backup-if-mismatch --dry-run <"$2" >/dev/null 2>&1); then
    git -C "$1" am -q "$2" 2>/dev/null || true
    (cd "$1" && patch -s -f -p1 --no-backup-if-mismatch <"$2") && git -C "$1" add -A && git -C "$1" am -q --continue
  else echo "build.sh: $2 does not apply to $1" >&2; return 1; fi
}
n=0
for dir in "$SRC"/patches/*/; do
  compgen -G "$dir*.patch" >/dev/null || continue
  proj=$(project_of "$(basename "$dir")")
  [ -d "$proj" ] || { echo "build.sh: $(basename "$dir") → $proj: not in the tree" >&2; exit 1; }
  for p in "$dir"*.patch; do apply_one "$proj" "$p"; n=$((n + 1)); done
done
echo ">> applied $n patches"

echo ">> vendor/dc1: $FORK_URL @ $FORK_REV + build/delta.sh"
[ -d "$FORK/.git" ] || git clone -q "$FORK_URL" "$FORK"
git -C "$FORK" fetch -q origin
git -C "$FORK" cat-file -e "$FORK_REV^{commit}" || { echo "build.sh: fork commit $FORK_REV not found" >&2; exit 1; }
rm -rf vendor/dc1 && git init -q vendor/dc1 && git -C vendor/dc1 fetch -q "$FORK" "$FORK_REV" \
  && git -C vendor/dc1 checkout -q -b dc1 FETCH_HEAD
bash "$SRC/build/delta.sh" "$T/vendor/dc1"
for PX in vendor/dc1/patches/*__*.patch; do # the fork's own DC-1 patches to other projects
  [ -e "$PX" ] || continue
  P=$(basename "$PX")
  case $P in device_phh_treble__*) echo ">> $P not needed (no TrebleDroid; the product includes vendor/dc1 itself)"; continue ;; esac
  if grep -qxF "$P" "$SRC/patches/REPLACES-fork.txt"; then echo ">> $P skipped (replaced by patches/)"; continue; fi
  D=${P%%__*}; D=${D//_//}  # plain diffs (no mbox header): apply, then commit so the tree stays clean
  if ! git -C "$D" apply --whitespace=nowarn "$T/$PX" 2>/dev/null; then
    (cd "$D" && patch -s -f -p1 --no-backup-if-mismatch <"$T/$PX") || { echo "build.sh: $PX does not apply to $D" >&2; exit 1; }
  fi
  git -C "$D" add -A && git -C "$D" commit -qm "dc1: ${P%.patch}"
  echo ">> $P applied"
done

echo ">> product: device/dc1/gsi"
rm -rf device/dc1/gsi && mkdir -p device/dc1/gsi && cp "$SRC"/product/*.mk device/dc1/gsi/
# Release builds: no debug SELinux policy in system_ext. gsi_system_ext.mk sets it for Google's compliance GSIs, and
# sign_target_files_apks refuses to sign a build that has it ("debug sepolicy shouldn't be included").
if [ "$VARIANT" = user ]; then
  G=device/generic/common/gsi_system_ext.mk
  grep -qx 'PRODUCT_INSTALL_DEBUG_POLICY_TO_SYSTEM_EXT := true' "$G" \
    || { echo "build.sh: $G changed upstream; review the debug-policy removal" >&2; exit 1; }
  sed -i '/^PRODUCT_INSTALL_DEBUG_POLICY_TO_SYSTEM_EXT := true$/d; /^PRODUCT_PACKAGES += system_ext_userdebug_plat_sepolicy\.cil$/d' "$G"
  git -C device/generic/common commit -qam "dc1: release build, no debug sepolicy in system_ext"
fi

# DC1_SOONG_GB: a memory limit for soong_build's Go heap, so it collects harder below a container cap (set it about 6 GB below).
if [ -n "${DC1_SOONG_GB:-}" ]; then
  SB=build/soong/cmd/soong_build/main.go
  sed -i '0,/^import (/s//import (\n\t"runtime\/debug"/' "$SB"
  sed -i "0,/^\tflag.Parse()\$/s//\tflag.Parse()\n\tdebug.SetMemoryLimit(${DC1_SOONG_GB} << 30) \/\/ soong memlimit/" "$SB"
  grep -q "soong memlimit" "$SB" || { echo "build.sh: soong memory limit patch failed" >&2; exit 1; }
fi

REL=${3:-$(ls build/release/release_configs/ | sed -n 's/^\([a-z][a-z][0-9][a-z]\)\.textproto$/\1/p' | sort | tail -1)}
set +u; source build/envsetup.sh >/dev/null
lunch "$PRODUCT" "$REL" "$VARIANT"
set -u
echo ">> building $PRODUCT $REL $VARIANT with ${DC1_JOBS:-$(nproc)} jobs"
TARGETS=systemimage
[ "$VARIANT" = user ] && TARGETS="systemimage target-files-package otatools-package"
m -j"${DC1_JOBS:-$(nproc)}" $TARGETS
DEST=/work/out/$PRODUCT-$VARIANT-$(date -u +%Y%m%dT%H%MZ)
mkdir -p "$DEST"
cp "$ANDROID_PRODUCT_OUT/system.img" "$DEST/"
( cd "$DEST" && sha256sum system.img >sha256sums.txt )
if [ "$VARIANT" = user ]; then
  mkdir -p "$DEST/unsigned"
  TF=$(ls -t "$ANDROID_PRODUCT_OUT"/obj/PACKAGING/target_files_intermediates/*-target_files*.zip 2>/dev/null | head -1 || true)
  [ -n "$TF" ] || { echo "build.sh: no target_files zip found" >&2; exit 1; }
  cp "$TF" "$DEST/unsigned/target_files.zip"
  OTA=$(ls -t "$ANDROID_PRODUCT_OUT"/otatools.zip out/host/linux-x86/otatools.zip \
    out/host/linux-x86/obj/ETC/otatools-package*_intermediates/otatools-package* 2>/dev/null | head -1 || true)
  [ -n "$OTA" ] || { echo "build.sh: no otatools package found" >&2; exit 1; }
  cp "$OTA" "$DEST/unsigned/otatools.zip"
fi
{
  for p in ro.build.version.security_patch ro.lineage.version ro.build.version.sdk; do
    grep -h "^$p=" "$ANDROID_PRODUCT_OUT/system/build.prop" 2>/dev/null | head -1 || true
  done
  echo "lineage-24.0 $PRODUCT $REL $VARIANT fork=$FORK_REV patches=$n src=$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo unknown)"
} >"$DEST/build-info.txt"
echo ">> done: $DEST"; cat "$DEST/build-info.txt"
