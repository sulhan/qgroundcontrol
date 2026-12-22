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
    /// on a dark see-through background (Fly view strip): white text with a soft shadow
    property bool   dark:    false

    property color _text:      dark ? "#ffffff" : qgcPal.text
    property color _soft:      dark ? "#d9e9f2" : qgcPal.text
    property int   _style:     dark ? Text.Raised : Text.Normal
    property color _styleColor: Qt.rgba(0, 0, 0, 0.55)

    property real _hPad: ScreenTools.defaultFontPixelWidth * (compact ? 0.6 : 1.0)
    property real _vPad: ScreenTools.defaultFontPixelHeight * (compact ? 0.15 : 0.3)

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    Rectangle {
        anchors.left:           parent.left
        anchors.verticalCenter: parent.verticalCenter
        width:                  1
        height:                 parent.height * 0.7
        color:                  control.dark ? Qt.rgba(1, 1, 1, 0.2) : qgcPal.windowShadeDark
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
                color:                  control._soft
                opacity:                control.dark ? 0.9 : 0.75
                visible:                control.iconSource !== ""
            }
            QGCLabel {
                text:           control.label.toUpperCase()
                font.pointSize: ScreenTools.smallFontPointSize
                font.bold:      true
                opacity:        control.dark ? 0.9 : 0.75
                color:          control._soft
                style:          control._style
                styleColor:     control._styleColor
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
                color:          control.dark ? IteragriTheme.levelColorOnDark(control.level, control._text)
                                             : IteragriTheme.levelColor(control.level, qgcPal.text)
                style:          control._style
                styleColor:     control._styleColor
            }
            QGCLabel {
                anchors.baseline: valueText.baseline
                text:             control.unit
                font.pointSize:   ScreenTools.smallFontPointSize
                opacity:          control.dark ? 0.9 : 0.75
                color:            control._soft
                style:            control._style
                styleColor:       control._styleColor
                visible:          text !== ""
            }
        }

        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: Math.max(3, ScreenTools.defaultFontPixelHeight * 0.25)
            radius:                 height / 2
            color:                  control.dark ? Qt.rgba(1, 1, 1, 0.22) : qgcPal.windowShadeDark
            visible:                control.meter >= 0

            Rectangle {
                width:  parent.width * Math.max(0, Math.min(1, control.meter))
                height: parent.height
                radius: parent.radius
                color:  control.dark ? IteragriTheme.levelColorOnDark(control.level, IteragriTheme.brand)
                                     : IteragriTheme.levelColor(control.level, IteragriTheme.primary)
            }
        }
    }
}
