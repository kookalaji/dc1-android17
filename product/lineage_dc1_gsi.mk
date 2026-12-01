# DC-1 clean GSI, full: the shared base (dc1_gsi_common.mk) as LineageOS ships it, apps included.
$(call inherit-product, device/dc1/gsi/dc1_gsi_common.mk)

PRODUCT_NAME := lineage_dc1_gsi
# Our own update channel (LineageOS's Updater reads it; HTTPS, index served without redirects). The index stays
# empty until OTA updates are tested.
PRODUCT_SYSTEM_PROPERTIES += \
    lineage.updater.uri=https://raw.githubusercontent.com/kookalaji/dc1-updates/main/lineage_dc1_gsi.json
