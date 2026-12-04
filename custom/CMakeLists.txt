# ============================================================================
# Agri QGroundControl - custom build overlay for QGroundControl v5.1
# Place this folder as <qgc-source>/custom (QGC picks it up automatically).
# ============================================================================

message(STATUS "QGC: Adding Agri custom plugin")

# ----------------------------------------------------------------------------
# Resources (JSON metadata + Fly view override) and QML import path
# ----------------------------------------------------------------------------
list(APPEND CUSTOM_RESOURCES
    ${CMAKE_CURRENT_SOURCE_DIR}/custom.qrc
)
set(QGC_RESOURCES ${QGC_RESOURCES} ${CUSTOM_RESOURCES} CACHE STRING "Paths to .qrc Resources" FORCE)

set(QML_IMPORT_PATH ${QML_IMPORT_PATH} "${CMAKE_CURRENT_SOURCE_DIR}/src" CACHE STRING "Extra qml import paths" FORCE)

# ----------------------------------------------------------------------------
# QML module: Plan view editor + map visual  ->  qrc:/qml/Agri/Plan/*.qml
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
# QML module: Fly view panels  ->  import Agri.Controls
# ----------------------------------------------------------------------------
qt_add_library(AgriControlsModule STATIC)

qgc_set_qt_resource_alias(
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriStatusPanel.qml
    ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriFleetPanel.qml
)

qt_add_qml_module(AgriControlsModule
    URI Agri.Controls
    VERSION 1.0
    RESOURCE_PREFIX /qml
    QML_FILES
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriStatusPanel.qml
        ${CMAKE_CURRENT_SOURCE_DIR}/src/FlyView/AgriFleetPanel.qml
    NO_PLUGIN
)

# ----------------------------------------------------------------------------
# C++ sources (compiled into the QGroundControl target)
# ----------------------------------------------------------------------------
set(CUSTOM_SOURCES
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomPlugin.cc
    ${CMAKE_CURRENT_SOURCE_DIR}/src/CustomPlugin.h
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
    CACHE INTERNAL "" FORCE
)

set(CUSTOM_LIBRARIES
    AgriPlanModule
    AgriControlsModule
    CACHE INTERNAL "" FORCE
)

set(CUSTOM_INCLUDE_DIRECTORIES
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri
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
option(AGRI_BUILD_TESTS "Build the spray planner unit test" OFF)
if(AGRI_BUILD_TESTS)
    add_executable(AgriSprayPlannerTest
        ${CMAKE_CURRENT_SOURCE_DIR}/test/SprayPlannerTest.cc
        ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri/SprayPlanner.cc
    )
    target_include_directories(AgriSprayPlannerTest PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src/Agri)
    add_test(NAME AgriSprayPlannerTest COMMAND AgriSprayPlannerTest)
endif()
