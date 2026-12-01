# DC-1 clean GSI product (this directory): LineageOS's own generic system image plus the DC-1 layer
# (vendor/dc1), nothing from TrebleDroid. Installed into the tree as device/dc1/gsi by build/build.sh.
PRODUCT_MAKEFILES := $(LOCAL_DIR)/lineage_dc1_gsi.mk $(LOCAL_DIR)/lineage_dc1_gsi_lite.mk
COMMON_LUNCH_CHOICES := lineage_dc1_gsi-userdebug lineage_dc1_gsi-user lineage_dc1_gsi_lite-userdebug \
  lineage_dc1_gsi_lite-user
