# ============================================================================
# Iteragri - branding and feature set (QGroundControl v5.1 custom build)
# ============================================================================
# NOTE: QGC_APP_NAME is also the executable and installer name:
#   Windows -> Iteragri.exe, Iteragri-installer-AMD64.exe
# The stock .github/workflows/windows.yml hard-codes QGroundControl.exe, so use
# .github/workflows/iteragri-windows.yml (delivered with this overlay) instead.

# ----------------------------------------------------------------------------
# Branding
# ----------------------------------------------------------------------------
set(QGC_APP_NAME        "Iteragri" CACHE STRING "App Name" FORCE)
set(QGC_APP_DESCRIPTION "Iteragri - Ground Control untuk drone semprot pertanian" CACHE STRING "Application description" FORCE)
set(QGC_ORG_NAME        "Iteragri" CACHE STRING "Organization name" FORCE)
set(QGC_ANDROID_PACKAGE_NAME "com.iteragri.gcs" CACHE STRING "Android package identifier" FORCE)

# Release-style build: the app (window title, settings, log folder) is "Iteragri", not
# "Iteragri Daily". The QGC update check is disabled in CustomPlugin (no version feed).
set(QGC_STABLE_BUILD ON CACHE BOOL "Stable release build (disables daily build features)" FORCE)

# Windows executable/installer icon and installer header
set(_iteragri_win_dir "${CMAKE_SOURCE_DIR}/${QGC_CUSTOM_DIR}/deploy/windows")
if(EXISTS "${_iteragri_win_dir}/Iteragri.ico")
    set(QGC_WINDOWS_ICON_PATH "${_iteragri_win_dir}/Iteragri.ico" CACHE FILEPATH "Windows application icon" FORCE)
endif()
if(EXISTS "${_iteragri_win_dir}/installheader.bmp")
    set(QGC_WINDOWS_INSTALL_HEADER_PATH "${_iteragri_win_dir}/installheader.bmp" CACHE FILEPATH "Windows installer header image" FORCE)
endif()

# ----------------------------------------------------------------------------
# Feature set: ArduPilot only (the PX4 UI is hidden; code is still compiled)
# ----------------------------------------------------------------------------
set(QGC_DISABLE_PX4_PLUGIN_FACTORY ON CACHE BOOL "Disable PX4 Plugin Factory" FORCE)
