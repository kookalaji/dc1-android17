# Flashing the DC-1

This wipes the tablet. Read it all the way through before you start.

Older DC-1 GSI guides get several things wrong on this hardware (DSU on a locked bootloader, confirming the unlock on
screen, disabling verification from fastbootd, fastbootd's slot, marking the slot). The steps below are what works.

## What you need

- A computer running **Linux** with `adb`, `fastboot` (Android platform-tools), `xz` and Python 3. macOS fastboot can't
  talk to the DC-1's bootloader (pipe errors, with or without a hub). Windows hasn't been tried.
- A USB-C data cable. For adb, set the tablet's USB mode to **File transfer**.
- From the release: the system image you picked (`dc1-a17-lite-<date>-system.img.xz` or
  `dc1-a17-full-<date>-system.img.xz`), `boot-ksu.img` or `boot-plain.img`, `vbmeta-disabled.img` and `SHA256SUMS`.
  Check them: `sha256sum -c --ignore-missing SHA256SUMS`.
- Everything on the tablet backed up. **Unlocking erases every user on it.**

## 1. Write down your stock version

On the stock system, with USB debugging on (Settings → About tablet → tap Build number seven times, then Settings →
System → Developer options → USB debugging):

```
adb shell getprop ro.mediatek.version.release    # e.g. 0.9.9.58.prod.2-1407: picks the stock update to download
adb shell getprop ro.boot.vbmeta.digest          # proves your stock copy matches what's on the tablet
adb shell getprop ro.boot.slot_suffix
```

These can't be read after the flash.

## 2. Keep a way back

1. Download the stock update matching your version from the community collection at
   https://huggingface.co/datasets/anincrediblyshortname/daylight-dc-1-images (for example
   `otas/ota-0.9.9.58-prod.2-1407.zip`), and check its sha256 against the dataset.
2. Unpack it with `payload-dumper-go`. You get `boot`, `vbmeta`, `system`, `vendor`, `product` and more.
3. Check it's the same as your tablet: `avbtool calculate_vbmeta_digest --image vbmeta.img` (avbtool is in AOSP's
   `external/avb`) must print the `ro.boot.vbmeta.digest` from step 1.

**Don't unlock until it does.** With these files you can always go back (see the end of this guide).

## 3. Unlock the bootloader (erases everything)

Settings → System → Developer options: turn on **OEM unlocking** (and USB debugging, if it's off). Then:

```
adb reboot bootloader
fastboot flashing get_unlock_ability      # must say unlocking is allowed (unlock_ability: true / 1)
time fastboot flashing unlock             # press volume up right away
```

**The bootloader draws nothing on the screen**, so there's no prompt to read: press volume up as soon as you run the
unlock command. If the command takes about 5 seconds and fails, it wasn't accepted: run it again. If it returns in
under a second, you're unlocked.

Unlocking can switch the active slot. Check which one you're on and use it from here on (here: `a`):

```
fastboot reboot bootloader
fastboot getvar current-slot
```

## 4. Turn off verified boot (from the bootloader)

The bootloader refuses `fastboot --disable-verity --disable-verification` on this tablet, and fastbootd has no vbmeta
partition. Flash the release's `vbmeta-disabled.img` (an empty vbmeta with verification off) to both slots, **from the
bootloader**:

```
fastboot flash vbmeta_a vbmeta-disabled.img
fastboot flash vbmeta_b vbmeta-disabled.img
```

You can make the same file yourself and compare: `avbtool make_vbmeta_image --flags 3 --padding_size 4096 --output
vbmeta-disabled.img`.

## 5. Flash the kernel (optional, from the bootloader)

Pick `boot-ksu.img` (with root) or `boot-plain.img` (without), for the slot from step 3:

```
fastboot flash boot_a boot-ksu.img
```

Skip this step to keep Daylight's stock kernel.

## 6. Flash the system image (from fastbootd)

The system partition is flashed from fastbootd, not the bootloader:

```
fastboot reboot fastboot
fastboot getvar current-slot
```

**fastbootd may come up on the other slot.** If it doesn't show the slot from step 3, set it inside fastbootd and check
again:

```
fastboot set_active a
fastboot reboot fastboot
fastboot getvar current-slot
```

Then:

```
xz -dk dc1-a17-lite-<date>-system.img.xz
fastboot flash system dc1-a17-lite-<date>-system.img
```

(For Full, use the `full` file.)

## 7. Wipe (from the bootloader) and boot

```
fastboot reboot bootloader
fastboot -w
fastboot reboot
```

The first boot takes a few minutes. **Set a PIN during setup**: the bootloader can't be relocked, so the PIN is what
protects your data.

The system marks its boot slot successful by itself once it has started. (Android 16 builds for the DC-1 didn't, and
fell back to stock after a few boots.) If your tablet ever falls back to the other slot on its own, please open an
issue.

## Root

With `boot-ksu.img`, open the KernelSU app to grant root to the apps you choose. Nothing has root until you grant it,
adb included. Root survives system updates because it lives in the boot image.

## Updating

Download the new release, check it, and flash only what changed, **without wiping**:

- New system image: step 6 only (fastbootd, check the slot, flash `system`), then `fastboot reboot`.
- New kernel: step 5 only, then `fastboot reboot`.

Your data stays. Never flash an older system image over newer data, and keep using images signed with the same key
(ours): a different key needs a wipe.

## Going back to stock

From the files you saved in step 2:

1. From fastbootd (`fastboot reboot fastboot`, check the slot as in step 6): `fastboot flash system system.img`.
2. From the bootloader (`fastboot reboot bootloader`): `fastboot flash boot_a boot.img` (your slot),
   `fastboot flash vbmeta_a vbmeta.img`, `fastboot flash vbmeta_b vbmeta.img`.
3. `fastboot -w`, then `fastboot reboot`.

**Don't run `fastboot flashing lock`** unless every partition is back to unmodified stock. Locking with anything
modified can leave the tablet unable to boot.
