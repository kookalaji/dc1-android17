# DC-1 minimal product (lineage_dc1_gsi_lite): a module that installs nothing and overrides the apps the minimal build
# drops, so none of them is installed. Only lineage_dc1_gsi_lite lists it; lineage_dc1_gsi is unaffected.
LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := dc1-lite-remove
LOCAL_MODULE_CLASS := APPS
LOCAL_MODULE_TAGS := optional
LOCAL_UNINSTALLABLE_MODULE := true
LOCAL_CERTIFICATE := PRESIGNED
LOCAL_SRC_FILES := /dev/null
# Phone and cellular (Wi-Fi-only tablet; the telephony framework itself stays).
LOCAL_OVERRIDES_PACKAGES := Dialer messaging Stk SimAppDialog CarrierDefaultApp ImsServiceEntitlement \
  CellBroadcastLegacyApp CallLogBackup WAPPushManager EmergencyInfo
# Doesn't belong on a release: WebView browser, NFC/wallet, USB webcam mode, USB debugger test tool. (The Updater stays:
# it points at our own update channel, not LineageOS's.)
LOCAL_OVERRIDES_PACKAGES += Jelly QuickAccessWallet Tag DeviceAsWebcam UsbDisableDebugger
# Demo and clutter.
LOCAL_OVERRIDES_PACKAGES += EasterEgg PhotoTable BasicDreams LiveWallpapersPicker ThemesStub \
  PrintRecommendationService BuiltInPrintService BookmarkProvider PartnerBookmarksProvider DeviceDiagnostics
# Bundled user apps (the minimal build stays minimal). ThemePicker stays: it is the
# only wallpaper picker, so without it the wallpaper can't be changed. Glimpse stays: the picker's "my photos" sends
# ACTION_PICK image/*, which only a gallery answers (the photo picker takes PICK_IMAGES and GET_CONTENT); without one
# the wallpaper picker crashes (ActivityNotFoundException).
LOCAL_OVERRIDES_PACKAGES += Backgrounds Camelot Recorder Etar Twelve AudioFX Contacts \
  DeskClock ExactCalculator
include $(BUILD_PREBUILT)
