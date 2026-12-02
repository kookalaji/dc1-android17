# kookalaji Android 17 for the Daylight DC-1

Unofficial LineageOS 24.0 (Android 17) for the Daylight DC-1 tablet. It's a GSI (a generic system image): it replaces
only the system partition, so Daylight's vendor drivers and firmware stay on the tablet as they are. It's built from
source, signed with our own release keys, and has no Google apps or services.

**This is a beta, maintained in spare time. Support is best effort.** Report problems as
[issues](../../issues); there's no other support channel. It is not an official LineageOS build and isn't affiliated
with LineageOS or Daylight.

Releases are on the [releases page](../../releases). The matching kernel source and patches are in
[kookalaji/dc1-kernel](https://github.com/kookalaji/dc1-kernel).

## Which one to pick

| | Lite | Full |
|---|---|---|
| Product | `lineage_dc1_gsi_lite` | `lineage_dc1_gsi` |
| Apps | The basics, F-Droid, CIFS Documents Provider (network shares in the file picker), KernelSU manager | LineageOS's usual app set (browser, calendar, contacts, clock, gallery, music, recorder…) plus the same three |
| Removed | Phone/SMS/SIM apps, LineageOS's bundled user apps, demo apps, NFC/wallet, webcam mode | Nothing |
| Hardware-tested | **Yes** (see below) | **Partly**: booted as a temporary system (DSU), not yet flashed |

Pick **Lite** unless you want LineageOS's own apps. Lite is the one we use every day. Everything Lite lacks can be
installed from F-Droid.

The **kernel** is a separate download. You can keep the stock kernel and flash only the system image, but the stock
kernel is from January 2024 (5.10.198); ours is 5.10.275 with current security fixes. It comes two ways:

- `boot-ksu.img`: our kernel with KernelSU (root). The default. No app gets root until you grant it in the KernelSU
  manager, and that includes adb.
- `boot-plain.img`: the same kernel without root.

## What's verified on hardware

On a DC-1 (MT6789 vendor at stock firmware 0.9.9.58), with **Lite** and the **v1 kernel**:

- boots, display, touch, the pen (pressure, hover pointer), the amber front light, Wi-Fi, installing and running apps
- the update path: flashing a new system image over an older one keeps your data (no wipe)
- the boot slot is marked successful on its own (no manual step; the old Android 16 guides needed one)

On earlier builds of the same system and kernel line: Bluetooth, audio, sleep/wake, the accelerometer, the side and top
buttons, an install from stock (unlock, wipe, first boot) on two tablets, and SELinux enforcing with no denials from our
additions. All 302 of Daylight's stock vendor kernel modules match our kernel's interface (0 CRC mismatches).

Not verified yet:

- **Full: flashed to a slot.** The v1 image booted as a temporary system (DSU) with the v1 kernel: display, touch, pen,
  amber light, sound, sleep/wake and Wi-Fi passed a short hands-on check, with SELinux enforcing and no app crashes in
  the log. It's built and signed the same way as Lite, from the same tree; only the app set differs.
- Over-the-air updates (the index is empty, see below).
- Battery life over days of use.

## Install

Read the [flash guide](docs/FLASH.md) all the way through first. It wipes the tablet, needs a computer running Linux
(macOS fastboot can't talk to the DC-1's bootloader), and starts by saving a way back to stock.

**Updates are manual for now.** To update, flash the new system image the same way, skipping the wipe; your data
stays. The built-in Updater points at [kookalaji/dc1-updates](https://github.com/kookalaji/dc1-updates), which stays
empty until over-the-air updates have been tested.

## Checking what you downloaded

Every release has a `SHA256SUMS` file, and every file in the release has a GitHub artifact attestation made by this
repository's release workflow:

```
sha256sum -c SHA256SUMS
gh attestation verify dc1-a17-lite-<date>-system.img.xz --repo kookalaji/dc1-android17
```

The system image is signed with our release certificate, SHA-256
`0D:D9:0C:2E:54:18:53:70:90:A2:DA:88:3E:D0:D4:80:9B:74:CB:48:96:C9:6E:D1:8C:22:7C:27:AD:62:00:DB`.
The tablet only accepts system updates signed with it.

## Security, in short

- The system side has the current LineageOS security patches; the release notes give the level.
- **The vendor side is old.** Daylight's drivers, firmware and secure environment are at the March 2024 patch level and
  only Daylight can update them. The Wi-Fi firmware and video decoding have known bugs. Turn Wi-Fi off when you're not
  using it and avoid open networks.
- **The bootloader stays unlocked.** It has no way to accept our key, so it can't be relocked. Anyone holding the tablet
  can flash it. **Set a strong PIN**: your data is encrypted with it.
- Upstream Linux 5.10 reached end of life in December 2026. Google supports the Android 12 / 5.10 kernel branch until
  July 2027; fixes after that are backports we carry.

## What's different from stock LineageOS

- Signed with our own keys, not the public test keys. `user` build, adb off until you turn it on, and then it asks.
- Time from the NTP Pool (`2.android.pool.ntp.org`), falling back to `time.cloudflare.com`; the Wi-Fi connection check
  goes to `cp.cloudflare.com`. The only Google address left is Android's Certificate Transparency log list.
- The lock screen PIN pad shuffles its numbers.
- DC-1 hardware support from the community DC-1 layer: the amber front light (slider and quick-settings tile), the side
  and top buttons (Settings → System), bezel insets, grayscale defaults.
- A framework compatibility matrix for Android 12 vendors (Android 17 dropped it), so the DC-1's vendor passes Android's
  checks.
- The kernel: Google's Android 12 / 5.10 kernel plus security fixes that haven't reached that branch yet. Details in
  [kookalaji/dc1-kernel](https://github.com/kookalaji/dc1-kernel).

## What's in this repository

| Path | What |
|---|---|
| `docs/FLASH.md` | Install, update, going back to stock |
| `docs/BUILD.md` | Building and signing it yourself |
| `build/` | Container, sync, build, delta and signing scripts |
| `product/` | The two products (`lineage_dc1_gsi`, `lineage_dc1_gsi_lite`) |
| `patches/` | Our patches to LineageOS/AOSP projects |
| `manifests/` | The exact LineageOS revisions each release was built from |
| `.github/workflows/attest-release.yml` | Checks uploaded release files against `SHA256SUMS` and attests them |

The build uses only openly licensed code: LineageOS and AOSP, the DC-1 layer from
[s10/dc1-lineage-gsi](https://github.com/s10/dc1-lineage-gsi) (Apache-2.0), and our own work. See [NOTICE](NOTICE).

## License

Our scripts, product files and patches: [Apache-2.0](LICENSE). The images contain software under many licences
(Apache-2.0, GPL and others); each image carries its NOTICE files, and the sources for GPL components are linked from
every release.
