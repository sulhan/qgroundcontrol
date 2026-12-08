import QtQuick
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlightMap
import QGroundControl.PlanView

import Iteragri.UI

/// Map visuals for CargoComplexItem: draggable "C" marker (standard QGC mission item
/// indicator) plus a label with the delivery method under it.
MissionItemMapVisualBase {
    id: _root

    indicatorComponent: indicatorComponent

    property int _method: _missionItem.method.rawValue

    function _methodText() {
        switch (_method) {
        case 0:  return qsTr("Antar: mendarat & lepas")
        case 1:  return qsTr("Antar: winch %1 m").arg(_missionItem.winchLength.rawValue)
        default: return qsTr("Antar: lepas di udara")
        }
    }

    Component {
        id: indicatorComponent

        MissionItemIndicator {
            coordinate:     _missionItem.coordinate
            visible:        _missionItem.specifiesCoordinate
            z:              QGroundControl.zOrderMapItems
            missionItem:    _missionItem
            sequenceNumber: _missionItem.sequenceNumber
            onClicked:      if (_root.interactive) _root.clicked(_missionItem.sequenceNumber)
            opacity:        _root.opacity
        }
    }

    // Method label under the marker
    MapQuickItem {
        id:            labelItem
        coordinate:    _missionItem.coordinate
        visible:       _missionItem.specifiesCoordinate
        anchorPoint.x: sourceItem.width / 2
        anchorPoint.y: -ScreenTools.defaultFontPixelHeight
        z:             QGroundControl.zOrderMapItems - 1
        opacity:       _root.opacity

        sourceItem: Rectangle {
            width:        methodLabel.contentWidth + ScreenTools.defaultFontPixelWidth * 1.2
            height:       methodLabel.contentHeight + 4
            radius:       height / 2
            color:        _missionItem.planError === "" ? IteragriTheme.navy : IteragriTheme.red
            border.color: "white"
            border.width: 1

            QGCLabel {
                id:               methodLabel
                anchors.centerIn: parent
                text:             _root._methodText()
                color:            "white"
                font.pointSize:   ScreenTools.smallFontPointSize
            }
        }

        Component.onCompleted: {
            if (_root.map) {
                _root.map.addMapItem(labelItem)
            }
        }
    }

    Component.onDestruction: {
        if (_root.map) {
            _root.map.removeMapItem(labelItem)
        }
    }
}
