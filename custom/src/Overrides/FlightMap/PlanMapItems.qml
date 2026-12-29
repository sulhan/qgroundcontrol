import QtQuick
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import QGroundControl.PlanView

import Iteragri.UI

// Adds visual items associated with the Flight Plan to the map.
// Currently only used by Fly View even though it's called PlanMapItems!
//
// ITERAGRI: copy of QGC's PlanMapItems (Stable_V5.1). Each drone's plan line and direction arrows
// are drawn in the drone's colour (DroneUtil.colorFor, same as its map icon). Waypoint markers
// are shown only for the active drone: tapping one sends "go to waypoint" to the ACTIVE drone,
// so markers of another drone's plan would command the wrong drone (and clutter the map when
// several spray plans overlap). Plans of the other drones are drawn a little transparent.
Item {
    id: _root

    property var    map                     ///< Map control to show items on
    property bool   largeMapView            ///< true: map takes up entire view, false: map is in small window
    property var    planMasterController    ///< Reference to PlanMasterController for vehicle
    property var    vehicle                 ///< Vehicle associated with these items

    property var    _map:                       map
    property var    _vehicle:                   vehicle
    property var    _missionController:         planMasterController.missionController
    property var    _geoFenceController:        planMasterController.geoFenceController
    property var    _rallyPointController:      planMasterController.rallyPointController
    property var    _guidedController:          globals.guidedControllerFlyView
    property var    _missionLineViewComponent

    property string fmode: vehicle.flightMode

    property bool   _isActive:  vehicle === QGroundControl.multiVehicleManager.activeVehicle    // ITERAGRI
    property color  _planColor: vehicle ? DroneUtil.colorFor(vehicle.id) : QGroundControl.globalPalette.mapMissionTrajectory

    // Add the mission item visuals to the map
    Repeater {
        model: largeMapView && _isActive ? _missionController.visualItems : 0     // ITERAGRI: active drone only

        delegate: MissionItemMapVisual {
            map:        _map
            vehicle:    _vehicle
            onClicked:  _guidedController.confirmAction(_guidedController.actionSetWaypoint, Math.max(object.sequenceNumber, 1))
        }
    }

    Component.onCompleted: {
        _missionLineViewComponent = missionLineViewComponent.createObject(map)
        if (_missionLineViewComponent.status === Component.Error)
            console.log(_missionLineViewComponent.errorString())
        map.addMapItemGroup(_missionLineViewComponent)
    }

    Component.onDestruction: {
        if (_missionLineViewComponent) {
            // Must remove MapItemGroup before destruction, otherwise we crash on quit
            map.removeMapItemGroup(_missionLineViewComponent)
            _missionLineViewComponent.destroy()
        }
    }

    Component {
        id: missionLineViewComponent

        MapItemGroup {
            opacity: _root._isActive ? 1.0 : 0.75      // ITERAGRI

            // ITERAGRI: was MissionLineView (fixed trajectory colour); same segments, drone colour,
            // red where the path hits terrain
            MapItemView {
                model: _missionController.simpleFlightPathSegments

                delegate: MapPolyline {
                    line.width: _root._isActive ? 3 : 2
                    line.color: object && object.terrainCollision ? "red" : _root._planColor
                    z:          QGroundControl.zOrderWaypointLines
                    path:       object && object.coordinate1.isValid && object.coordinate2.isValid ? [ object.coordinate1, object.coordinate2 ] : []
                }
            }

            MapItemView {
                model: _missionController.directionArrows

                delegate: MapLineArrow {
                    fromCoord:      object ? object.coordinate1 : undefined
                    toCoord:        object ? object.coordinate2 : undefined
                    arrowPosition:  3
                    arrowColor:     _root._planColor    // ITERAGRI
                    z:              QGroundControl.zOrderWaypointLines + 1
                }
            }
        }
    }
}
