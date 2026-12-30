import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Button of the shell pages. variant: "primary" | "success" | "secondary" | "ghost" | "danger"
Rectangle {
    id:             control
    implicitWidth:  Math.max(contentRow.implicitWidth + _hPad * 2, _minWidth)
    implicitHeight: Math.max(ScreenTools.defaultFontPixelHeight * (large ? 3 : 2.4), ScreenTools.minTouchPixels * 0.85)
    radius:         height * 0.22
    opacity:        enabled ? 1 : 0.45
    color:          _fill()
    border.width:   variant === "secondary" ? 1 : 0
    border.color:   IteragriTheme.border

    property string text
    property string iconSource
    property string variant:    "primary"
    property bool   large:      false
    property real   _hPad:      ScreenTools.defaultFontPixelWidth * (large ? 2.5 : 1.6)
    property real   _minWidth:  ScreenTools.defaultFontPixelWidth * (large ? 16 : 8)

    signal clicked

    function _fill() {
        const down = mouse.pressed
        switch (variant) {
        case "success":   return down ? IteragriTheme.greenDark : IteragriTheme.green
        case "secondary": return down ? IteragriTheme.border : IteragriTheme.card
        case "ghost":     return down ? Qt.rgba(0.09, 0.47, 0.66, 0.12) : "transparent"
        case "danger":    return down ? "#a83434" : IteragriTheme.red
        default:          return down ? IteragriTheme.navy : IteragriTheme.primary
        }
    }

    function _textColor() {
        switch (variant) {
        case "success":   return IteragriTheme.navy
        case "secondary": return IteragriTheme.navy
        case "ghost":     return IteragriTheme.primary
        default:          return "white"
        }
    }

    RowLayout {
        id:                 contentRow
        anchors.centerIn:   parent
        spacing:            ScreenTools.defaultFontPixelWidth * 0.8

        QGCColoredImage {
            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * (control.large ? 1.4 : 1.15)
            Layout.preferredHeight: Layout.preferredWidth
            source:                 control.iconSource
            color:                  control._textColor()
            visible:                control.iconSource !== ""
        }

        QGCLabel {
            text:           control.text
            font.bold:      true
            font.pointSize: control.large ? ScreenTools.mediumFontPointSize : ScreenTools.defaultFontPointSize
            color:          control._textColor()
        }
    }

    QGCMouseArea {
        id:             mouse
        anchors.fill:   parent
        onClicked:      control.clicked()
    }
}
