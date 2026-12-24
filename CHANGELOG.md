# Changelog

## Unreleased

- Build: `ALLOW_MISSING_DEPENDENCIES=true`. The trimmed manifest leaves out projects that modules this target never
  builds still name (cuttlefish, the car emulator), and without it the build stopped before compiling. Found by building
  v1 again from this repository: the result matched v1 apart from signatures and build dates.
- Build: optional `DC1_SOONG_GB`, a memory limit for Soong's analysis step, for hosts with a tighter container cap.
- Lite: keeps the Glimpse gallery. Without a gallery the wallpaper picker's "my photos" crashed.
- `manifests/lineage-24.0-20261221.txt` pins the December 2026 sync (LineageOS 24.0 as of 2026-12-21, 1,119 projects).
  To build from these pins: `DC1_PINS=/src/manifests/lineage-24.0-20261221.txt build/dc1.sh build lite user`. No image
  built from these pins is published as a release.

## v1 (beta) — first public release

System images built 2026-11-27, kernel built 2026-12-01.

- Android 17, LineageOS 24.0, security patch level **2026-11-01**. Two variants: Lite (`lineage_dc1_gsi_lite`) and Full
  (`lineage_dc1_gsi`). `user` builds signed with our release keys.
- Kernel **5.10.275-android12-9** (Google's `android12-5.10-lts` at its 5.10.275 merge) plus 44 patches: 39 security
  fixes picked from upstream 5.10.276, our NoisyTCP (CVE-2026-99288) arm64 memory-ordering backport, two BPF backports
  (CVE-2026-90392, CVE-2026-53076), our af_unix fix (CVE-2026-64109) and our usbnet guard against a host-controller
  overflow panic. Stock vendor modules load unchanged (KMI check: 302 modules, 0 mismatches). Shipped with KernelSU
  3.3.1 (`boot-ksu.img`) and without (`boot-plain.img`).
- Bundled: F-Droid 2.0.2, CIFS Documents Provider 2.4.0, KernelSU manager 3.3.1.
- Lock screen PIN layout shuffled by default.
- Time from the NTP Pool with Cloudflare as fallback; connectivity check on Cloudflare.
- Updates are manual (flash the next system image without wiping); the OTA index is empty for now.
- Full has been booted on a DC-1 as a temporary system (DSU) with the v1 kernel. It has not been flashed to a slot yet.
