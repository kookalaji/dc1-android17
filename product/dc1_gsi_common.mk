# DC-1 clean GSI, shared base of lineage_dc1_gsi and lineage_dc1_gsi_lite: LineageOS's own generic arm64 system image
# (Apache-2.0) + the DC-1 layer (vendor/dc1, Apache-2.0).
# No TrebleDroid/phh code: anything the DC-1 needs beyond stock LineageOS is our own change, written from the
# tablet's observed behaviour.
$(call inherit-product, vendor/lineage/build/target/product/lineage_gsi_arm64.mk)
$(call inherit-product, vendor/dc1/common.mk)

PRODUCT_DEVICE := generic_arm64
PRODUCT_MODEL := DC-1
PRODUCT_CHARACTERISTICS := tablet
