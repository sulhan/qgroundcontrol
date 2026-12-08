// ITERAGRI override of QGroundControl src/FlyView/FlyViewBottomRightRowLayout.qml (base: Stable_V5.1 8229b89).
//
// The bottom-right telemetry box becomes a full-width strip along the bottom of Fly view:
//   [ mission profile values (tank, flow, payload, ...) | QGC telemetry values | instrument ]
// The QGC telemetry values are the stock TelemetryValuesBar, so they stay configurable
// (right click / long press to edit) exactly as in QGC.

import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlyView

import Iteragri.UI

Item {
    id:             _strip
    // FlyViewWidgetLayer anchors us bottom/right; we stretch to the left edge (past the video PIP).
    anchors.left:       parent ? parent.left : undefined
    anchors.leftMargin: _leftInset
    implicitHeight: Math.max(stripBack.height, instrumentPanel.visible ? instrumentPanel.height : 0)
    height:         implicitHeight

    // Assigned by FlyViewWidgetLayer (as on the stock RowLayout)
    property real spacing: ScreenTools.defaultFontPixelWidth

    property var  _profiles: QGroundControl.corePlugin.profiles
    property var  _status:   _profiles ? _profiles.activeStatus : null
    property real _leftInset: (typeof parentToolInsets !== "undefined" && parentToolInsets) ? parentToolInsets.bottomEdgeLeftInset : 0
    property real _pad:      ScreenTools.defaultFontPixelWidth * 0.6

    QGCPalette { id: stripPal; colorGroupEnabled: true }

    Rectangle {
        id:             stripBack
        anchors.left:   parent.left
        anchors.right:  instrumentPanel.visible ? instrumentPanel.left : parent.right
        anchors.rightMargin: instrumentPanel.visible ? _strip.spacing : 0
        anchors.bottom: parent.bottom
        height:         Math.max(profileCells.implicitHeight, telemetryBar.implicitHeight) + _strip._pad * 2
        radius:         ScreenTools.defaultBorderRadius * 3
        color:          Qt.rgba(stripPal.window.r, stripPal.window.g, stripPal.window.b, 0.92)
        border.color:   stripPal.windowShadeDark
        border.width:   1

        QGCFlickable {
            anchors.fill:       parent
            anchors.margins:    _strip._pad
            contentWidth:       stripRow.implicitWidth
            contentHeight:      height
            flickableDirection: Flickable.HorizontalFlick
            clip:               true

            Row {
                id:      stripRow
                height:  parent.height
                spacing: _strip._pad

                ProfileCells {
                    id:                     profileCells
                    anchors.verticalCenter: parent.verticalCenter
                    status:                 _strip._status
                    visible:                _strip._status !== null && _strip._status !== undefined
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width:                  1
                    height:                 parent.height * 0.8
                    color:                  stripPal.windowShadeDark
                    visible:                profileCells.visible
                }

                TelemetryValuesBar {
                    id:                     telemetryBar
                    anchors.verticalCenter: parent.verticalCenter
                    extraWidth:             0
                    settingsGroup:          factValueGrid.telemetryBarSettingsGroup
                    specificVehicleForCard: null // Tracks active vehicle
                }
            }
        }
    }

    FlyViewInstrumentPanel {
        id:             instrumentPanel
        anchors.right:  parent.right
        anchors.bottom: parent.bottom
        visible:        QGroundControl.corePlugin.options.flyView.showInstrumentPanel && _showSingleVehicleUI
    }
}
