import QtQuick
import QtQuick.Controls

import QGroundControl
import QGroundControl.Controls

/// Big round button on the right side of Fly view: Mulai / Jeda / Lanjut.
///
/// Uses the active mission profile action when it offers one (e.g. agri "Lanjut semprot"),
/// otherwise the standard QGC mission actions of the guided actions controller, which show
/// QGC's own slide-to-confirm in the toolbar.
///
/// Below the circle a card names the action and the drone it goes to, says in one line what
/// will happen, and how to confirm. The ring around the circle has the drone's colour.
Item {
    id:             control
    implicitWidth:  Math.max(_diameter + _ringWidth * 2, captionBack.width)
    implicitHeight: _diameter + _ringWidth * 2 + captionBack.height + ScreenTools.defaultFontPixelHeight * 0.4
    visible:        _mode !== ""

    property var guidedController
    property var status: null

    property real _diameter: Math.max(ScreenTools.defaultFontPixelHeight * 5, ScreenTools.minTouchPixels * 1.6)
    property real _ringWidth: Math.max(3, _diameter * 0.07)
    property real _cardWidth: ScreenTools.defaultFontPixelWidth * 22

    property var  _vehicle:  QGroundControl.multiVehicleManager.activeVehicle
    property bool _multi:    QGroundControl.multiVehicleManager.vehicles.count > 1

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
        case "startMission":    return qsTr("Mulai misi")
        case "continueMission": return qsTr("Lanjut")
        case "pause":           return qsTr("Jeda")
        }
        return ""
    }
    property string _icon: _mode === "profile" ? _profileAction.icon
                                               : (_mode === "pause" ? "/iteragri/icons/pause.svg" : "/iteragri/icons/play.svg")
    // what happens, in one line
    property string _effect: {
        switch (_mode) {
        case "profile":
            switch (_profileAction.id) {
            case "resume":          return qsTr("Terbang ke titik henti, lalu lanjut menyemprot")
            case "pause":           return qsTr("Drone berhenti dan diam di tempat")
            case "refill":          return qsTr("Pulang untuk isi ulang tangki")
            case "clearBreakpoint": return qsTr("Hapus titik lanjut semprot")
            }
            return _profileAction.confirmText !== undefined ? _profileAction.confirmText : ""
        case "resumeMission":   return qsTr("Rencana di drone diatur ulang mulai titik terakhir; lalu tekan Mulai misi")
        case "startMission":    return qsTr("Arm, lepas landas, lalu jalankan rencana yang sudah di-upload")
        case "continueMission": return qsTr("Lanjutkan rencana (mode AUTO)")
        case "pause":           return qsTr("Drone berhenti dan diam di tempat")
        }
        return ""
    }
    // Lanjut misi is held too: QGC's confirmAction(actionResumeMission) does nothing (QGC resumes
    // only from its "Flight Plan complete" dialog, which Iteragri does not show)
    property bool   _needsHold: (_mode === "profile" && _profileAction.confirm === IteragriTheme.confirmHold)
                                || _mode === "resumeMission"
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
        case "resumeMission":   _gc.executeAction(_gc.actionResumeMission, null, null); break     // after the hold
        case "startMission":    _gc.confirmAction(_gc.actionStartMission); break
        case "continueMission": _gc.confirmAction(_gc.actionContinueMission); break
        case "pause":           _gc.confirmAction(_gc.actionPause); break
        }
    }

    // ring in the colour of the drone the action goes to
    Rectangle {
        anchors.centerIn:   circle
        width:              circle.width + control._ringWidth * 2
        height:             width
        radius:             width / 2
        color:              control._vehicle ? DroneUtil.colorFor(control._vehicle.id) : "transparent"
        scale:              circle.scale
    }

    Rectangle {
        id:                       circle
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top:              parent.top
        anchors.topMargin:        control._ringWidth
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

    // action, drone, effect, how to confirm
    Rectangle {
        id:                       captionBack
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top:              circle.bottom
        anchors.topMargin:        control._ringWidth + ScreenTools.defaultFontPixelHeight * 0.3
        width:                    control._cardWidth
        height:                   captionColumn.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6
        radius:                   ScreenTools.defaultBorderRadius
        color:                    Qt.rgba(1, 1, 1, 0.94)
        border.color:             IteragriTheme.border
        border.width:             1

        Column {
            id:                 captionColumn
            anchors.left:       parent.left
            anchors.right:      parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins:    ScreenTools.defaultFontPixelWidth * 0.7
            spacing:            1

            QGCLabel {
                id:                 caption
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               control._text + (control._multi && control._vehicle ? qsTr(" · Drone %1").arg(control._vehicle.id) : "")
                font.bold:          true
                wrapMode:           Text.WordWrap
                color:              IteragriTheme.navy
            }
            QGCLabel {
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               control._effect
                visible:            text !== ""
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                color:              IteragriTheme.navy
            }
            QGCLabel {
                id:                 hint
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               control._needsHold ? qsTr("Tahan tombol 1,5 detik untuk konfirmasi")
                                                       : (control._mode !== "profile" ? qsTr("Tekan, lalu geser slider konfirmasi di bar atas ↑") : "")
                visible:            text !== ""
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                font.italic:        true
                color:              IteragriTheme.textMuted
            }
        }
    }
}
