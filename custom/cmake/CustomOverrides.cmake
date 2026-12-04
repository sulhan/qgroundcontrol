# ============================================================================
# Agri QGroundControl - branding and feature set
# ============================================================================

# ----------------------------------------------------------------------------
# Branding: change these to your company/product names
# ----------------------------------------------------------------------------
set(QGC_APP_NAME "AgriGCS" CACHE STRING "App Name" FORCE)
set(QGC_ANDROID_PACKAGE_NAME "com.agrigcs.qgroundcontrol" CACHE STRING "Android package identifier" FORCE)

# Optional icons (drop the files in and they are picked up automatically)
if(EXISTS "${CMAKE_SOURCE_DIR}/${QGC_CUSTOM_DIR}/deploy/windows/installheader.bmp")
    set(QGC_WINDOWS_INSTALL_HEADER_PATH "${CMAKE_SOURCE_DIR}/${QGC_CUSTOM_DIR}/deploy/windows/installheader.bmp" CACHE FILEPATH "Windows Install Header Path" FORCE)
endif()
if(EXISTS "${CMAKE_SOURCE_DIR}/${QGC_CUSTOM_DIR}/deploy/windows/WindowsQGC.ico")
    set(QGC_WINDOWS_ICON_PATH "${CMAKE_SOURCE_DIR}/${QGC_CUSTOM_DIR}/deploy/windows/WindowsQGC.ico" CACHE FILEPATH "Windows Icon Path" FORCE)
endif()

# ----------------------------------------------------------------------------
# Feature set: ArduPilot only (the PX4 UI is hidden; code is still compiled)
# ----------------------------------------------------------------------------
set(QGC_DISABLE_PX4_PLUGIN_FACTORY ON CACHE BOOL "Disable PX4 Plugin Factory" FORCE)
