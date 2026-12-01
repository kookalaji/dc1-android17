#!/usr/bin/env bash
# Our changes on top of the DC-1 fork (s10/dc1-lineage-gsi), applied inside the build container to the fork checkout
# given as $1 (the tree's vendor/dc1) and committed on its current branch.
#   - top button (short press) opens Saber: it can't hold the Notes role, so the fork's "notes" default would do nothing
#   - F-Droid client + CIFS Documents Provider bundled as presigned prebuilts (Google-free build; SMB shares in the
#     system file picker), and the KernelSU manager (root is built in: the release boot image carries KernelSU, and
#     this is the app that grants it per app). APKs are pinned by sha256, checked against F-Droid's index / the
#     KernelSU release's published digest when the pins were made. KernelSU's version must match the boot image's.
#     KernelSU's manager keeps its JNI libraries compressed (extracted at install), which soong's presigned check
#     rejects; it can't be repacked (KernelSU trusts its manager by signature), so it carries
#     skip_preprocessed_apk_checks (4th field `skipcheck`); the 2026-10-25 vanilla user build failed on it without.
#     preprocessed: true — soong rejects presigned apks targeting SDK ≥ 30 without it (re-aligning would break v2 sigs).
set -euo pipefail
FORK=${1:?usage: delta.sh FORK_CHECKOUT}
cd "$FORK"

# name|URL|sha256[|skipcheck]
APKS='FDroid|https://f-droid.org/repo/org.fdroid.fdroid_2000052.apk|19d51fad482239f6df6a99120e34513667e9a86d136dafdc4a211a68c3327b52
CifsDocumentsProvider|https://f-droid.org/repo/com.wa2c.android.cifsdocumentsprovider_31.apk|215f005994efed4a55e10708132ae41543ab7af48d5409d38c634090cfa15768
KernelSUManager|https://github.com/tiann/KernelSU/releases/download/v3.3.1/KernelSU_v3.3.1_32680-release.apk|b4a059ace71de2fa65cc7f12b1c58d55fc23ab25e057ee4230ce779742abe450|skipcheck'

# 1. Top short press → Saber.
CFG=DC1KeyHandler/src/com/dc1/keyhandler/ButtonConfig.java
grep -q 'DEFAULTS = {ASSISTANT, FRONTLIGHT, NOTES, NONE}' "$CFG" \
  || { echo "dc1-delta: ButtonConfig defaults changed upstream; review the top-button patch" >&2; exit 1; }
sed -i 's|DEFAULTS = {ASSISTANT, FRONTLIGHT, NOTES, NONE}|DEFAULTS = {ASSISTANT, FRONTLIGHT, APP_PREFIX + "com.adilhanney.saber", NONE}|' "$CFG"

