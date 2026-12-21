import QtQuick
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import QGroundControl.PlanView

/// Map visuals for TreeSprayComplexItem (spraying tree by tree):
///  - numbered tree markers (selected one highlighted, purple edge = tank expected to run empty there)
///  - route home -> trees in order (thin orange)
///  - while the item is being edited, a toolbar above the map:
///      Ketuk peta   on/off: each tap on the map adds a tree (panning still works)
///      Track        adds a tree at the active drone (its height + downward radar = canopy height)
///      Hapus terakhir, Urutkan rute (shortest order from home)
///    The selected tree can be dragged to a new place.
Item {
    id: _root

    property var  map
    property var  vehicle
    property bool interactive: true

    signal clicked(int sequenceNumber)

    property var  _missionItem: object
    property bool _currentItem: object.isCurrentItem
    property bool _editing:     _currentItem && interactive
    property int  _rev:         _missionItem.treesRevision

    readonly property color _treeColor:    "#2e9e44"
    readonly property color _selColor:     "#ffc844"
    readonly property color _refillColor:  "#8e44ad"
    readonly property color _transitColor: "#ff9f1a"

    // ---- Track: the active drone ----
    property var  _trackVehicle:    QGroundControl.multiVehicleManager.activeVehicle
    property bool _trackPositionOk: _trackVehicle !== null && !!_trackVehicle.coordinate && _trackVehicle.coordinate.isValid
    property var  _trackStatus:     QGroundControl.corePlugin.profiles ? QGroundControl.corePlugin.profiles.activeStatus : null
    property real _trackRelAlt:     _relAltOf(_trackVehicle)
    property real _trackAgl:        (_trackStatus && typeof _trackStatus.groundDistance === "number") ? _trackStatus.groundDistance : -1

    /// shown by PlanEditToolbar
    property string _instructionText: {
        if (_missionItem.addMode) {
            return qsTr("Ketuk peta di tiap pohon.")
        }
        if (!_trackPositionOk) {
            return qsTr("Pohon: Ketuk peta, atau Track dengan drone terhubung.")
        }
        if (!isFinite(_trackRelAlt)) {
            return qsTr("Track: tinggi drone belum terbaca (pohon tetap ditambah, tinggi dari Tinggi pohon)")
        }
        let t = qsTr("Track: tinggi %1 m").arg(_trackRelAlt.toLocaleString(Qt.locale(), "f", 1))
        t += _trackAgl >= 0 ? qsTr(", radar %1 m").arg(_trackAgl.toLocaleString(Qt.locale(), "f", 1))
                            : (_trackVehicle.flying ? qsTr(", tanpa radar") : qsTr(", di darat"))
        return t
    }

    /// Height of v above home [m]: altitudeRelative, or AMSL altitude minus home AMSL
    function _relAltOf(v) {
        if (!v) {
            return NaN
        }
        const f = v.altitudeRelative
        if (f && typeof f.rawValue === "number" && isFinite(f.rawValue)) {
            return f.rawValue
        }
        const c = v.coordinate
        const h = v.homePosition
        if (c && h && c.isValid && h.isValid && isFinite(c.altitude) && isFinite(h.altitude)) {
            return c.altitude - h.altitude
        }
        return NaN
    }

    function _addFromVehicle() {
        if (_trackPositionOk) {
            _missionItem.addTreeFromVehicle(_trackVehicle.coordinate, _trackRelAlt, _trackAgl, _trackVehicle.flying === true)
        }
    }

    on_EditingChanged: _updateTools()
    Component.onCompleted: {
        objMgr.createObjects([ routeComponent ], map, true /* parentObjectIsMap */)
        _updateTools()
    }
    Component.onDestruction: {
        _missionItem.addMode = false
        objMgr.destroyObjects()
        toolMgr.destroyObjects()
        tapMgr.destroyObjects()
    }

    function _updateTools() {
        if (_editing) {
            if (toolMgr.empty) {
                toolMgr.createObject(toolbarComponent, map)
            }
        } else {
            toolMgr.destroyObjects()
            _missionItem.addMode = false
        }
    }

    Connections {
        target: _missionItem
        function onAddModeChanged(on) {
            if (on && tapMgr.empty) {
                tapMgr.createObject(tapComponent, map)
            } else if (!on) {
                tapMgr.destroyObjects()
            }
        }
    }

    QGCDynamicObjectManager { id: objMgr }
    QGCDynamicObjectManager { id: toolMgr }
    QGCDynamicObjectManager { id: tapMgr }

    // ---- trees ------------------------------------------------------------------------
    Instantiator {
        model: _missionItem.treeCount

        delegate: MapQuickItem {
            id:            treeItem
            required property int index
            property var   tree:     { _root._rev; return _root._missionItem.tree(index) }
            property bool  selected: index === _root._missionItem.selectedTree

            coordinate:    tree.coordinate
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height / 2
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems + (selected ? 3 : 1)

            sourceItem: Rectangle {
                width:        Math.max(ScreenTools.defaultFontPixelHeight * 1.5, numLabel.contentWidth + ScreenTools.defaultFontPixelWidth)
                height:       ScreenTools.defaultFontPixelHeight * 1.5
                radius:       height / 2
                color:        treeItem.selected ? _selColor : (treeItem.tree.dose > 0 ? _treeColor : "#7f8c8d")
                border.color: treeItem.tree.refill ? _refillColor : "white"
                border.width: treeItem.tree.refill ? 3 : 1.5

                QGCLabel {
                    id:               numLabel
                    anchors.centerIn: parent
                    text:             index + 1
                    color:            treeItem.selected ? "#0d3b53" : "white"
                    font.bold:        true
                    font.pointSize:   ScreenTools.smallFontPointSize
                }

                // tap: select (and make the item current); drag the selected tree to move it
                MouseArea {
                    anchors.fill:    parent
                    preventStealing: true
                    drag.target:     (_root._editing && treeItem.selected) ? treeItem : null
                    property bool _moved: false
                    onPositionChanged: {
                        if (drag.active) {
                            _moved = true
                        }
                    }
                    onClicked: {
                        _root._missionItem.selectedTree = index
                        if (!_root._currentItem) {
                            _root.clicked(_root._missionItem.sequenceNumber)
                        }
                    }
                    onReleased: {
                        if (_moved) {
                            _moved = false
                            const p = treeItem.mapToItem(_root.map, treeItem.anchorPoint.x, treeItem.anchorPoint.y)
                            _root._missionItem.moveTree(index, _root.map.toCoordinate(Qt.point(p.x, p.y), false))
                        }
                    }
                }
            }
        }

        onObjectAdded:   (index, object) => map.addMapItem(object)
        onObjectRemoved: (index, object) => map.removeMapItem(object)
    }

    // ---- route --------------------------------------------------------------------------
    Component {
        id: routeComponent

        MapPolyline {
            line.color: _transitColor
            line.width: 1.5
            opacity:    _root.opacity * 0.9
            path:       { _root._rev; return _missionItem.routePath }
            z:          QGroundControl.zOrderMapItems - 2
        }
    }

    // ---- tap to add (panning still works: TapHandler, no MouseArea) ----------------------
    Component {
        id: tapComponent

        Item {
            anchors.fill: map
            z:            QGroundControl.zOrderMapItems + 1

            TapHandler {
                onTapped: (eventPoint) => {
                    _missionItem.addTreeAt(map.toCoordinate(eventPoint.position, false /* clipToViewPort */))
                }
            }
        }
    }

    // ---- toolbar while editing ------------------------------------------------------------
    Component {
        id: toolbarComponent

        PlanEditToolbar {
            anchors.horizontalCenter:       map.left
            anchors.horizontalCenterOffset: map.centerViewport.left + (map.centerViewport.width / 2)
            y:                              map.centerViewport.top
            availableWidth:                 map.centerViewport.width

            QGCButton {
                _horizontalPadding: 0
                text:               _missionItem.addMode ? qsTr("Selesai ketuk") : qsTr("Ketuk peta")
                checkable:          true
                checked:            _missionItem.addMode
                onClicked:          _missionItem.addMode = !_missionItem.addMode
            }
            QGCButton {
                _horizontalPadding: 0
                text:               qsTr("Track: tambah pohon (%1)").arg(_missionItem.treeCount)
                enabled:            _trackPositionOk
                onClicked:          _addFromVehicle()
            }
            QGCButton {
                _horizontalPadding: 0
                text:               qsTr("Hapus terakhir")
                enabled:            _missionItem.treeCount > 0
                onClicked:          _missionItem.removeLastTree()
            }
            QGCButton {
                _horizontalPadding: 0
                text:               qsTr("Urutkan rute")
                enabled:            _missionItem.treeCount > 2
                onClicked:          _missionItem.optimizeOrder()
            }
        }
    }
}
