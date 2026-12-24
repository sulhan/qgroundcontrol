import QtQuick
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import QGroundControl.PlanView

/// Map visuals for SprayComplexItem:
///  - editable field polygon (green) and obstacle polygons (red), one editable at a time
///  - route: transit legs (thin orange) and spray legs (thick green)
///  - predicted refill points (purple "R1", "R2", ...)
///  - heights saved with Track (brown "20,0 m" = flight height there, relative home), in "Ikuti track" mode
Item {
    id: _root

    property var  map
    property var  vehicle
    property bool interactive: true

    signal clicked(int sequenceNumber)

    property var  _missionItem:      object
    property var  _fieldPolygon:     object.fieldPolygon
    property bool _currentItem:      object.isCurrentItem
    property int  _selectedObstacle: object.selectedObstacle

    readonly property color _fieldColor:    "#2e9e44"
    readonly property color _obstacleColor: "#d93025"
    readonly property color _sprayColor:    "#33d17a"
    readonly property color _transitColor:  "#ff9f1a"
    readonly property color _refillColor:   "#8e44ad"
    readonly property color _heightColor:   "#7a4b1e"

    // ----- field polygon (toolbar Polygon / Square / Track appears when interactive) -
    FieldPolygonVisuals {
        id:              fieldVisuals
        mapControl:      map
        mapPolygon:      _fieldPolygon
        squareAreaM2:    3000           // Square = 0.3 ha
        elevationItem:   _missionItem   // Track also records the heights (Ikuti track)
        interactive:     _currentItem && _root.interactive && _selectedObstacle < 0
        borderWidth:     2
        borderColor:     _fieldColor
        interiorColor:   _fieldColor
        interiorOpacity: 0.12 * _root.opacity
    }

    // ----- obstacle polygons -----------------------------------------------------
    Instantiator {
        model: _missionItem.obstacles

        delegate: FieldPolygonVisuals {
            parent:          _root
            mapControl:      map
            mapPolygon:      object
            squareAreaM2:    100        // Square = 10 x 10 m no-spray zone
            interactive:     _currentItem && _root.interactive && index === _selectedObstacle
            borderWidth:     2
            borderColor:     _obstacleColor
            interiorColor:   _obstacleColor
            interiorOpacity: (index === _selectedObstacle ? 0.45 : 0.3) * _root.opacity
        }
    }

    // ----- spray legs (one polyline per lane piece) ------------------------------
    Instantiator {
        model: _missionItem.sprayLegs

        delegate: MapPolyline {
            line.color: _sprayColor
            line.width: _currentItem ? 4 : 3
            opacity:    _root.opacity
            path:       modelData
            z:          QGroundControl.zOrderMapItems - 1
        }

        onObjectAdded:   (index, object) => map.addMapItem(object)
        onObjectRemoved: (index, object) => map.removeMapItem(object)
    }

    // ----- predicted refill points ------------------------------------------------
    Instantiator {
        model: _missionItem.refillPoints

        delegate: MapQuickItem {
            coordinate:    modelData
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height / 2
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems + 1

            sourceItem: Rectangle {
                width:        refillLabel.contentWidth + ScreenTools.defaultFontPixelWidth
                height:       ScreenTools.defaultFontPixelHeight * 1.2
                radius:       height / 2
                color:        _refillColor
                border.color: "white"
                border.width: 1

                QGCLabel {
                    id:               refillLabel
                    anchors.centerIn: parent
                    text:             "R" + (index + 1)
                    color:            "white"
                    font.pointSize:   ScreenTools.smallFontPointSize
                }
            }
        }

        onObjectAdded:   (index, object) => map.addMapItem(object)
        onObjectRemoved: (index, object) => map.removeMapItem(object)
    }

    // ----- heights recorded with Track ("Ikuti track") ------------------------------
    Instantiator {
        model: _missionItem.followTrack ? _missionItem.elevationPoints : []

        delegate: MapQuickItem {
            coordinate:    modelData.coordinate
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height + ScreenTools.defaultFontPixelHeight * 0.3
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems + 1

            sourceItem: Rectangle {
                width:        heightLabel.contentWidth + ScreenTools.defaultFontPixelWidth
                height:       ScreenTools.defaultFontPixelHeight * 1.15
                radius:       height * 0.3
                color:        _heightColor
                border.color: "white"
                border.width: 1

                QGCLabel {
                    id:               heightLabel
                    anchors.centerIn: parent
                    text:             modelData.alt.toLocaleString(Qt.locale(), "f", 1) + " m"   // flight height at the point
                    color:            "white"
                    font.pointSize:   ScreenTools.smallFontPointSize
                }
            }
        }

        onObjectAdded:   (index, object) => map.addMapItem(object)
        onObjectRemoved: (index, object) => map.removeMapItem(object)
    }

    // ----- whole route (transit legs show through between the spray legs) ---------
    Component {
        id: routeComponent

        MapPolyline {
            line.color: _transitColor
            line.width: 1.5
            opacity:    _root.opacity * 0.9
            path:       _missionItem.routePath
            z:          QGroundControl.zOrderMapItems - 2
        }
    }

    // ----- entry / exit markers -----------------------------------------------------
    Component {
        id: entryPointComponent

        MapQuickItem {
            anchorPoint.x: sourceItem.anchorPointX
            anchorPoint.y: sourceItem.anchorPointY
            coordinate:    _missionItem.coordinate
            visible:       _fieldPolygon.isValid && _missionItem.routePath.length > 0
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems + 2

            sourceItem: MissionItemIndexLabel {
                index:     _missionItem.sequenceNumber
                checked:   _currentItem
                label:     qsTr("Masuk")
                onClicked: _root.clicked(_missionItem.sequenceNumber)
            }
        }
    }

    Component {
        id: exitPointComponent

        MapQuickItem {
            anchorPoint.x: sourceItem.anchorPointX
            anchorPoint.y: sourceItem.anchorPointY
            coordinate:    _missionItem.exitCoordinate
            visible:       _fieldPolygon.isValid && _missionItem.routePath.length > 0
            opacity:       _root.opacity
            z:             QGroundControl.zOrderMapItems + 2

            sourceItem: MissionItemIndexLabel {
                index:     _missionItem.lastSequenceNumber
                checked:   _currentItem
                label:     qsTr("Keluar")
                onClicked: _root.clicked(_missionItem.sequenceNumber)
            }
        }
    }

    QGCDynamicObjectManager { id: objMgr }

    Component.onCompleted:   objMgr.createObjects([ routeComponent, entryPointComponent, exitPointComponent ], map, true /* parentObjectIsMap */)
    Component.onDestruction: objMgr.destroyObjects()
}