# 2. Bundled apps.
mkdir -p prebuilt
{
  echo "// Presigned prebuilts (F-Droid, KernelSU), added by dc1-android17 build/delta.sh. Not privileged."
  while IFS='|' read -r name url sum flag; do
    file=${url##*/}
    [ -f "prebuilt/$file" ] || curl -fsSL --retry 3 -o "prebuilt/$file" "$url"
    echo "$sum  prebuilt/$file" | sha256sum -c --quiet - || { echo "dc1-delta: $file checksum mismatch" >&2; exit 1; }
    skip=""; [ "$flag" = skipcheck ] && skip='    skip_preprocessed_apk_checks: true,\n'
    printf 'android_app_import {\n    name: "%s",\n    apk: "%s",\n    presigned: true,\n    preprocessed: true,\n'"$skip"'    product_specific: true,\n    dex_preopt: { enabled: false },\n}\n' "$name" "$file"
  done <<<"$APKS"
  # KernelSU's manager as a system app: Android doesn't extract a system app's JNI libs, and the APK can't be changed
  # (KernelSU trusts its manager by signature), so they're installed beside it the way the build installs any system
  # app's JNI libs: the files in /product/lib64 (/product/bin for ksud, which the manager runs as a program), symlinked
  # from the app's lib/arm64 (2026-10-25: "libkernelsu.so not found", the manager crashed on launch).
  K=$(echo "$APKS" | sed -n 's/^KernelSUManager|[^|]*\/\([^|/]*\)|.*/\1/p')
  rm -rf prebuilt/kernelsu-lib && mkdir -p prebuilt/kernelsu-lib
  unzip -q -j "prebuilt/$K" 'lib/arm64-v8a/libkernelsu.so' 'lib/arm64-v8a/libadbroot.so' 'lib/arm64-v8a/libksud.so' -d prebuilt/kernelsu-lib
  for l in libkernelsu libadbroot; do
    printf 'cc_prebuilt_library_shared {\n    name: "dc1_ksu_%s",\n    stem: "%s",\n    compile_multilib: "64",\n    arch: { arm64: { srcs: ["kernelsu-lib/%s.so"] } },\n    product_specific: true,\n    check_elf_files: false,\n    strip: { none: true },\n}\n' "$l" "$l" "$l"
    printf 'install_symlink {\n    name: "dc1_ksu_jni_%s",\n    product_specific: true,\n    installed_location: "app/KernelSUManager/lib/arm64/%s.so",\n    symlink_target: "/product/lib64/%s.so",\n}\n' "$l" "$l" "$l"
  done
  printf 'cc_prebuilt_binary {\n    name: "dc1_ksu_ksud",\n    stem: "ksud",\n    compile_multilib: "64",\n    arch: { arm64: { srcs: ["kernelsu-lib/libksud.so"] } },\n    product_specific: true,\n    check_elf_files: false,\n    strip: { none: true },\n}\n'
  printf 'install_symlink {\n    name: "dc1_ksu_jni_libksud",\n    product_specific: true,\n    installed_location: "app/KernelSUManager/lib/arm64/libksud.so",\n    symlink_target: "/product/bin/ksud",\n}\n'
} >prebuilt/Android.bp
grep -q 'dc1-delta: bundled apps' common.mk || printf '\n# dc1-delta: bundled apps\nPRODUCT_PACKAGES += FDroid CifsDocumentsProvider KernelSUManager dc1_ksu_libkernelsu dc1_ksu_libadbroot dc1_ksu_ksud dc1_ksu_jni_libkernelsu dc1_ksu_jni_libadbroot dc1_ksu_jni_libksud\n' >>common.mk

# 3. Debug builds only (DC1_DEBUG=1: userdebug, test keys, never for daily use): adb on from first boot
#    and RescueParty off, so a crash loop stays in Android with logcat instead of dropping to recovery.
#    (adb without authentication itself comes from WITH_ADB_INSECURE, set by build.sh.)
if [ "${DC1_DEBUG:-0}" = 1 ] && ! grep -q 'dc1-delta: debug build' common.mk; then
  printf '\n# dc1-delta: debug build (DC1_DEBUG=1): adb at boot, no RescueParty\nPRODUCT_PRODUCT_PROPERTIES += persist.sys.usb.config=mtp,adb persist.sys.disable_rescue=true\n' >>common.mk
fi

# 4. SELinux without neverallow violations (the clean build checks neverallows; TrebleDroid's base turned the check off).
#    a) init wrote the LED chips' driver attrs (/sys/bus/i2c/devices/[25]-003c/*, see dc1-amber.rc) as generic
#       `sysfs`, which AOSP forbids (init.te: neverallow init sysfs:file write). Give exactly those attrs our own type.
#    b) AmberControl (platform_app, a coredomain) wrote the vendor's sysfs_leds node directly: forbidden by Treble
#       (coredomain.te). Amber runs through the framework now (ro.dc1.amber.driver=framework: LightsService → lights
#       HAL), verified on hardware, so the app's direct path is dropped.
TE=sepolicy/dc1amber.te
if ! grep -q 'dc1-delta: dc1_led_chip_sysfs' "$TE"; then
  for l in 'allow init sysfs:file { open write getattr setattr };' \
           'allow platform_app sysfs_leds:dir { search open read getattr };' \
           'allow platform_app sysfs_leds:lnk_file { read getattr };' \
           'allow platform_app sysfs_leds:file { getattr open read write append lock map };'; do
    grep -qxF "$l" "$TE" || { echo "dc1-delta: '$l' not found in $TE; review the sepolicy fix" >&2; exit 1; }
    grep -vxF "$l" "$TE" >"$TE.new" && mv "$TE.new" "$TE"
  done
  printf '\n# dc1-delta: dc1_led_chip_sysfs: our own label for the LED chips driver attrs written by dc1-amber.rc,\n# instead of generic sysfs (neverallow init sysfs:file write).\ntype dc1_led_chip_sysfs, fs_type, sysfs_type;\nallow init dc1_led_chip_sysfs:file { open write getattr setattr };\n' >>"$TE"
  for chip in soc/11eb0000.i2c/i2c-2/2-003c soc/11017000.i2c/i2c-5/5-003c; do
    for a in hwcomposer_disabled_backlight_off_bypass registers i2c_brightness can_not_see_backlight_brightness_threshold; do
      echo "genfscon sysfs /devices/platform/$chip/$a u:object_r:dc1_led_chip_sysfs:s0"
    done
  done >>sepolicy/genfs_contexts
fi

# 5. KernelSU recognises its manager only under /data/app (kernel/manager/throne_tracker.c in v3.3.1: it searches
#    /data/app for an APK with the manager's signature), so the built-in one in /product launched but showed "Not
#    installed" (DSU test, 2026-10-25). A boot service installs the built-in APK over itself as an update,
#    exactly what `adb install -r` of the same APK did by hand, as uid shell (adb's uid). Every boot, not once: an OTA
#    with a newer built-in manager drops the old update, and the next boot puts the new one in /data/app.
if [ ! -f ksu-manager/Android.bp ]; then
  mkdir -p ksu-manager
  printf '// Added by dc1-android17 build/delta.sh (see dc1-ksu-manager.sh).\nsh_binary {\n    name: "dc1-ksu-manager",\n    src: "dc1-ksu-manager.sh",\n    filename: "dc1-ksu-manager",\n    system_ext_specific: true,\n}\n' >ksu-manager/Android.bp
  cat >ksu-manager/dc1-ksu-manager.sh <<'EOF'
#!/system/bin/sh
# KernelSU looks for its manager only under /data/app, so install the built-in one over itself as an update
# (the same as `adb install -r` of the same APK). Nothing to do once an update is installed. Added by dc1-android17 build/delta.sh.
apk=/product/app/KernelSUManager/KernelSUManager.apk
case "$(pm path me.weishu.kernelsu 2>/dev/null)" in
  *package:/data/app/*) exit 0 ;;
esac
out=$(pm install -r "$apk" 2>&1)
log -t dc1-ksu-manager "pm install -r $apk: $out"
EOF
  cat >ksu-manager/dc1-ksu-manager.rc <<'EOF'
# DC-1: put the built-in KernelSU manager in /data/app, where KernelSU looks for it (see dc1-ksu-manager.sh).
service dc1_ksu_manager /system_ext/bin/dc1-ksu-manager
    user shell
    group shell
    oneshot
    disabled

on property:sys.boot_completed=1
    start dc1_ksu_manager
EOF
  cat >sepolicy/dc1ksumanager.te <<'EOF'
#
# DC-1: dc1-ksu-manager (system_ext/bin, started at boot by dc1-ksu-manager.rc) runs `pm install -r` of the built-in
# KernelSU manager so it lives in /data/app, where KernelSU looks for it. Added by dc1-android17 build/delta.sh.
#
type dc1_ksu_manager, domain, coredomain;
type dc1_ksu_manager_exec, system_file_type, exec_type, file_type;
init_daemon_domain(dc1_ksu_manager)

# sh runs pm (a script) → cmd, and log
allow dc1_ksu_manager shell_exec:file rx_file_perms;
allow dc1_ksu_manager toolbox_exec:file rx_file_perms;
allow dc1_ksu_manager system_file:file rx_file_perms;

# cmd package: binder to the package service, which calls back (shell callback, result receiver), reads the APK
# through the fd cmd opened, and writes the result to cmd's stdout pipe. cmd checks the service's access to the
# file it opens on its behalf.
binder_use(dc1_ksu_manager)
binder_call(dc1_ksu_manager, system_server)
binder_call(system_server, dc1_ksu_manager)
allow dc1_ksu_manager package_service:service_manager find;
allow system_server dc1_ksu_manager:fd use;
allow system_server dc1_ksu_manager:fifo_file { read write getattr };
selinux_check_access(dc1_ksu_manager)
EOF
  printf '\n# dc1-delta: dc1-ksu-manager\n/(system_ext|system/system_ext)/bin/dc1-ksu-manager    u:object_r:dc1_ksu_manager_exec:s0\n' >>sepolicy/file_contexts
  printf '\n# dc1-delta: KernelSU manager into /data/app at boot (see ksu-manager/dc1-ksu-manager.sh)\nPRODUCT_PACKAGES += dc1-ksu-manager\nPRODUCT_COPY_FILES += vendor/dc1/ksu-manager/dc1-ksu-manager.rc:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/init/dc1-ksu-manager.rc\n' >>common.mk
fi

# 6. Clock sync from the NTP Pool's Android vendor zone instead of Google's time.android.com (AOSP's own default
#    before Google's; the pool asks shipped defaults to use a vendor zone), Cloudflare as the fallback so one bad or
#    unreachable pool server isn't the only source (Cloudflare rather than Google).
if [ ! -f ntp-overlay/Android.bp ]; then
  mkdir -p ntp-overlay/res/values
  printf '// Added by dc1-android17 build/delta.sh: NTP server.\nruntime_resource_overlay {\n    name: "DC1NtpOverlay",\n    product_specific: true,\n}\n' >ntp-overlay/Android.bp
  cat >ntp-overlay/AndroidManifest.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="org.dc1.overlay.ntp">
    <overlay android:targetPackage="android" android:isStatic="true" android:priority="100" />
</manifest>
EOF
  cat >ntp-overlay/res/values/config.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string-array translatable="false" name="config_ntpServers">
        <item>ntp://2.android.pool.ntp.org</item>
        <item>ntp://time.cloudflare.com</item>
    </string-array>
</resources>
EOF
  printf '\n# dc1-delta: NTP Pool instead of time.android.com\nPRODUCT_PACKAGES += DC1NtpOverlay\n' >>common.mk
fi

# 7. Network validation / captive-portal check against Cloudflare (cp.cloudflare.com answers 204 on http and https)
#    instead of Google (connectivitycheck.gstatic.com, www.google.com), on every Wi-Fi connect. NetworkStack makes
#    these overlayable from product. The fallback list is set too, or a failed probe falls back to Google's defaults.
if [ ! -f networkstack-overlay/Android.bp ]; then
  mkdir -p networkstack-overlay/res/values
  printf '// Added by dc1-android17 build/delta.sh: connectivity check.\nruntime_resource_overlay {\n    name: "DC1NetworkStackOverlay",\n    product_specific: true,\n}\n' >networkstack-overlay/Android.bp
  cat >networkstack-overlay/AndroidManifest.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="org.dc1.overlay.networkstack">
    <overlay android:targetPackage="com.android.networkstack" android:targetName="NetworkStackConfig"
             android:isStatic="true" android:priority="100" />
</manifest>
EOF
  cat >networkstack-overlay/res/values/config.xml <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="config_captive_portal_http_url" translatable="false">http://cp.cloudflare.com/generate_204</string>
    <string name="config_captive_portal_https_url" translatable="false">https://cp.cloudflare.com/generate_204</string>
    <string-array name="config_captive_portal_fallback_urls" translatable="false">
        <item>http://cp.cloudflare.com/</item>
    </string-array>
</resources>
EOF
  printf '\n# dc1-delta: connectivity check against Cloudflare instead of Google\nPRODUCT_PACKAGES += DC1NetworkStackOverlay\n' >>common.mk
fi

git add -A
# The fork's .gitignore excludes *.apk; build-release.sh builds the committed branch, so force-add the pinned APKs.
git add -f prebuilt/*.apk
git commit -q -m "dc1 delta: top button → Saber; bundle F-Droid + CIFS Documents Provider + KernelSU manager; neverallow-clean sepolicy" || true
for f in prebuilt/*.apk; do git cat-file -e "HEAD:$f" || { echo "dc1-delta: $f not committed" >&2; exit 1; }; done
echo ">> dc1-delta applied ($(git rev-parse --short HEAD))"
