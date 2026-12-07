import QtQuick

import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlyView
import QGroundControl.FlightMap

import Agri.Controls

/// Fly view overlay of the agri build (replaces the stock FlyViewCustomLayer.qml):
///  - bottom-left: agri status of the active vehicle with refill / resume actions
///  - top-centre:  fleet panel when more than one vehicle is connected
///  - top-centre:  SITL / test connection panel while no vehicle is connected
///  - map:         breakpoint markers ("Henti #id") where each drone stopped spraying
Item {
    id: _root

    property var parentToolInsets               ///< Screen real estate already used by QGC
    property var totalToolInsets:   _toolInsets ///< Insets including our panels
    property var mapControl

    property var  _agri:         QGroundControl.corePlugin.agri
    property var  _activeStatus: _agri ? _agri.activeStatus : null
    property int  _vehicleCount: QGroundControl.multiVehicleManager.vehicles.count
    property real _toolsMargin:  ScreenTools.defaultFontPixelWidth * 0.75

    QGCToolInsets {
        id:                     _toolInsets
        leftEdgeTopInset:       parentToolInsets.leftEdgeTopInset
        leftEdgeCenterInset:    parentToolInsets.leftEdgeCenterInset
        leftEdgeBottomInset:    statusPanel.visible ? Math.max(parentToolInsets.leftEdgeBottomInset, statusPanel.x + statusPanel.width) : parentToolInsets.leftEdgeBottomInset
        rightEdgeTopInset:      parentToolInsets.rightEdgeTopInset
        rightEdgeCenterInset:   parentToolInsets.rightEdgeCenterInset
        rightEdgeBottomInset:   parentToolInsets.rightEdgeBottomInset
        topEdgeLeftInset:       parentToolInsets.topEdgeLeftInset
        topEdgeCenterInset:     fleetPanel.visible ? Math.max(parentToolInsets.topEdgeCenterInset, fleetPanel.y + fleetPanel.height)
                                                   : (sitlPanel.visible ? Math.max(parentToolInsets.topEdgeCenterInset, sitlPanel.y + sitlPanel.height)
                                                                        : parentToolInsets.topEdgeCenterInset)
        topEdgeRightInset:      parentToolInsets.topEdgeRightInset
        bottomEdgeLeftInset:    statusPanel.visible ? Math.max(parentToolInsets.bottomEdgeLeftInset, _root.height - statusPanel.y) : parentToolInsets.bottomEdgeLeftInset
        bottomEdgeCenterInset:  parentToolInsets.bottomEdgeCenterInset
        bottomEdgeRightInset:   parentToolInsets.bottomEdgeRightInset
    }

    AgriStatusPanel {
        id:                     statusPanel
        anchors.left:           parent.left
        anchors.bottom:         parent.bottom
        anchors.leftMargin:     parentToolInsets.leftEdgeBottomInset + _toolsMargin
        anchors.bottomMargin:   parentToolInsets.bottomEdgeLeftInset + _toolsMargin
        status:                 _activeStatus
        visible:                _activeStatus !== null
    }

    AgriFleetPanel {
        id:                         fleetPanel
        anchors.top:                parent.top
        anchors.topMargin:          parentToolInsets.topEdgeCenterInset + _toolsMargin
        anchors.horizontalCenter:   parent.horizontalCenter
        agriManager:                _agri
        stateColorFn:               statusPanel.stateColor
        visible:                    _agri !== null && _vehicleCount > 1
    }

    SitlConnectPanel {
        id:                         sitlPanel
        anchors.top:                parent.top
        anchors.topMargin:          parentToolInsets.topEdgeCenterInset + _toolsMargin
        anchors.horizontalCenter:   parent.horizontalCenter
        agriManager:                _agri
        visible:                    _agri !== null && _vehicleCount === 0
    }

    // ---- breakpoint markers on the map -------------------------------------------
    Instantiator {
        model: _agri ? _agri.statuses : null

        delegate: MapQuickItem {
            property var st: object

            coordinate:    st.breakpointCoordinate
            visible:       st.hasBreakpoint && st.breakpointCoordinate.isValid
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height
            z:             QGroundControl.zOrderMapItems + 3

            sourceItem: Rectangle {
                width:        bpLabel.contentWidth + ScreenTools.defaultFontPixelWidth
                height:       ScreenTools.defaultFontPixelHeight * 1.3
                radius:       ScreenTools.defaultFontPixelWidth / 2
                color:        "#d93025"
                border.color: "white"
                border.width: 1

                QGCLabel {
                    id:               bpLabel
                    anchors.centerIn: parent
                    color:            "white"
                    font.pointSize:   ScreenTools.smallFontPointSize
                    text:             qsTr("Henti #%1").arg(st.vehicleId)
                }
            }
        }

        onObjectAdded:   (index, object) => { if (mapControl) mapControl.addMapItem(object) }
        onObjectRemoved: (index, object) => { if (mapControl) mapControl.removeMapItem(object) }
    }
}
