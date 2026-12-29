import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// One numbered step of a calibration (Aircraft > Kalibrasi): title, instructions, then the
/// step's own controls (children). state: "" open, "ok" done, "warn" needs attention.
Rectangle {
    id:             step
    implicitHeight: col.implicitHeight + _pad * 2
    radius:         ScreenTools.defaultFontPixelHeight * 0.45
    color:          IteragriTheme.card
    border.width:   1
    border.color:   stepState === "ok" ? IteragriTheme.greenDark : (stepState === "warn" ? IteragriTheme.amberDark : IteragriTheme.border)

    property int    number: 1
    property string title
    property string text
    property string stepState: ""
    default property alias content: body.data

    readonly property real _pad: ScreenTools.defaultFontPixelWidth * 1.4

    ColumnLayout {
        id:                 col
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.margins:    step._pad
        spacing:            ScreenTools.defaultFontPixelHeight * 0.4

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth

            Rectangle {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.5
                Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 1.5
                radius:                 height / 2
                color:                  step.stepState === "ok" ? IteragriTheme.greenDark
                                                                : (step.stepState === "warn" ? IteragriTheme.amberDark : IteragriTheme.primary)
                QGCLabel {
                    anchors.centerIn:   parent
                    text:               step.stepState === "ok" ? "✓" : step.number
                    color:              "white"
                    font.bold:          true
                }
            }
            QGCLabel {
                Layout.fillWidth:   true
                text:               step.title
                font.bold:          true
                font.pointSize:     ScreenTools.mediumFontPointSize
                color:              IteragriTheme.navy
                wrapMode:           Text.WordWrap
            }
        }

        QGCLabel {
            Layout.fillWidth:   true
            text:               step.text
            wrapMode:           Text.WordWrap
            visible:            text !== ""
            color:              IteragriTheme.navy
        }

        ColumnLayout {
            id:                 body
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelHeight * 0.4
        }
    }
}
