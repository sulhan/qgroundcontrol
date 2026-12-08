import QtQuick
import QtQuick.Controls

import QGroundControl
import QGroundControl.Controls

/// Big round button on the right side of Fly view: Mulai / Jeda / Lanjut.
///
/// Uses the active mission profile action when it offers one (e.g. agri "Lanjut semprot"),
/// otherwise the standard QGC mission actions of the guided actions controller, which show
/// QGC's own slide-to-confirm in the toolbar.
Item {
    id:             control
    implicitWidth:  Math.max(_diameter, caption.implicitWidth + ScreenTools.defaultFontPixelWidth * 2)
    implicitHeight: _diameter + caption.implicitHeight + hint.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6
    visible:        _mode !== ""

    property var guidedController
    property var status: null

    property real _diameter: Math.max(ScreenTools.defaultFontPixelHeight * 5, ScreenTools.minTouchPixels * 1.6)

    // ---- what the button does now ---------------------------------------------------
    property var    _profileAction: status ? ProfileActions.find(status.actions, status.primaryActionId) : null
    property bool   _profileReady:  _profileAction !== null && _profileAction.enabled
    property var    _gc:            guidedController
    property string _mode: {
        if (_profileReady)                          return "profile"
        if (!_gc)                                   return ""
        if (_gc.showResumeMission)                  return "resumeMission"
        if (_gc.showStartMission)                   return "startMission"
        if (_gc.showContinueMission)                return "continueMission"
        if (_gc.showPause)                          return "pause"
        return ""
    }
    property string _actionId: _mode === "profile" ? _profileAction.id : (_mode === "pause" ? "pause" : "play")
    property string _text: {
        switch (_mode) {
        case "profile":         return _profileAction.text
        case "resumeMission":   return qsTr("Lanjut misi")
        case "startMission":    return qsTr("Mulai")
        case "continueMission": return qsTr("Lanjut")
        case "pause":           return qsTr("Jeda")
        }
        return ""
    }
    property string _icon: _mode === "profile" ? _profileAction.icon
                                               : (_mode === "pause" ? "/iteragri/icons/pause.svg" : "/iteragri/icons/play.svg")
    property bool   _needsHold: _mode === "profile" && _profileAction.confirm === IteragriTheme.confirmHold
    property real   _holdProgress: 0

    function _activate() {
        switch (_mode) {
        case "profile":
            if (_needsHold) {
                status.triggerAction(_profileAction.id)
            } else {
                ProfileActions.run(control, status, _profileAction)
            }
            break
        case "resumeMission":   _gc.confirmAction(_gc.actionResumeMission); break
        case "startMission":    _gc.confirmAction(_gc.actionStartMission); break
        case "continueMission": _gc.confirmAction(_gc.actionContinueMission); break
        case "pause":           _gc.confirmAction(_gc.actionPause); break
        }
    }

    Rectangle {
        id:                       circle
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top:              parent.top
        width:                    control._diameter
        height:                   width
        radius:                   width / 2
        color:                    IteragriTheme.actionColor(control._actionId)
        border.color:             "white"
        border.width:             Math.max(2, width * 0.05)
        scale:                    mouseArea.pressed ? 0.94 : 1.0

        Behavior on scale { NumberAnimation { duration: 80 } }

        QGCColoredImage {
            anchors.centerIn: parent
            width:            parent.width * 0.42
            height:           width
            source:           control._icon
            color:            IteragriTheme.navy
            sourceSize.width: width
            mipmap:           true
        }

        // Hold progress ring
        Canvas {
            id:           ring
            anchors.fill: parent
            visible:      control._needsHold && control._holdProgress > 0
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.lineWidth = Math.max(3, width * 0.07)
                ctx.strokeStyle = IteragriTheme.navy
                ctx.beginPath()
                ctx.arc(width / 2, height / 2, width / 2 - ctx.lineWidth, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * control._holdProgress)
                ctx.stroke()
            }
        }

        QGCMouseArea {
            id:           mouseArea
            anchors.fill: parent

            onPressed: {
                if (control._needsHold) {
                    control._holdProgress = 0
                    holdTimer.start()
                }
            }
            onReleased: {
                holdTimer.stop()
                control._holdProgress = 0
                ring.requestPaint()
            }
            onCanceled: {
                holdTimer.stop()
                control._holdProgress = 0
                ring.requestPaint()
            }
            onClicked: {
                if (!control._needsHold) {
                    control._activate()
                }
            }
        }
    }

    Timer {
        id:       holdTimer
        interval: 30
        repeat:   true
        onTriggered: {
            control._holdProgress = Math.min(1, control._holdProgress + interval / 1500)
            ring.requestPaint()
            if (control._holdProgress >= 1) {
                stop()
                control._holdProgress = 0
                ring.requestPaint()
                control._activate()
            }
        }
    }

    Rectangle {
        id:                       captionBack
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top:              circle.bottom
        anchors.topMargin:        ScreenTools.defaultFontPixelHeight * 0.3
        width:                    caption.implicitWidth + ScreenTools.defaultFontPixelWidth * 1.5
        height:                   caption.implicitHeight + 4
        radius:                   ScreenTools.defaultBorderRadius
        color:                    IteragriTheme.panel

        QGCLabel {
            id:               caption
            anchors.centerIn: parent
            text:             control._text
            font.bold:        true
            color:            IteragriTheme.navy
        }
    }

    QGCLabel {
        id:                       hint
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top:              captionBack.bottom
        anchors.topMargin:        2
        text:                     control._needsHold ? qsTr("tahan untuk konfirmasi") : (control._mode !== "profile" ? qsTr("geser di bar atas") : "")
        font.pointSize:           ScreenTools.smallFontPointSize
        color:                    IteragriTheme.navy
        style:                    Text.Outline
        styleColor:               "white"
        visible:                  text !== ""
    }
}
