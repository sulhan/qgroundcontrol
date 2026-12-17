import QtQuick
import QtQuick.Layouts
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Plan view: the plans already on the OTHER connected drones, read-only, each in the drone's
/// colour (same colour as its map icon), so the area for the drone being planned can be drawn
/// next to them without overlap. For each drone: its mission path, the outline of the area it
/// sprays (convex hull of the waypoints flown with DO_SPRAYER on: AgriManager.sprayCoverage, so
/// transit and refill legs do not widen it; no outline for a plan without DO_SPRAYER) lightly
/// filled, and a "Drone N" label.
///
/// The plans come from what each drone holds (QGC downloads it on connect and after every
/// upload), through a static PlanMasterController per drone, exactly like the Fly view map.
/// The drone being planned (the active drone) is not drawn: its plan is the one being edited.
///
/// The item itself is the small legend (place it on the map with anchors); the map items are
/// added to `map` directly.
Rectangle {
    id: root

    required property var map

    property bool showPlans: true

    property var  _mvm:           QGroundControl.multiVehicleManager
    property var  _activeVehicle: _mvm.activeVehicle
    property int  _otherCount:    Math.max(0, _mvm.vehicles.count - (_activeVehicle ? 1 : 0))
    property real _pad:           ScreenTools.defaultFontPixelWidth * 0.6

    width:          legendColumn.implicitWidth + _pad * 2
    height:         legendColumn.implicitHeight + _pad * 2
    radius:         ScreenTools.defaultBorderRadius
    color:          Qt.rgba(1, 1, 1, 0.92)
    border.color:   IteragriTheme.border
    border.width:   1
    visible:        _otherCount > 0

    // ---------------------------------------------------------------- legend
    ColumnLayout {
        id:                 legendColumn
        anchors.left:       parent.left
        anchors.top:        parent.top
        anchors.margins:    root._pad
        spacing:            ScreenTools.defaultFontPixelHeight * 0.2

        RowLayout {
            spacing: ScreenTools.defaultFontPixelWidth

            QGCLabel {
                text:           qsTr("RENCANA DI DRONE LAIN")
                font.pointSize: ScreenTools.smallFontPointSize
                font.bold:      true
                color:          IteragriTheme.textMuted
            }
            QGCLabel {
                text:           root.showPlans ? qsTr("Sembunyikan") : qsTr("Tampilkan")
                font.pointSize: ScreenTools.smallFontPointSize
                font.underline: true
                color:          IteragriTheme.primary

                QGCMouseArea {
                    anchors.fill:       parent
                    anchors.margins:    -ScreenTools.defaultFontPixelHeight * 0.3
                    onClicked:          root.showPlans = !root.showPlans
                }
            }
        }

        Repeater {
            model: root._mvm.vehicles

            RowLayout {
                required property var object
                required property int index
                // plansRepeater.count: re-read once the per-drone delegate exists
                property int  _items: { plansRepeater.count; const d = plansRepeater.itemAt(index); return d ? d.waypointCount : 0 }

                visible:    object !== root._activeVehicle
                spacing:    ScreenTools.defaultFontPixelWidth * 0.6

                Rectangle {
                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 0.9
                    Layout.preferredHeight: Layout.preferredWidth
                    radius:                 width / 2
                    color:                  DroneUtil.colorFor(object.id)
                    border.color:           "white"
                    border.width:           1
                }
                QGCLabel {
                    text:           _items > 0 ? qsTr("Drone %1 · %2 titik").arg(object.id).arg(_items)
                                               : qsTr("Drone %1 · belum ada rencana").arg(object.id)
                    font.pointSize: ScreenTools.smallFontPointSize
                    color:          IteragriTheme.navy
                }
            }
        }
    }

    // ---------------------------------------------------------------- map items per drone
    Repeater {
        id:     plansRepeater
        model:  root._mvm.vehicles

        Item {
            id: droneDelegate

            required property var object

            property var    _vehicle:   object
            property bool   _show:      root.showPlans && _vehicle !== root._activeVehicle
            property color  _color:     DroneUtil.colorFor(_vehicle.id)
            property var    _mc:        masterController.missionController
            property var    _groupItem: null

            property var _agri: QGroundControl.corePlugin.agri

            // Waypoints with a position, home (index 0) excluded
            property var _points: {
                const pts = []
                const vis = _mc.visualItems
                if (!vis) {
                    return pts
                }
                const n = vis.count     // dependency on count
                for (let i = 1; i < n; i++) {
                    const item = vis.get(i)
                    if (item && item.specifiesCoordinate && item.coordinate.isValid) {
                        pts.push(item.coordinate)
                    }
                }
                return pts
            }
            property int  waypointCount: _points.length

            // Waypoints flown with the sprayer on
            property var _sprayPoints: {
                const vis = _mc.visualItems
                if (!vis || !_agri || !_agri.sprayCoverage) {
                    return []
                }
                vis.count               // dependency
                return _agri.sprayCoverage(_mc)
            }
            property var  _hull:         _convexHull(_sprayPoints)
            property var  _center:       _centroid(_hull.length > 0 ? _hull : _points)

            // Andrew's monotone chain on lon/lat (fine at field scale)
            function _convexHull(points) {
                if (points.length < 3) {
                    return []
                }
                const p = points.slice().sort((a, b) => a.longitude === b.longitude ? a.latitude - b.latitude
                                                                                      : a.longitude - b.longitude)
                const cross = (o, a, b) => (a.longitude - o.longitude) * (b.latitude - o.latitude)
                                         - (a.latitude - o.latitude) * (b.longitude - o.longitude)
                const lower = []
                for (const pt of p) {
                    while (lower.length >= 2 && cross(lower[lower.length - 2], lower[lower.length - 1], pt) <= 0) {
                        lower.pop()
                    }
                    lower.push(pt)
                }
                const upper = []
                for (let i = p.length - 1; i >= 0; i--) {
                    const pt = p[i]
                    while (upper.length >= 2 && cross(upper[upper.length - 2], upper[upper.length - 1], pt) <= 0) {
                        upper.pop()
                    }
                    upper.push(pt)
                }
                upper.pop()
                lower.pop()
                const hull = lower.concat(upper)
                return hull.length >= 3 ? hull : []
            }

            function _centroid(poly) {
                if (poly.length === 0) {
                    return QtPositioning.coordinate()
                }
                let lat = 0, lon = 0
                for (const c of poly) {
                    lat += c.latitude
                    lon += c.longitude
                }
                return QtPositioning.coordinate(lat / poly.length, lon / poly.length)
            }

            PlanMasterController {
                id: masterController
                Component.onCompleted: startStaticActiveVehicle(droneDelegate._vehicle)
            }

            Component.onCompleted: {
                _groupItem = groupComponent.createObject(root.map)
                if (_groupItem) {
                    root.map.addMapItemGroup(_groupItem)
                }
            }

            Component.onDestruction: {
                if (_groupItem) {
                    // remove the group before it is destroyed (QGC: otherwise crash on quit)
                    root.map.removeMapItemGroup(_groupItem)
                    _groupItem.destroy()
                    _groupItem = null
                }
            }

            Component {
                id: groupComponent

                MapItemGroup {
                    visible: droneDelegate._show

                    // covered area
                    MapPolygon {
                        path:           droneDelegate._hull
                        color:          Qt.rgba(droneDelegate._color.r, droneDelegate._color.g, droneDelegate._color.b, 0.14)
                        border.color:   droneDelegate._color
                        border.width:   2
                        z:              QGroundControl.zOrderMapItems - 1
                    }

                    // path
                    MapItemView {
                        model: droneDelegate._mc.simpleFlightPathSegments

                        delegate: MapPolyline {
                            line.width: 2
                            line.color: droneDelegate._color
                            z:          QGroundControl.zOrderWaypointLines
                            path:       object && object.coordinate1.isValid && object.coordinate2.isValid ? [ object.coordinate1, object.coordinate2 ] : []
                        }
                    }

                    // label
                    MapQuickItem {
                        coordinate:     droneDelegate._center
                        visible:        droneDelegate._center.isValid
                        anchorPoint.x:  sourceItem.width / 2
                        anchorPoint.y:  sourceItem.height / 2
                        z:              QGroundControl.zOrderMapItems + 1

                        sourceItem: Rectangle {
                            width:          planLabel.implicitWidth + ScreenTools.defaultFontPixelWidth * 1.2
                            height:         planLabel.implicitHeight + 4
                            radius:         height / 2
                            color:          droneDelegate._color
                            border.color:   "white"
                            border.width:   1

                            QGCLabel {
                                id:                 planLabel
                                anchors.centerIn:   parent
                                text:               qsTr("Rencana Drone %1").arg(droneDelegate._vehicle.id)
                                font.pointSize:     ScreenTools.smallFontPointSize
                                font.bold:          true
                                color:              DroneUtil.textColorFor(droneDelegate._vehicle.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
