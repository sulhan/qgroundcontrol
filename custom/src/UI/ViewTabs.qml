import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// "Terbang | Rencana" switch in the toolbar (replaces the logo drop-down for the two main views).
Rectangle {
    id:             control
    implicitWidth:  tabRow.implicitWidth + (_pad * 2)
    implicitHeight: _tabHeight + (_pad * 2)
    radius:         ScreenTools.defaultBorderRadius * 2
    color:          Qt.rgba(qgcPal.windowShade.r, qgcPal.windowShade.g, qgcPal.windowShade.b, 0.9)

    property bool planActive: false

    property real _pad:       2
    property real _tabHeight: Math.max(ScreenTools.defaultFontPixelHeight * 2, ScreenTools.minTouchPixels * 0.8)

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    function _go(plan) {
        if (plan === control.planActive) {
            return
        }
        if (mainWindow.allowViewSwitch()) {
            if (plan) {
                mainWindow.showPlanView()
            } else {
                mainWindow.showFlyView()
            }
        }
    }

    Row {
        id:               tabRow
        anchors.centerIn: parent
        spacing:          control._pad

        Repeater {
            model: [ { text: qsTr("Terbang"), plan: false }, { text: qsTr("Rencana"), plan: true } ]

            Rectangle {
                required property var modelData

                width:  Math.max(tabLabel.implicitWidth + ScreenTools.defaultFontPixelWidth * 3, ScreenTools.defaultFontPixelWidth * 9)
                height: control._tabHeight
                radius: ScreenTools.defaultBorderRadius * 1.6
                color:  _selected ? IteragriTheme.primary : "transparent"

                property bool _selected: modelData.plan === control.planActive

                QGCLabel {
                    id:               tabLabel
                    anchors.centerIn: parent
                    text:             modelData.text
                    font.bold:        true
                    color:            parent._selected ? "white" : qgcPal.text
                }

                QGCMouseArea {
                    anchors.fill: parent
                    onClicked:    control._go(modelData.plan)
                }
            }
        }
    }
}
