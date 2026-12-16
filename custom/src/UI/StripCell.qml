import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// One value of the bottom telemetry strip: small caps label, big value + unit, optional meter.
Item {
    id:             control
    implicitWidth:  Math.max(labelText.implicitWidth, valueRow.implicitWidth, ScreenTools.defaultFontPixelWidth * (compact ? 5 : 7)) + _hPad * 2
    implicitHeight: col.implicitHeight + _vPad * 2

    property string label
    property string iconSource          ///< optional small icon before the label
    property string value
    property string unit
    property int    level:   0      ///< MissionVehicleStatus::Level
    property real   meter:   -1     ///< 0..1, < 0 = no bar
    property bool   compact: false
    property bool   showSeparator: true

    property real _hPad: ScreenTools.defaultFontPixelWidth * (compact ? 0.6 : 1.0)
    property real _vPad: ScreenTools.defaultFontPixelHeight * (compact ? 0.15 : 0.3)

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    Rectangle {
        anchors.left:           parent.left
        anchors.verticalCenter: parent.verticalCenter
        width:                  1
        height:                 parent.height * 0.7
        color:                  qgcPal.windowShadeDark
        visible:                control.showSeparator
    }

    ColumnLayout {
        id:               col
        anchors.left:     parent.left
        anchors.leftMargin: control._hPad
        anchors.verticalCenter: parent.verticalCenter
        spacing:          0

        Row {
            id:         labelText
            spacing:    ScreenTools.defaultFontPixelWidth * 0.4

            QGCColoredImage {
                anchors.verticalCenter: parent.verticalCenter
                width:                  ScreenTools.defaultFontPixelHeight * 0.9
                height:                 width
                source:                 control.iconSource
                color:                  qgcPal.text
                opacity:                0.75
                visible:                control.iconSource !== ""
            }
            QGCLabel {
                text:           control.label.toUpperCase()
                font.pointSize: ScreenTools.smallFontPointSize
                font.bold:      true
                opacity:        0.75
                color:          qgcPal.text
            }
        }

        Row {
            id:      valueRow
            spacing: ScreenTools.defaultFontPixelWidth * 0.4

            QGCLabel {
                id:             valueText
                text:           control.value
                font.pointSize: control.compact ? ScreenTools.mediumFontPointSize : ScreenTools.largeFontPointSize
                font.bold:      true
                color:          IteragriTheme.levelColor(control.level, qgcPal.text)
            }
            QGCLabel {
                anchors.baseline: valueText.baseline
                text:             control.unit
                font.pointSize:   ScreenTools.smallFontPointSize
                opacity:          0.75
                color:            qgcPal.text
                visible:          text !== ""
            }
        }

        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: Math.max(3, ScreenTools.defaultFontPixelHeight * 0.25)
            radius:                 height / 2
            color:                  qgcPal.windowShadeDark
            visible:                control.meter >= 0

            Rectangle {
                width:  parent.width * Math.max(0, Math.min(1, control.meter))
                height: parent.height
                radius: parent.radius
                color:  IteragriTheme.levelColor(control.level, IteragriTheme.primary)
            }
        }
    }
}
