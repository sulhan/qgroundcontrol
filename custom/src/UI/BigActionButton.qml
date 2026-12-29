import QtQuick
import QtQuick.Controls

import QGroundControl
import QGroundControl.Controls

/// Big round button on the right side of Fly view: the one place where an action is started
/// and confirmed, by pressing and holding it. Always for the selected (active) drone.
///
/// What it does, first match:
///  1. an action waiting for confirmation: one picked in the tool strip or on the map (Mendarat,
///     Pulang, Jeda, Lepas landas, Terbang ke titik, ...; QGC's own hold button in the toolbar is
///     hidden) or a profile action from the tool strip (agri "Refill sekarang"). A "Batal" link
///     drops it; selecting another drone drops it too.
///  2. the profile action of the drone (agri "Lanjut semprot" after a refill, "Jeda" while spraying)
///  3. the standard mission actions: Lanjut misi (QGC resume, only without a profile script),
///     Mulai misi, Lanjut, Jeda. "Mulai misi" (from the first item) is never offered while the
///     profile holds an unfinished plan (refill, breakpoint): then only "Lanjut semprot".
///  4. greyed, no action: what the drone waits for (agri "Menunggu isi ulang tangki")
///
/// Below the circle a card names the action and the drone, says in one line what will happen,
/// and how long to hold. The ring around the circle has the drone's colour.
Item {
    id:             control
    implicitWidth:  Math.max(_diameter + _ringWidth * 2, captionBack.width)
    implicitHeight: _diameter + _ringWidth * 2 + captionBack.height + ScreenTools.defaultFontPixelHeight * 0.4
    visible:        _mode !== "" && !suppressed

    property var guidedController
    property var status: null
    /// true: no action of a single drone now (multi-lift under way)
    property bool suppressed: false

    /// QGC's value slider (altitude for Lepas landas / Jeda / Ubah ketinggian / Terbang ke titik). It
    /// covers the right edge while visible: FlyViewCustomLayer moves the button left of it.
    readonly property var valueSlider: _confirm ? _confirm.guidedValueSlider : null

    property real _diameter:  Math.max(ScreenTools.defaultFontPixelHeight * 5, ScreenTools.minTouchPixels * 1.6)
    property real _ringWidth: Math.max(3, _diameter * 0.07)
    property real _cardWidth: ScreenTools.defaultFontPixelWidth * 24

    property var  _vehicle:  QGroundControl.multiVehicleManager.activeVehicle
    property bool _multi:    QGroundControl.multiVehicleManager.vehicles ? QGroundControl.multiVehicleManager.vehicles.count > 1 : false
    property var  _gc:       guidedController

    // ---- pending confirmations -----------------------------------------------------------
    property var  _confirm:       _gc ? _gc.confirmDialog : null           // GuidedActionConfirm (hidden)
    property bool _guidedPending: _confirm ? _confirm.visible === true : false
    property int  _guidedAction:  _guidedPending ? _confirm.action : -1
    /// profile action picked in the tool strip, live (null when it is no longer enabled)
    property var  _pendingProfile: {
        if (!status || ProfileActions.pendingStatus !== status || !ProfileActions.pendingAction) {
            return null
        }
        var a = ProfileActions.find(status.actions, ProfileActions.pendingAction.id)
        return (a && a.enabled) ? a : null
    }

    // ---- profile / standard actions ------------------------------------------------------
    property var  _profileAction:  status ? ProfileActions.find(status.actions, status.primaryActionId) : null
    property bool _profileReady:   _profileAction !== null && _profileAction.enabled
    property bool _profileScript:  status ? status.telemetryAvailable : false
    property bool _startAllowed:   status ? status.missionStartAllowed : true
    /// cargo: no QGC "resume" (it cuts the mission at the last waypoint, in the middle of a delivery);
    /// Manual mode: no mission actions at all
    property bool _isCargo:        status ? status.moduleId === "cargo" : false
    property bool _missionActions: !_isCargo || _startAllowed
    property string _waitText:     status ? status.waitText : ""

    property string _mode: {
        if (_guidedPending)                                 return "guided"
        if (_pendingProfile)                                return "profilePending"
        if (_profileReady)                                  return "profile"
        if (_gc) {
            if (_gc.showResumeMission && !_profileScript && !_isCargo) return "resumeMission"
            if (_gc.showStartMission && _startAllowed)      return "startMission"
            if (_gc.showContinueMission && _missionActions) return "continueMission"
            if (_gc.showPause)                              return "pause"
        }
        if (_waitText !== "")                               return "wait"
        return ""
    }
    property bool _pending: _mode === "guided" || _mode === "profilePending"
    property bool _canHold: _mode !== "wait"

    /// { id, text, effect, icon } of what the button does now
    property var _info: {
        switch (_mode) {
        case "guided":          return _guidedInfo(_guidedAction)
        case "profilePending":  return _profileInfo(_pendingProfile)
        case "profile":         return _profileInfo(_profileAction)
        case "resumeMission":   return { id: "play", text: qsTr("Lanjut misi"), icon: "play",
                                         effect: qsTr("Rencana di drone diatur ulang mulai titik terakhir; lalu tahan lagi untuk Mulai misi") }
        case "startMission":    return { id: "play", text: qsTr("Mulai misi"), icon: "play",
                                         effect: qsTr("Arm, lepas landas, lalu jalankan rencana dari awal") }
        case "continueMission": return { id: "play", text: qsTr("Lanjut misi"), icon: "play",
                                         effect: qsTr("Lanjutkan rencana dari waypoint sekarang (AUTO)") }
        case "pause":           return { id: "pause", text: qsTr("Jeda"), icon: "pause",
                                         effect: qsTr("Drone berhenti dan diam di tempat") }
        case "wait":            return { id: "wait", text: _waitText, icon: "clock", effect: _waitEffect() }
        }
        return { id: "", text: "", effect: "", icon: "play" }
    }
    /// stopping is quicker to confirm than starting
    property int  _holdMs:       _info.id === "pause" ? 800 : 1500
    property real _holdProgress: 0

    function _waitEffect() {
        if (_waitText === qsTr("Menunggu isi ulang tangki")) {
            return qsTr("Lanjut semprot aktif setelah tangki terisi")
        }
        if (_waitText === qsTr("Misi selesai")) {
            return qsTr("Upload rencana baru untuk mulai lagi")
        }
        return ""
    }

    function _profileInfo(a) {
        if (!a) {
            return { id: "", text: "", effect: "", icon: "play" }
        }
        var effect = a.confirmText !== undefined ? a.confirmText : ""
        switch (a.id) {
        case "resume":          effect = qsTr("Terbang ke titik henti, lalu lanjut menyemprot"); break
        case "pause":           effect = qsTr("Drone berhenti dan diam di tempat"); break
        case "refill":          effect = qsTr("Simpan titik henti dan pulang untuk isi ulang tangki"); break
        case "clearBreakpoint": effect = qsTr("Titik henti dihapus, misi berikutnya mulai dari awal"); break
        }
        var icon = a.icon !== undefined && a.icon !== "" ? a.icon : "play"
        return { id: a.id, text: a.text, effect: effect, icon: icon }
    }

    /// Indonesian name and effect of a QGC guided action (GuidedActionsController codes)
    function _guidedInfo(code) {
        var g = _gc
        if (!g) {
            return { id: "", text: "", effect: "", icon: "play" }
        }
        switch (code) {
        case g.actionRTL:               return { id: "rtl",   icon: "home",     text: qsTr("Pulang (RTL)"),       effect: qsTr("Drone terbang kembali ke titik lepas landas lalu mendarat") }
        case g.actionLand:              return { id: "land",  icon: "land",     text: qsTr("Mendarat"),           effect: qsTr("Drone mendarat di posisi sekarang") }
        case g.actionTakeoff:           return { id: "takeoff", icon: "takeoff", text: qsTr("Lepas landas"),      effect: qsTr("Lepas landas lalu diam; atur ketinggian di slider kanan") }
        case g.actionArm:               return { id: "arm",   icon: "power",    text: qsTr("Arm"),                effect: qsTr("Motor siap berputar") }
        case g.actionForceArm:          return { id: "arm",   icon: "power",    text: qsTr("Paksa arm"),          effect: qsTr("PERINGATAN: melewati semua pemeriksaan keselamatan") }
        case g.actionDisarm:            return { id: "disarm", icon: "power",   text: qsTr("Disarm"),             effect: qsTr("Motor dimatikan") }
        case g.actionEmergencyStop:     return { id: "stop",  icon: "stop",     text: qsTr("STOP DARURAT"),       effect: qsTr("PERINGATAN: semua motor mati. Drone di udara akan jatuh.") }
        case g.actionChangeAlt:         return { id: "alt",   icon: "altitude", text: qsTr("Ubah ketinggian"),    effect: qsTr("Atur ketinggian baru di slider kanan") }
        case g.actionGoto:              return { id: "goto",  icon: "route",    text: qsTr("Terbang ke titik"),   effect: qsTr("Drone terbang ke titik di peta, pada ketinggian di slider kanan (relatif home)") }
        case g.actionSetWaypoint:       return { id: "wp",    icon: "waypoint", text: qsTr("Pindah waypoint"),    effect: qsTr("Misi lanjut dari waypoint %1").arg(_confirm.actionData) }
        case g.actionOrbit:             return { id: "orbit", icon: "route",    text: qsTr("Orbit"),              effect: qsTr("Drone mengitari titik yang dipilih") }
        case g.actionLandAbort:         return { id: "abort", icon: "takeoff",  text: qsTr("Batalkan pendaratan"), effect: qsTr("Hentikan urutan mendarat") }
        case g.actionStartMission:      return { id: "play",  icon: "play",     text: qsTr("Mulai misi"),         effect: qsTr("Arm, lepas landas, lalu jalankan rencana dari awal") }
        case g.actionContinueMission:   return { id: "play",  icon: "play",     text: qsTr("Lanjut misi"),        effect: qsTr("Lanjutkan rencana dari waypoint sekarang (AUTO)") }
        case g.actionResumeMission:     return { id: "play",  icon: "play",     text: qsTr("Lanjut misi"),        effect: qsTr("Rencana di drone diatur ulang mulai titik terakhir") }
        case g.actionResumeMissionUploadFail: return { id: "play", icon: "upload", text: qsTr("Ulangi upload lanjutan"), effect: qsTr("Upload rencana lanjutan gagal; tahan untuk mencoba lagi") }
        case g.actionPause:             return { id: "pause", icon: "pause",    text: qsTr("Jeda"),               effect: qsTr("Drone berhenti di posisi sekarang; ketinggian di slider kanan") }
        case g.actionMVPause:           return { id: "pause", icon: "pause",    text: qsTr("Jeda drone terpilih"), effect: qsTr("Semua drone yang dicentang berhenti di tempat") }
        case g.actionMVStartMission:    return { id: "play",  icon: "play",     text: qsTr("Mulai misi drone terpilih"), effect: qsTr("Semua drone yang dicentang lepas landas dan menjalankan rencananya") }
        case g.actionMVArm:             return { id: "arm",   icon: "power",    text: qsTr("Arm drone terpilih"), effect: qsTr("Motor drone yang dicentang siap berputar") }
        case g.actionMVDisarm:          return { id: "disarm", icon: "power",   text: qsTr("Disarm drone terpilih"), effect: qsTr("Motor drone yang dicentang dimatikan") }
        case g.actionROI:               return { id: "roi",   icon: "roi",      text: qsTr("Titik pandang (ROI)"), effect: qsTr("Drone menghadap titik yang dipilih") }
        case g.actionChangeSpeed:       return { id: "speed", icon: "speed-h",  text: qsTr("Ubah kecepatan"),     effect: qsTr("Atur kecepatan di slider kanan") }
        case g.actionSetHome:           return { id: "home",  icon: "home",     text: qsTr("Pindah home"),        effect: qsTr("Titik pulang (RTL) dipindah ke titik yang dipilih") }
        case g.actionSetEstimatorOrigin: return { id: "home", icon: "gps",      text: qsTr("Set origin"),         effect: qsTr("Titik yang dipilih menjadi origin estimator") }
        case g.actionSetFlightMode:     return { id: "mode",  icon: "settings", text: qsTr("Ganti mode"),         effect: qsTr("Mode terbang menjadi %1").arg(_confirm.actionData) }
        case g.actionChangeHeading:     return { id: "heading", icon: "route",  text: qsTr("Ubah arah hadap"),    effect: qsTr("Drone menghadap titik yang dipilih") }
        case g.actionChangeLoiterRadius: return { id: "radius", icon: "route",  text: qsTr("Ubah radius loiter"), effect: qsTr("Atur radius di peta") }
        }
        // anything else: QGC's own words
        return { id: "other", icon: "play", text: _confirm ? _confirm.title : "", effect: _confirm ? _confirm.message : "" }
    }

    function _iconSource(icon) {
        return icon.indexOf("/") >= 0 ? icon : "/iteragri/icons/" + icon + ".svg"
    }

    function _colorFor(id) {
        switch (id) {
        case "pause": case "release": case "rtl": case "land":  return IteragriTheme.amber
        case "stop": case "disarm":                             return "#e57373"
        case "wait":                                            return "#cfd8dc"
        }
        return IteragriTheme.green
    }

    function _activate() {
        switch (_mode) {
        case "guided":
            _confirmGuided()
            break
        case "profilePending":
            var id = _pendingProfile.id
            ProfileActions.cancelPending()
            status.triggerAction(id)
            break
        case "profile":
            status.triggerAction(_profileAction.id)
            break
        case "resumeMission":   _gc.executeAction(_gc.actionResumeMission, null, 0, false); break
        case "startMission":    _gc.executeAction(_gc.actionStartMission, null, 0, false); break
        case "continueMission": _gc.executeAction(_gc.actionContinueMission, null, 0, false); break
        case "pause":
            if (_vehicle) {
                _vehicle.pauseVehicle()
            }
            break
        }
    }

    /// Same as the hold button of GuidedActionConfirm (QGC), which is hidden
    function _confirmGuided() {
        var cd = _confirm
        cd.visible = false
        var sliderValue = 0
        var sliderShown = false
        if (cd.guidedValueSlider && cd.guidedValueSlider.visible) {
            sliderValue = cd.guidedValueSlider.getOutputValue()
            sliderShown = true
            cd.guidedValueSlider.visible = false
        }
        cd.hideTrigger = false
        var ok = false
        if (cd.action === _gc.actionGoto && sliderShown && QGroundControl.corePlugin.gotoLocationAtAltitude) {
            // Go to location with the height from the slider (QGC keeps the current height)
            var meters = QGroundControl.unitsConversion.appSettingsVerticalDistanceUnitsToMeters(sliderValue)
            ok = QGroundControl.corePlugin.gotoLocationAtAltitude(_vehicle, cd.actionData, meters)
        }
        if (!ok) {
            ok = _gc.executeAction(cd.action, cd.actionData, sliderValue, cd.optionChecked)
        }
        if (cd.mapIndicator) {
            if (ok) {
                cd.mapIndicator.actionConfirmed()
            } else {
                cd.mapIndicator.actionCancelled()
            }
            cd.mapIndicator = undefined
        }
    }

    /// Drop the action waiting for confirmation
    function cancelPending() {
        if (_guidedPending) {
            _confirm.confirmCancelled()
        }
        ProfileActions.cancelPending()
        _holdProgress = 0
        holdTimer.stop()
        ring.requestPaint()
    }

    // a confirmation belongs to the drone it was picked for
    Connections {
        target: QGroundControl.multiVehicleManager
        function onActiveVehicleChanged() { control.cancelPending() }
    }
    // never "Mulai misi" from the first item while the profile holds an unfinished plan
    on_GuidedActionChanged: {
        Qt.callLater(_dropBlockedStart)
        Qt.callLater(_showGotoSlider)
    }
    on_StartAllowedChanged: Qt.callLater(_dropBlockedStart)
    /// Go to location: QGC sets the altitude slider up (current height) but does not show it
    function _showGotoSlider() {
        if (_guidedPending && _gc && _guidedAction === _gc.actionGoto && valueSlider
                && QGroundControl.corePlugin.gotoLocationAtAltitude) {
            valueSlider.visible = true
        }
    }
    function _dropBlockedStart() {
        if (_guidedPending && _gc && _guidedAction === _gc.actionStartMission && !_startAllowed) {
            _confirm.confirmCancelled()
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
        color:                    control._colorFor(control._info.id)
        border.color:             control._pending ? IteragriTheme.navy : "white"
        border.width:             Math.max(2, width * (control._pending ? 0.07 : 0.05))
        scale:                    mouseArea.pressed && control._canHold ? 0.94 : 1.0

        Behavior on scale { NumberAnimation { duration: 80 } }

        // a pending confirmation pulses
        SequentialAnimation on opacity {
            running:    control._pending && control._holdProgress === 0
            loops:      Animation.Infinite
            alwaysRunToEnd: true
            NumberAnimation { from: 1.0; to: 0.75; duration: 600 }
            NumberAnimation { from: 0.75; to: 1.0; duration: 600 }
        }

        QGCColoredImage {
            anchors.centerIn: parent
            width:            parent.width * 0.42
            height:           width
            source:           control._iconSource(control._info.icon)
            color:            control._canHold ? IteragriTheme.navy : "#78909c"
            sourceSize.width: width
            mipmap:           true
        }

        // hold progress ring
        Canvas {
            id:           ring
            anchors.fill: parent
            visible:      control._holdProgress > 0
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
            enabled:      control._canHold

            onPressed: {
                control._holdProgress = 0
                holdTimer.start()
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
        }
    }

    Timer {
        id:       holdTimer
        interval: 30
        repeat:   true
        onTriggered: {
            control._holdProgress = Math.min(1, control._holdProgress + interval / control._holdMs)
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
        border.color:             control._pending ? IteragriTheme.navy : IteragriTheme.border
        border.width:             control._pending ? 2 : 1

        Column {
            id:                 captionColumn
            anchors.left:       parent.left
            anchors.right:      parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins:    ScreenTools.defaultFontPixelWidth * 0.7
            spacing:            1

            QGCLabel {
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               qsTr("Konfirmasi")
                visible:            control._pending
                font.pointSize:     ScreenTools.smallFontPointSize
                font.bold:          true
                color:              IteragriTheme.textMuted
            }
            QGCLabel {
                id:                 caption
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               control._info.text + (control._multi && control._vehicle ? qsTr(" · Drone %1").arg(control._vehicle.id) : "")
                font.bold:          true
                wrapMode:           Text.WordWrap
                color:              IteragriTheme.navy
            }
            QGCLabel {
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               control._info.effect
                visible:            text !== ""
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                color:              IteragriTheme.navy
            }
            QGCLabel {
                id:                 hint
                width:              parent.width
                horizontalAlignment: Text.AlignHCenter
                text:               control._canHold ? qsTr("Tekan dan tahan %1 detik").arg((control._holdMs / 1000).toLocaleString(Qt.locale("id_ID"), "f", 1)) : ""
                visible:            text !== ""
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                font.italic:        true
                color:              IteragriTheme.textMuted
            }
            // drop a pending confirmation
            Item {
                width:   parent.width
                height:  cancelLabel.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.4
                visible: control._pending

                QGCLabel {
                    id:                 cancelLabel
                    anchors.centerIn:   parent
                    text:               qsTr("✕  Batal")
                    font.bold:          true
                    color:              IteragriTheme.primary
                }
                QGCMouseArea {
                    anchors.fill:    parent
                    anchors.margins: -ScreenTools.defaultFontPixelHeight * 0.3
                    onClicked:       control.cancelPending()
                }
            }
        }
    }
}
