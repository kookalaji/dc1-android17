# DC-1 clean GSI, minimal: lineage_dc1_gsi without the apps a Wi-Fi tablet doesn't need (phone/cellular, demo/clutter
# apps, and LineageOS's bundled user apps; F-Droid has replacements), with its own update index. The apps are removed
# by dc1-lite-remove (Android.mk here), which overrides them: inherited PRODUCT_PACKAGES can't be filtered out.
$(call inherit-product, device/dc1/gsi/dc1_gsi_common.mk)

PRODUCT_NAME := lineage_dc1_gsi_lite
PRODUCT_PACKAGES += dc1-lite-remove
PRODUCT_SYSTEM_PROPERTIES += \
    lineage.updater.uri=https://raw.githubusercontent.com/kookalaji/dc1-updates/main/lineage_dc1_gsi_lite.json
