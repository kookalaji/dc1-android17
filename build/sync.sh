#!/usr/bin/env bash
# Inside the build container: fetch LineageOS 24.0 (shallow) into /work/tree, trimmed by local_manifests/gsi-trim.xml
# (chip-vendor and device projects a generic system image never builds: the DC-1's HALs come from its own vendor
# partition). Re-running refreshes the tree. ~150 GB of source; the build adds ~200 GB under out/ plus ccache.
set -euo pipefail
export HOME=/work/home
mkdir -p "$HOME" /work/tree
cd /work/tree
git config --global user.name >/dev/null || git config --global user.name "dc1 build"
git config --global user.email >/dev/null || git config --global user.email nobody@localhost.invalid
git config --global color.ui false
repo init -q -u https://github.com/LineageOS/android.git -b lineage-24.0 --git-lfs --depth=1
mkdir -p .repo/local_manifests
install -m 644 /src/build/local_manifests/gsi-trim.xml .repo/local_manifests/gsi-trim.xml
repo sync -c --no-tags --no-clone-bundle --optimized-fetch
echo ">> synced: $(du -sh . | cut -f1), manifest $(git -C .repo/manifests rev-parse --short HEAD)"
