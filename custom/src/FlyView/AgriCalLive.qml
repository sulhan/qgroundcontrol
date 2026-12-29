import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Live reading of the sensor being calibrated (Aircraft > Kalibrasi): big value, unit, what it
/// means and where it comes from.
Rectangle {
    id:             live
    implicitHeight: row.implicitHeight + ScreenTools.defaultFontPixelHeight
    radius:         ScreenTools.defaultFontPixelHeight * 0.45
    color:          IteragriTheme.navy

    property string label
    property string value:  "-"
    property string unit
    property string detail
    property string source
    property color  valueColor: "white"

    RowLayout {
        id:                     row
        anchors.left:           parent.left
        anchors.right:          parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin:     ScreenTools.defaultFontPixelWidth * 1.5
        anchors.rightMargin:    ScreenTools.defaultFontPixelWidth * 1.5
        spacing:                ScreenTools.defaultFontPixelWidth * 1.5

        ColumnLayout {
            spacing: 0
            QGCLabel {
                text:           live.label
                color:          "#b9d7e6"
                font.pointSize: ScreenTools.smallFontPointSize
                font.bold:      true
            }
            RowLayout {
                spacing: ScreenTools.defaultFontPixelWidth * 0.6
                QGCLabel {
                    text:           live.value
                    color:          live.valueColor
                    font.bold:      true
                    font.pointSize: ScreenTools.largeFontPointSize * 1.3
                }
                QGCLabel {
                    Layout.alignment:   Qt.AlignBottom
                    text:               live.unit
                    color:              "#b9d7e6"
                    visible:            text !== ""
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth:   true
            spacing:            2
            QGCLabel {
                Layout.fillWidth:   true
                text:               live.detail
                color:              "white"
                wrapMode:           Text.WordWrap
                visible:            text !== ""
            }
            QGCLabel {
                Layout.fillWidth:   true
                text:               live.source
                color:              "#b9d7e6"
                font.pointSize:     ScreenTools.smallFontPointSize
                wrapMode:           Text.WordWrap
                visible:            text !== ""
            }
        }
    }
}
