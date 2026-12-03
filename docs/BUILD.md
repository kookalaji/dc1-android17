# Building it yourself

Everything runs in a container (`build/Containerfile`, Ubuntu 24.04 pinned by digest) on a Linux x86_64 host with
Podman or Docker.

You need roughly: 400 GB free disk (source ~150 GB, `out/` ~200 GB, ccache), 64 GB RAM (or a smaller memory cap and
fewer jobs), and a few hours for the first build. Later builds of the same tree are much faster with ccache.

## Steps

```
git clone https://github.com/kookalaji/dc1-android17 && cd dc1-android17
build/dc1.sh sync                 # LineageOS 24.0 → work/tree (trimmed by build/local_manifests/gsi-trim.xml)
build/dc1.sh build lite user      # or: build full user
```

The result is in `work/out/<product>-user-<UTC time>/`: `system.img` (still signed with the AOSP test keys) plus
`unsigned/target_files.zip` and `unsigned/otatools.zip`, the inputs for signing.

To rebuild a release at exactly its LineageOS revisions, pass its pin list (`manifests/`):

```
DC1_PINS=/src/manifests/lineage-24.0-20261127.txt build/dc1.sh build lite user
```

Options (environment): `DC1_WORK` (work directory, default `./work`), `DC1_JOBS`, `DC1_MEMORY` (container memory limit,
e.g. `50g`), `NINJA_HIGHMEM_NUM_JOBS` (default 2), `SOONG_NINJA` (default `ninja`) and `DC1_SOONG_GB` (a memory limit in GB for
Soong's own analysis step; set it about 6 GB below `DC1_MEMORY`). Android's high-memory build steps size themselves from
the host's RAM, not the container's limit; the defaults kept a 64 GB host under a 50 GB cap, and a 38 GB cap with
`DC1_JOBS=6`, `NINJA_HIGHMEM_NUM_JOBS=1` and `DC1_SOONG_GB=32` also worked.

`build full userdebug` / `build lite userdebug` make a debug build (adb open from first boot, test keys): for an
emulator or a DSU test only, never for a tablet's system partition.

## What the build does

`build/build.sh`, inside the container:

1. Resets every project to the manifest (or pinned) revision.
2. Applies `patches/<project>/*.patch` (the directory names the project, e.g. `platform_frameworks_base` →
   `frameworks/base`).
3. Puts the DC-1 layer at `vendor/dc1`: [s10/dc1-lineage-gsi](https://github.com/s10/dc1-lineage-gsi) at the pinned
   commit (`DC1_FORK_REV`), plus `build/delta.sh` (top button default, bundled F-Droid / CIFS Documents Provider /
   KernelSU manager pinned by sha256, the KernelSU manager install service, SELinux fixes, NTP and connectivity-check
   overlays). Then the fork's own patches to other projects, except the ones `patches/REPLACES-fork.txt` lists and the
   TrebleDroid one this build doesn't need.
4. Installs `product/` as `device/dc1/gsi`; for `user` builds, removes the debug SELinux policy Google's GSI config
   adds to `system_ext`.
5. `lunch lineage_dc1_gsi[_lite] <release> <type>` and builds the system image (plus target files and otatools for
   `user`).

## Signing

Make your own keys once, on a RAM disk, and keep them safe (a new key set means wiping every tablet that runs your
builds):

```
build/make-signing-keys.sh /path/to/ramdisk/keys
```

Sign a `user` build (the container has no network and mounts the keys read-only):

```
build/dc1.sh sign work/out/lineage_dc1_gsi_lite-user-<UTC> /path/to/keys [trusted-otatools.zip]
```

Output: `signed/system.img` and `signed/ota.zip` (a system-only A/B OTA), with `sha256sums.txt`. Before writing them,
`build/sign.sh` checks that framework-res carries your platform certificate, that SELinux `mac_permissions` names no
AOSP test certificate, that the OTA's payload rebuilds exactly the signed `system.img`, and that none of your private
keys appear in the outputs in plain form.

The signing tools (`otatools.zip`) run while your keys are loaded. The build's own `otatools.zip` works, but it comes
from the same tree that ran all the build code. For images you publish, build `otatools-package` from a separate,
unpatched LineageOS 24.0 checkout at the same revisions (`manifests/`), and pass that zip as the third argument. Our
releases are signed that way.

## Releases

The release files are attached to a draft GitHub release, then `.github/workflows/attest-release.yml` (run by hand
with the release tag) checks every file against the release's `SHA256SUMS` and creates a GitHub artifact attestation
for each one. Verify a download with `gh attestation verify <file> --repo kookalaji/dc1-android17`.
