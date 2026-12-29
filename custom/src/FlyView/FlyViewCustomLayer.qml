import QtQuick

import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlyView
import QGroundControl.FlightMap

import Iteragri.UI
import Iteragri.Cargo

/// Fly view overlay of Iteragri (replaces the stock FlyViewCustomLayer.qml):
///  - left (next to the tool strip): fleet panel when 2+ vehicles are connected
///  - right, vertically centred:     big round button: starts and confirms every action
///  - top centre:                     no-fly zone notice (FC restart, waits for landing)
///  - bottom centre, cargo page:     formation bar, gripper / winch panel
///  - map:                            agri breakpoint markers ("Henti #id")
/// The mission values live in the data strip under the toolbar and the status pill in the
/// toolbar (FlyViewToolBar override). Connections are picked from the toolbar drone list.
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
        topEdgeCenterInset:     parentToolInsets.topEdgeCenterInset
        topEdgeRightInset:      parentToolInsets.topEdgeRightInset
        bottomEdgeLeftInset:    parentToolInsets.bottomEdgeLeftInset
        bottomEdgeCenterInset:  cargoColumn.visible ? Math.max(parentToolInsets.bottomEdgeCenterInset, _root.height - cargoColumn.y) : parentToolInsets.bottomEdgeCenterInset
        bottomEdgeRightInset:   parentToolInsets.bottomEdgeRightInset
    }

    // ---- fleet panel (multi-drone) ---------------------------------------------------
    FleetPanel {
        id:             fleetPanel
        x:              parentToolInsets.leftEdgeTopInset + _toolsMargin
        y:              parentToolInsets.topEdgeCenterInset + _toolsMargin   // below the map scale
        width:          Math.min(implicitWidth, _root.width * 0.4)
        maxHeight:      _root.height - y - parentToolInsets.bottomEdgeCenterInset - _toolsMargin
        visible:        _vehicleCount > 1 && !QGroundControl.videoManager.fullScreen && !_lifting
    }

    // ---- cargo page: formation, gripper and winch -----------------------------------------
    property var  _lift:      QGroundControl.corePlugin.cargo ? QGroundControl.corePlugin.cargo.lift : null
    /// several drones carry one load: only the actions of CargoLiftBar, which are for all of them
    property bool _lifting:   _lift !== null && _lift.flying
    property bool _cargoPage: mainWindow.currentMission === "cargo" && !QGroundControl.videoManager.fullScreen

    Column {
        id:                         cargoColumn
        anchors.horizontalCenter:   parent.horizontalCenter
        anchors.bottom:             parent.bottom
        anchors.bottomMargin:       _toolsMargin * 2
        spacing:                    _toolsMargin
        visible:                    _cargoPage || _lifting

        CargoFormationBar {
            anchors.horizontalCenter: parent.horizontalCenter
        }
        CargoLiftBar {
            anchors.horizontalCenter: parent.horizontalCenter
        }
        CargoControlPanel {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !_lift || !_lift.active
            status: _cargoPage && _profiles ? _profiles.activeStatus : null
        }
    }

    // ---- no-fly zones of the active drone: restart FC / waits for landing ----------------
    NoFlyNotice {
        anchors.horizontalCenter:   parent.horizontalCenter
        y:                          parentToolInsets.topEdgeCenterInset + _toolsMargin
        maxWidth:                   _root.width * 0.6
    }

    // ---- big action button ------------------------------------------------------------
    BigActionButton {
        id:                 bigButton
        anchors.right:      parent.right
        // left of QGC's value slider (altitude) while it is shown at the right edge
        anchors.rightMargin: _toolsMargin + (valueSlider && valueSlider.visible ? valueSlider.width : 0)
        y: {
            var top    = parentToolInsets.topEdgeRightInset + _toolsMargin
            var bottom = _root.height - parentToolInsets.bottomEdgeRightInset - _toolsMargin
            return Math.max(top, top + (bottom - top - height) / 2)
        }
        guidedController:   globals.guidedControllerFlyView
        status:             _profiles ? _profiles.activeStatus : null
        suppressed:         _lifting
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
