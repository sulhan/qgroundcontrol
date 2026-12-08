# ============================================================================
# Iteragri - custom build overlay for QGroundControl v5.1
# Place this folder as <qgc-source>/custom (QGC picks it up automatically).
# ============================================================================

message(STATUS "QGC: Adding Iteragri custom plugin")

# ----------------------------------------------------------------------------
# Android: overlay custom/android (launcher icons, splash) on the stock package
# template in the build tree, so the QGC source tree stays untouched.
# ----------------------------------------------------------------------------
if(ANDROID)
    set(CUSTOM_ANDROID_DIR "${CMAKE_CURRENT_SOURCE_DIR}/android")
    if(EXISTS "${CUSTOM_ANDROID_DIR}")
        set(DEFAULT_ANDROID_DIR "${CMAKE_SOURCE_DIR}/android")
        set(FINAL_ANDROID_DIR "${CMAKE_BINARY_DIR}/custom/android")
        message(STATUS "QGC: Overlaying ${CUSTOM_ANDROID_DIR} on the Android package template")

        file(COPY "${DEFAULT_ANDROID_DIR}/." DESTINATION "${FINAL_ANDROID_DIR}")
        execute_process(COMMAND ${CMAKE_COMMAND} -E copy_directory "${CUSTOM_ANDROID_DIR}" "${FINAL_ANDROID_DIR}")

        file(GLOB_RECURSE _iteragri_android_files "${CUSTOM_ANDROID_DIR}/*")
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${_iteragri_android_files})

        set(QGC_ANDROID_PACKAGE_SOURCE_DIR "${FINAL_ANDROID_DIR}" CACHE PATH "Path to a custom Android package template" FORCE)
    endif()
endif()

# ----------------------------------------------------------------------------
# Resources (JSON metadata + Fly view override) and QML import path
# ----------------------------------------------------------------------------
list(APPEND CUSTOM_RESOURCES
    ${CMAKE_CURRENT_SOURCE_DIR}/custom.qrc
)
set(QGC_RESOURCES ${QGC_RESOURCES} ${CUSTOM_RESOURCES} CACHE STRING "Paths to .qrc Resources" FORCE)

set(QML_IMPORT_PATH ${QML_IMPORT_PATH} "${CMAKE_CURRENT_SOURCE_DIR}/src" CACHE STRING "Extra qml import paths" FORCE)

# ----------------------------------------------------------------------------
# QML module: shared Iteragri UI (toolbar tabs, status pill, big action button,
# telemetry strip cells, fleet panel, settings drawer, fact steppers)  ->  import Iteragri.UI
# ----------------------------------------------------------------------------
qt_add_library(IteragriUIModule STATIC)

set(ITERAGRI_UI_QML
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/BigActionButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FactSegmented.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FactStepper.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FleetPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/IteragriTheme.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/LayerSegmented.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/MenuButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ParamListPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ProfileActions.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ProfileCells.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/SettingsDrawer.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/StatusPill.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/StripCell.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ToolbarLogo.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ViewTabs.qml
)

set_source_files_properties(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/IteragriTheme.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ProfileActions.qml
    PROPERTIES QT_QML_SINGLETON_TYPE TRUE
)

qgc_set_qt_resource_alias(${ITERAGRI_UI_QML})

qt_add_qml_module(IteragriUIModule
    URI Iteragri.UI
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${ITERAGRI_UI_QML}
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# QML module: agri Plan view editor + map visual  ->  qrc:/qml/Agri/Plan/*.qml
# ----------------------------------------------------------------------------
qt_add_library(AgriPlanModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayEditor.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayMapVisual.qml
)

qt_add_qml_module(AgriPlanModule
    URI Agri.Plan
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayEditor.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayMapVisual.qml
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# QML module: agri Fly view / settings pages  ->  import Agri.Controls
# ----------------------------------------------------------------------------
qt_add_library(AgriControlsModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/SitlConnectPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriSettingsPage.qml
)

qt_add_qml_module(AgriControlsModule
    URI Agri.Controls
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/SitlConnectPanel.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriSettingsPage.qml
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# QML module: cargo editor, map visual, settings page  ->  qrc:/qml/Iteragri/Cargo/*.qml
# ----------------------------------------------------------------------------
qt_add_library(IteragriCargoModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoEditor.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoMapVisual.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoSettingsPage.qml
)

qt_add_qml_module(IteragriCargoModule
    URI Iteragri.Cargo
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoEditor.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoMapVisual.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoSettingsPage.qml
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# C++ sources (compiled into the QGroundControl target)
# ----------------------------------------------------------------------------
set(CUSTOM_SOURCES
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomPlugin.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomPlugin.h
    # mission profile framework
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/MissionModule.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/MissionModule.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/MissionVehicleStatus.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/MissionVehicleStatus.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/ProfileManager.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/ProfileManager.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/SitlConnector.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/SitlConnector.h
    # agri spraying
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/AgriManager.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/AgriManager.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/AgriProtocol.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/AgriVehicleStatus.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/AgriVehicleStatus.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayComplexItem.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayComplexItem.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanCreator.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanCreator.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanner.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanner.h
    # cargo delivery
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoComplexItem.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoComplexItem.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoManager.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoManager.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoPlanCreator.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoPlanCreator.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoPlanner.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoPlanner.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoProtocol.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoVehicleStatus.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoVehicleStatus.h
    CACHE INTERNAL "" FORCE
)

set(CUSTOM_LIBRARIES
    IteragriUIModule
    AgriPlanModule
    AgriControlsModule
    IteragriCargoModule
    CACHE INTERNAL "" FORCE
)

set(CUSTOM_INCLUDE_DIRECTORIES
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo
    CACHE INTERNAL "" FORCE
)

set(CUSTOM_DEFINITIONS
    QGC_CUSTOM_BUILD
    CUSTOMHEADER="CustomPlugin.h"
    CUSTOMCLASS=CustomPlugin
    CACHE INTERNAL "" FORCE
)

set(CUSTOM_QT_COMPONENTS
    Core
    CACHE INTERNAL "" FORCE
)

# ----------------------------------------------------------------------------
# Optional: engine unit test (pure C++, no Qt):  -DAGRI_BUILD_TESTS=ON
# ----------------------------------------------------------------------------
option(AGRI_BUILD_TESTS "Build the spray and cargo planner unit tests" OFF)
if(AGRI_BUILD_TESTS)
    add_executable(AgriSprayPlannerTest
        ${CMAKE_CURRENT_SOURCE_DIR}/test/SprayPlannerTest.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanner.cc
    )
    target_include_directories(AgriSprayPlannerTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri)
    add_test(NAME AgriSprayPlannerTest COMMAND AgriSprayPlannerTest)

    add_executable(IteragriCargoPlannerTest
        ${CMAKE_CURRENT_SOURCE_DIR}/test/CargoPlannerTest.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoPlanner.cc
    )
    target_include_directories(IteragriCargoPlannerTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo)
    add_test(NAME IteragriCargoPlannerTest COMMAND IteragriCargoPlannerTest)
endif()
