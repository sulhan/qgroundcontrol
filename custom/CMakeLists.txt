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
# QML module: shared Iteragri UI (toolbar tabs, drone selector, indicator tiles, data strip,
# status pill, big action button, fleet panel, page header, buttons, fact steppers)  ->  import Iteragri.UI
# ----------------------------------------------------------------------------
qt_add_library(IteragriUIModule STATIC)

set(ITERAGRI_UI_QML
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/BigActionButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/DroneSelector.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/DroneUtil.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FactSegmented.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FactStepper.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FleetPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/FlyDataStrip.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/HoldButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/IndicatorTile.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/IteragriTheme.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/LayerSegmented.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/NoFlyNotice.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/PageHeader.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ParamListPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ProfileActions.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ProfileCells.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ShellButton.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ShellTextField.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/StatusPill.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/StripCell.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ToolbarLogo.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/ViewTabs.qml
)

set_source_files_properties(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/UI/DroneUtil.qml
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
# QML module: app shell (login, register, forgot password, home with the mission carousel,
# account, setting, aircraft, log pages) and the root window  ->  qrc:/qml/Iteragri/Shell/*.qml
# The root window is loaded by CustomPlugin::createRootWindow.
# ----------------------------------------------------------------------------
qt_add_library(IteragriShellModule STATIC)

set(ITERAGRI_SHELL_QML
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/AccountPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/AircraftPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/AuthFrame.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/Captcha.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/ComingSoonPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/ForgotPasswordPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/HomePage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/IteragriMainWindow.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/LogPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/LoginPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/PlaceholderPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/RegisterPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Shell/SettingsPage.qml
)

qgc_set_qt_resource_alias(${ITERAGRI_SHELL_QML})

qt_add_qml_module(IteragriShellModule
    URI Iteragri.Shell
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${ITERAGRI_SHELL_QML}
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# QML module: agri Plan view editor, map visual, Penyemprotan menu  ->  qrc:/qml/Agri/Plan/*.qml
# ----------------------------------------------------------------------------
qt_add_library(AgriPlanModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayEditor.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayMapVisual.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayMenu.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/OtherDronePlans.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/FieldPolygonVisuals.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/DronePlanSwitcher.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/TreeEditor.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/TreeMapVisual.qml
)

qt_add_qml_module(AgriPlanModule
    URI Agri.Plan
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayEditor.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayMapVisual.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/SprayMenu.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/OtherDronePlans.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/FieldPolygonVisuals.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/DronePlanSwitcher.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/TreeEditor.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/PlanView/TreeMapVisual.qml
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# QML module: agri settings page (Aircraft > Sistem semprot)  ->  import Agri.Controls
# ----------------------------------------------------------------------------
qt_add_library(AgriControlsModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriScriptStatus.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriSettingsPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalibration.js
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalibrationPage.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalStep.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalSampler.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalParamList.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalLive.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalMeasure.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalNumber.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalRadarDown.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalRadarFront.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalFlow.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalFloat.qml
)

qt_add_qml_module(AgriControlsModule
    URI Agri.Controls
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriScriptStatus.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriSettingsPage.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalibration.js
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalibrationPage.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalStep.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalSampler.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalParamList.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalLive.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalMeasure.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalNumber.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalRadarDown.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalRadarFront.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalFlow.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriCalFloat.qml
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# QML module: cargo editor, map visual, settings page  ->  qrc:/qml/Iteragri/Cargo/*.qml
# ----------------------------------------------------------------------------
qt_add_library(IteragriCargoModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoEditor.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoMapVisual.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoChoice.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoControlPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoTeamCard.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoFormationBar.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoLiftBar.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoMenu.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoModeSelector.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoSettingsPage.qml
)

qt_add_qml_module(IteragriCargoModule
    URI Iteragri.Cargo
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoEditor.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoMapVisual.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoChoice.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoControlPanel.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoTeamCard.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoFormationBar.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoLiftBar.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoMenu.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/qml/CargoModeSelector.qml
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
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/NoFlyGuard.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/NoFlyGuard.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/NoFlyRules.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/NoFlyRules.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/PlanSignature.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/PlanSignature.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/PlanStore.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/PlanStore.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/ProfileManager.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/ProfileManager.h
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
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SurfaceModel.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SurfaceModel.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreePlanCreator.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreePlanCreator.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreePlanner.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreePlanner.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreeSprayComplexItem.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreeSprayComplexItem.h
    # cargo delivery
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoComplexItem.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoComplexItem.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoFleet.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoFleet.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoFormation.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoFormation.h
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoLift.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoLift.h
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
    IteragriShellModule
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

    add_executable(AgriSurfaceTreeTest
        ${CMAKE_CURRENT_SOURCE_DIR}/test/SurfaceTreeTest.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SurfaceModel.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/TreePlanner.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanner.cc
    )
    target_include_directories(AgriSurfaceTreeTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri)
    add_test(NAME AgriSurfaceTreeTest COMMAND AgriSurfaceTreeTest)

    add_executable(IteragriCargoPlannerTest
        ${CMAKE_CURRENT_SOURCE_DIR}/test/CargoPlannerTest.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoPlanner.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo/CargoFormation.cc
    )
    target_include_directories(IteragriCargoPlannerTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Cargo)
    add_test(NAME IteragriCargoPlannerTest COMMAND IteragriCargoPlannerTest)

    # Qt Core only: plan matching and no-fly zone rules
    if(TARGET Qt6::Core)
        add_executable(IteragriPlanSignatureTest
            ${CMAKE_CURRENT_SOURCE_DIR}/test/PlanSignatureTest.cc
            ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/PlanSignature.cc
        )
        target_include_directories(IteragriPlanSignatureTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Core)
        target_link_libraries(IteragriPlanSignatureTest PRIVATE Qt6::Core)
        add_test(NAME IteragriPlanSignatureTest COMMAND IteragriPlanSignatureTest)

        add_executable(IteragriNoFlyRulesTest
            ${CMAKE_CURRENT_SOURCE_DIR}/test/NoFlyRulesTest.cc
            ${CMAKE_CURRENT_SOURCE_DIR}/src/Core/NoFlyRules.cc
        )
        target_include_directories(IteragriNoFlyRulesTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Core)
        target_link_libraries(IteragriNoFlyRulesTest PRIVATE Qt6::Core)
        add_test(NAME IteragriNoFlyRulesTest COMMAND IteragriNoFlyRulesTest)
    endif()
endif()
