import QtQuick

import QGroundControl
import QGroundControl.Controls

/// Wide button confirmed by pressing and holding it: the background fills while held, the
/// action runs when it is full. Used for fleet actions (one tap never starts several drones).
Rectangle {
    id: control
    implicitHeight: column.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.7
    implicitWidth:  column.implicitWidth + ScreenTools.defaultFontPixelWidth * 2
    radius:         ScreenTools.defaultBorderRadius * 2
    color:          enabled ? baseColor : "#cfd8dc"
    border.color:   enabled ? Qt.darker(baseColor, 1.25) : "#b0bec5"
    border.width:   1
    opacity:        enabled ? 1.0 : 0.7

    property string text
    property string subText
    property int    holdMs:    1500
    property color  baseColor: IteragriTheme.green
    property color  textColor: IteragriTheme.navy

    signal activated()

    property real _progress: 0

    // fill while held
    Rectangle {
        anchors.left:   parent.left
        anchors.top:    parent.top
        anchors.bottom: parent.bottom
        width:          parent.width * control._progress
        radius:         parent.radius
        color:          Qt.darker(control.baseColor, 1.35)
        visible:        control._progress > 0
    }

    Column {
        id:                 column
        anchors.centerIn:   parent
        width:              parent.width - ScreenTools.defaultFontPixelWidth * 2
        spacing:            0

        QGCLabel {
            width:              parent.width
            horizontalAlignment: Text.AlignHCenter
            text:               control.text
            font.bold:          true
            color:              control.textColor
            elide:              Text.ElideRight
        }
        QGCLabel {
            width:              parent.width
            horizontalAlignment: Text.AlignHCenter
            text:               control.subText
            visible:            text !== ""
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              control.textColor
            wrapMode:           Text.WordWrap
        }
    }

    QGCMouseArea {
        anchors.fill:   parent
        enabled:        control.enabled
        onPressed: {
            control._progress = 0
            timer.start()
        }
        onReleased: { timer.stop(); control._progress = 0 }
        onCanceled: { timer.stop(); control._progress = 0 }
    }

    Timer {
        id:       timer
        interval: 30
        repeat:   true
        onTriggered: {
            control._progress = Math.min(1, control._progress + interval / control.holdMs)
            if (control._progress >= 1) {
                stop()
                control._progress = 0
                control.activated()
            }
        }
    }
}
