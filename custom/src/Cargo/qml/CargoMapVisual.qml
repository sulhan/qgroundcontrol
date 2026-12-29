import QtQuick
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import QGroundControl.PlanView

import Iteragri.UI

/// Map visuals for CargoComplexItem: route A -> points, thin line back to A, markers "B" or 1, 2, ...
/// with the action under them, and the places of a formation around the launch point and the last
/// point. While the item is edited: a tap on the map adds a point in add mode, the selected marker
/// can be dragged, and a small toolbar shows what to do.
Item {
    id: _root

    property var  map
    property var  vehicle
    property bool interactive: true

    signal clicked(int sequenceNumber)

    property var  _missionItem: object
    property bool _currentItem: object.isCurrentItem
    property bool _editing:     _currentItem && interactive
    property int  _rev:         _missionItem.pointsRevision
    property bool _ab:          _missionItem.routeMode === 1
    property var  _fleet:       QGroundControl.corePlugin.cargo.fleet

    readonly property color _routeColor:  "#ff9f1a"
    readonly property color _passColor:   "#5f7f91"
    readonly property color _dropColor:   "#1679a8"
    readonly property color _selColor:    "#ffc844"

    /// shown by PlanEditToolbar
    property string _instructionText: {
        if (_missionItem.addMode) {
            return _ab ? qsTr("Ketuk peta: tujuan (B)") : qsTr("Ketuk peta untuk menambah titik")
        }
        return _ab ? qsTr("Geser penanda B untuk memindahkan") : qsTr("Ketuk titik untuk memilih, geser untuk memindahkan")
    }

    readonly property var _path: { _rev; return _missionItem.routePath }

    function _actionText(action) {
        const h = (f) => f.rawValue.toLocaleString(Qt.locale("id_ID"), "f", f.rawValue % 1 === 0 ? 0 : 1)
        switch (action) {
        case 1: return qsTr("Lepas")
        case 2: return qsTr("Turun %1 m, lepas").arg(h(_missionItem.releaseHeight))
        case 3: return qsTr("Mendarat")
        case 4: return qsTr("Winch %1 m").arg(h(_missionItem.winchHeight))
        }
        return ""
    }

    on_EditingChanged: _updateTools()
    Component.onCompleted: {
        objMgr.createObjects([ routeComponent, returnComponent, launchComponent ], map, true /* parentObjectIsMap */)
        _updateTools()
        _updateTap()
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
    function _updateTap() {
        if (_missionItem.addMode && tapMgr.empty) {
            tapMgr.createObject(tapComponent, map)
        } else if (!_missionItem.addMode) {
            tapMgr.destroyObjects()
        }
    }

    Connections {
        target: _missionItem
        function onAddModeChanged(on) { _root._updateTap() }
    }

    QGCDynamicObjectManager { id: objMgr }
    QGCDynamicObjectManager { id: toolMgr }
    QGCDynamicObjectManager { id: tapMgr }

    // ---- points ------------------------------------------------------------------------
    Instantiator {
        model: _missionItem.pointCount

        delegate: MapQuickItem {
            id:            pointItem
            required property int index
            property var   pt:       { _root._rev; return _root._missionItem.point(index) }
            property bool  selected: index === _root._missionItem.selectedPoint
            property bool  _canDrag: _root._editing && (_root._ab || selected)

            coordinate:    pt.coordinate
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: marker.height / 2
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems + (selected ? 3 : 1)

            property Item marker: sourceItem.markerItem

            sourceItem: Item {
                property Item markerItem: markerRect
                width:  Math.max(markerRect.width, labelRect.width)
                height: markerRect.height + labelRect.height + 2

                Rectangle {
                    id:             markerRect
                    anchors.horizontalCenter: parent.horizontalCenter
                    width:          Math.max(ScreenTools.defaultFontPixelHeight * 1.8, numLabel.contentWidth + ScreenTools.defaultFontPixelWidth)
                    height:         ScreenTools.defaultFontPixelHeight * 1.8
                    radius:         height / 2
                    color:          pointItem.selected ? _selColor : (pointItem.pt.action > 0 ? _dropColor : _passColor)
                    border.color:   "white"
                    border.width:   2

                    QGCLabel {
                        id:                 numLabel
                        anchors.centerIn:   parent
                        text:               _root._ab ? "B" : pointItem.index + 1
                        color:              pointItem.selected ? "#0d3b53" : "white"
                        font.bold:          true
                    }

                    MouseArea {
                        anchors.fill:    parent
                        preventStealing: true
                        drag.target:     pointItem._canDrag ? pointItem : null
                        property bool _moved: false
                        onPositionChanged: if (drag.active) _moved = true
                        onClicked: {
                            _root._missionItem.selectedPoint = pointItem.index
                            if (!_root._currentItem) {
                                _root.clicked(_root._missionItem.sequenceNumber)
                            }
                        }
                        onReleased: {
                            if (_moved) {
                                _moved = false
                                const p = pointItem.mapToItem(_root.map, pointItem.anchorPoint.x, pointItem.anchorPoint.y)
                                _root._missionItem.movePoint(pointItem.index, _root.map.toCoordinate(Qt.point(p.x, p.y), false))
                            }
                        }
                    }
                }

                Rectangle {
                    id:             labelRect
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top:    markerRect.bottom
                    anchors.topMargin: 2
                    width:          visible ? actionLabel.contentWidth + ScreenTools.defaultFontPixelWidth * 1.2 : 0
                    height:         visible ? actionLabel.contentHeight + 4 : 0
                    radius:         height / 2
                    color:          IteragriTheme.navy
                    visible:        pointItem.pt.action > 0

                    QGCLabel {
                        id:                 actionLabel
                        anchors.centerIn:   parent
                        text:               { _root._missionItem.releaseHeight.rawValue; return _root._actionText(pointItem.pt.action) }
                        color:              "white"
                        font.pointSize:     ScreenTools.smallFontPointSize
                    }
                }
            }
        }

        onObjectAdded:   (index, object) => map.addMapItem(object)
        onObjectRemoved: (index, object) => map.removeMapItem(object)
    }

    // ---- A: above QGC's own launch marker ------------------------------------------------
    Component {
        id: launchComponent

        MapQuickItem {
            coordinate:    _root._path.length > 1 ? _root._path[0] : QtPositioning.coordinate()
            visible:       _root._path.length > 1
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height * 1.7
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems

            sourceItem: Rectangle {
                width:          ScreenTools.defaultFontPixelHeight * 1.8
                height:         width
                radius:         width / 2
                color:          "#2e9e44"
                border.color:   "white"
                border.width:   2
                QGCLabel { anchors.centerIn: parent; text: "A"; color: "white"; font.bold: true }
            }
        }
    }

    // ---- places of the formation at A and at the last point ------------------------------
    Instantiator {
        model: {
            if (!_missionItem.formation || _fleet.mode !== 1 || _path.length < 2) {
                return []
            }
            void(_fleet.count + _fleet.spacing + _fleet.heading + (_fleet.autoHeading ? 1 : 0))
            const pmc = _missionItem.masterController
            const places = []
            const centers = [ _path[0], _path[_path.length - 1] ]
            for (const c of centers) {
                const s = _fleet.slotsAround(pmc, c)
                for (let i = 1; i < s.length; i++) {
                    places.push({ coord: s[i], slot: i + 1 })
                }
            }
            return places
        }

        delegate: MapQuickItem {
            required property var modelData
            coordinate:    modelData.coord
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height / 2
            opacity:       _root.opacity * 0.9
            z:             QGroundControl.zOrderMapItems

            sourceItem: Rectangle {
                width:          ScreenTools.defaultFontPixelHeight * 1.3
                height:         width
                radius:         width / 2
                color:          "white"
                border.color:   _routeColor
                border.width:   2
                QGCLabel { anchors.centerIn: parent; text: modelData.slot; color: "#0d3b53"; font.pointSize: ScreenTools.smallFontPointSize; font.bold: true }
            }
        }

        onObjectAdded:   (index, object) => map.addMapItem(object)
        onObjectRemoved: (index, object) => map.removeMapItem(object)
    }

    // ---- route --------------------------------------------------------------------------
    Component {
        id: routeComponent

        MapPolyline {
            line.color: _routeColor
            line.width: 3
            opacity:    _root.opacity
            path:       _root._path
            z:          QGroundControl.zOrderMapItems - 2
        }
    }
    Component {
        id: returnComponent

        MapPolyline {
            line.color: "white"
            line.width: 1.5
            opacity:    _root.opacity * 0.8
            path:       { _root._rev; return _root._missionItem.returnsHome && _root._path.length > 2 ? [ _root._path[_root._path.length - 1], _root._path[0] ] : [] }
            z:          QGroundControl.zOrderMapItems - 3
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
                    _missionItem.addPoint(map.toCoordinate(eventPoint.position, false /* clipToViewPort */))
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
                text:               _missionItem.addMode ? qsTr("Selesai") : (_root._ab ? qsTr("Pilih B di peta") : qsTr("Tambah titik"))
                checkable:          true
                checked:            _missionItem.addMode
                onClicked:          _missionItem.addMode = !_missionItem.addMode
            }
            QGCButton {
                _horizontalPadding: 0
                visible:            !_root._ab
                text:               qsTr("Hapus terakhir")
                enabled:            _missionItem.pointCount > 0
                onClicked:          _missionItem.removePoint(_missionItem.pointCount - 1)
            }
        }
    }
}
