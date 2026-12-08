import QtQuick

import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlyView
import QGroundControl.FlightMap

import Agri.Controls
import Iteragri.UI

/// Fly view overlay of Iteragri (replaces the stock FlyViewCustomLayer.qml):
///  - left (next to the tool strip): fleet panel when 2+ vehicles are connected
///  - right, vertically centred:     big Mulai / Jeda / Lanjut button
///  - top centre:                     SITL / test connection panel while no vehicle is connected
///  - map:                            agri breakpoint markers ("Henti #id")
/// The mission profile values live in the bottom strip (FlyViewBottomRightRowLayout override)
/// and the profile status pill in the toolbar (FlyViewToolBar override).
Item {
    id: _root

    property var parentToolInsets               ///< Screen real estate already used by QGC
    property var totalToolInsets:   _toolInsets ///< Insets including our panels
    property var mapControl

    property var  _profiles:     QGroundControl.corePlugin.profiles
    property var  _agri:         QGroundControl.corePlugin.agri
    property int  _vehicleCount: QGroundControl.multiVehicleManager.vehicles.count
    property real _toolsMargin:  ScreenTools.defaultFontPixelWidth * 0.75

    QGCToolInsets {
        id:                     _toolInsets
        leftEdgeTopInset:       fleetPanel.visible ? Math.max(parentToolInsets.leftEdgeTopInset, fleetPanel.x + fleetPanel.width) : parentToolInsets.leftEdgeTopInset
        leftEdgeCenterInset:    fleetPanel.visible ? Math.max(parentToolInsets.leftEdgeCenterInset, fleetPanel.x + fleetPanel.width) : parentToolInsets.leftEdgeCenterInset
        leftEdgeBottomInset:    parentToolInsets.leftEdgeBottomInset
        rightEdgeTopInset:      parentToolInsets.rightEdgeTopInset
        rightEdgeCenterInset:   bigButton.visible ? Math.max(parentToolInsets.rightEdgeCenterInset, _root.width - bigButton.x) : parentToolInsets.rightEdgeCenterInset
        rightEdgeBottomInset:   parentToolInsets.rightEdgeBottomInset
        topEdgeLeftInset:       parentToolInsets.topEdgeLeftInset
        topEdgeCenterInset:     sitlPanel.visible ? Math.max(parentToolInsets.topEdgeCenterInset, sitlPanel.y + sitlPanel.height) : parentToolInsets.topEdgeCenterInset
        topEdgeRightInset:      parentToolInsets.topEdgeRightInset
        bottomEdgeLeftInset:    parentToolInsets.bottomEdgeLeftInset
        bottomEdgeCenterInset:  parentToolInsets.bottomEdgeCenterInset
        bottomEdgeRightInset:   parentToolInsets.bottomEdgeRightInset
    }

    // ---- fleet panel (multi-drone) ---------------------------------------------------
    FleetPanel {
        id:             fleetPanel
        x:              parentToolInsets.leftEdgeTopInset + _toolsMargin
        y:              parentToolInsets.topEdgeCenterInset + _toolsMargin   // below the map scale
        width:          Math.min(implicitWidth, _root.width * 0.4)
        maxHeight:      _root.height - y - parentToolInsets.bottomEdgeCenterInset - _toolsMargin
        visible:        _vehicleCount > 1 && !QGroundControl.videoManager.fullScreen
    }

    // ---- big action button ------------------------------------------------------------
    BigActionButton {
        id:                 bigButton
        anchors.right:      parent.right
        anchors.rightMargin: _toolsMargin
        y: {
            var top    = parentToolInsets.topEdgeRightInset + _toolsMargin
            var bottom = _root.height - parentToolInsets.bottomEdgeRightInset - _toolsMargin
            return Math.max(top, top + (bottom - top - height) / 2)
        }
        guidedController:   globals.guidedControllerFlyView
        status:             _profiles ? _profiles.activeStatus : null
    }

    // ---- SITL / test connections while no vehicle is connected -----------------------
    SitlConnectPanel {
        id:                         sitlPanel
        anchors.top:                parent.top
        anchors.topMargin:          parentToolInsets.topEdgeCenterInset + _toolsMargin
        anchors.horizontalCenter:   parent.horizontalCenter
        sitl:                       QGroundControl.corePlugin.sitl
        visible:                    QGroundControl.corePlugin.sitl !== undefined && QGroundControl.corePlugin.sitl !== null && _vehicleCount === 0
    }

    // ---- agri breakpoint markers on the map ---------------------------------------------
    Instantiator {
        model: _agri ? _agri.statuses : null

        delegate: MapQuickItem {
            property var st: object

            coordinate:    st.breakpointCoordinate
            visible:       st.hasBreakpoint && st.breakpointCoordinate.isValid
            anchorPoint.x: sourceItem.width / 2
            anchorPoint.y: sourceItem.height
            z:             QGroundControl.zOrderMapItems + 3

            sourceItem: Item {
                width:  Math.max(bpLabel.contentWidth + ScreenTools.defaultFontPixelWidth * 1.2, ScreenTools.defaultFontPixelHeight * 1.6)
                height: ScreenTools.defaultFontPixelHeight * 2.4

                Rectangle {
                    id:           bpBack
                    width:        parent.width
                    height:       ScreenTools.defaultFontPixelHeight * 1.4
                    radius:       height / 2
                    color:        IteragriTheme.amber
                    border.color: "white"
                    border.width: 1.5

                    QGCLabel {
                        id:               bpLabel
                        anchors.centerIn: parent
                        color:            IteragriTheme.navy
                        font.bold:        true
                        font.pointSize:   ScreenTools.smallFontPointSize
                        text:             qsTr("Henti #%1").arg(st.vehicleId)
                    }
                }
                // pointer
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top:              bpBack.bottom
                    width:                    2
                    height:                   parent.height - bpBack.height
                    color:                    IteragriTheme.navy
                }
            }
        }

        onObjectAdded:   (index, object) => { if (mapControl) mapControl.addMapItem(object) }
        onObjectRemoved: (index, object) => { if (mapControl) mapControl.removeMapItem(object) }
    }
}
