import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import Iteragri.UI

/// "Status script agri" card (Aircraft > Sistem semprot): tells whether iteragri_agri.lua runs on
/// the active drone and what to do when it does not.
///   - AG_* telemetry received?           (agri status of this drone)
///   - SCR_ENABLE present / 0 / 1?        (firmware with scripting, scripting switched on)
///   - AGR_* in QGC's parameter list?     (added by the script after QGC loaded the list)
///   - last FC messages about Lua / AGR   (load errors, "AGR: ..." texts)
Rectangle {
    id:             card
    implicitHeight: col.implicitHeight + ScreenTools.defaultFontPixelHeight * 1.6
    radius:         ScreenTools.defaultFontPixelHeight * 0.5
    color:          IteragriTheme.pageBackground
    border.width:   1
    border.color:   _levelColor(_verdict.level)

    property var  _vehicle:   QGroundControl.multiVehicleManager.activeVehicle
    property var  _profiles:  QGroundControl.corePlugin.profiles
    property var  _agri:      QGroundControl.corePlugin.agri
    property var  _status:    { const rev = _profiles ? _profiles.revision : 0; return (_agri && _vehicle) ? _agri.statusFor(_vehicle) : null }
    property bool _telemetry: _status ? _status.telemetryAvailable : false
    property var  _log:       _status ? _status.scriptLog : []

    // FactPanelController binds to the drone that is active when it is created
    property var  _controller:  null
    property int  _revision:    0
    property bool _reloading:   false

    function _recreateController() {
        if (_controller) {
            _controller.destroy()
            _controller = null
        }
        if (_vehicle) {
            _controller = controllerComponent.createObject(card)
        }
        _revision++
    }
    on_VehicleChanged:      _recreateController()
    Component.onCompleted:  _recreateController()

    function _fact(name) {
        const rev = _revision
        if (!_controller || !_controller.parameterExists(-1, name)) {
            return null
        }
        return _controller.getParameterFact(-1, name, false)
    }

    property var  _scrFact:     _fact("SCR_ENABLE")
    property var  _agrFact:     _fact("AGR_ENABLE")
    property var  _dummyFact:   _fact("AGR_DUMMY")
    property bool _paramsReady: _vehicle ? _vehicle.parameterManager.parametersReady : false
    property int  _dummyMode:   _dummyFact ? Math.round(_dummyFact.rawValue) : -1

    // level: 0 neutral, 1 good, 2 warning, 3 danger
    readonly property var _verdict: {
        if (!_vehicle) {
            return { level: 0, title: qsTr("Belum ada drone"), text: qsTr("Hubungkan dan pilih drone di daftar kiri.") }
        }
        if (_telemetry && _agrFact) {
            const modes = [ qsTr("sensor asli"), qsTr("demo tampilan (data dummy)"), qsTr("SITL (data dummy)") ]
            return { level: 1, title: qsTr("Script agri berjalan"),
                     text: qsTr("Data AG_* diterima. Sumber data: %1.").arg(modes[_dummyMode] !== undefined ? modes[_dummyMode] : "-") }
        }
        if (_telemetry) {
            return { level: 2, title: qsTr("Script berjalan, parameter belum dimuat"),
                     text: qsTr("Data AG_* diterima tetapi parameter AGR_* belum ada di daftar QGC (script menambahkannya setelah QGC memuat parameter). Tekan Muat ulang parameter.") }
        }
        if (!_paramsReady) {
            return { level: 0, title: qsTr("Memuat parameter..."), text: qsTr("Tunggu sampai parameter drone selesai dimuat.") }
        }
        if (!_scrFact) {
            return { level: 3, title: qsTr("Firmware tanpa scripting Lua"),
                     text: qsTr("Parameter SCR_ENABLE tidak ada: firmware ini dibangun tanpa scripting (umumnya board dengan flash 1 MB). Pakai board / firmware yang mendukung Lua.") }
        }
        if (Math.round(_scrFact.rawValue) === 0) {
            return { level: 2, title: qsTr("Scripting Lua belum aktif"),
                     text: qsTr("SCR_ENABLE = 0. Tekan Aktifkan scripting, lalu Reboot FC.") }
        }
        if (_agrFact) {
            return { level: 2, title: qsTr("Script ada, data tidak diterima"),
                     text: Math.round(_agrFact.rawValue) === 0 ? qsTr("AGR_ENABLE = 0: script sengaja diam. Ubah ke 1.")
                                                               : qsTr("Parameter AGR_* ada, tetapi data AG_* tidak masuk. Lihat pesan FC di bawah (error Lua).") }
        }
        return { level: 3, title: qsTr("Script agri tidak terdeteksi"),
                 text: qsTr("Scripting aktif, tetapi script agri tidak jalan atau parameter belum dimuat. Cek lokasi file di bawah, reboot FC, lalu tekan Muat ulang parameter. Error Lua tampil di pesan FC.") }
    }

    function _levelColor(level) {
        switch (level) {
        case 1:  return IteragriTheme.green
        case 2:  return IteragriTheme.amber
        case 3:  return IteragriTheme.red
        default: return IteragriTheme.border
        }
    }

    function _reboot() {
        if (!_vehicle) {
            return
        }
        const v = _vehicle
        QGroundControl.showMessageDialog(card, qsTr("Reboot FC"),
                                         qsTr("Reboot flight controller Drone %1 sekarang? Koneksi akan terputus sebentar.").arg(v.id),
                                         Dialog.Yes | Dialog.No,
                                         function() { v.rebootVehicle() })
    }

    function _reloadParams() {
        if (!_vehicle) {
            return
        }
        _vehicle.parameterManager.refreshAllParameters()
        _reloading = true
        reloadTimer.ticks = 0
        reloadTimer.start()
    }

    Component {
        id: controllerComponent

        FactPanelController { }
    }

    Timer {
        id:             reloadTimer
        interval:       1000
        repeat:         true
        property int ticks: 0
        onTriggered: {
            card._revision++
            const pm = card._vehicle ? card._vehicle.parameterManager : null
            const loading = pm && pm.loadProgress > 0 && pm.loadProgress < 1
            if (++ticks >= 60 || (!loading && ticks >= 3)) {
                stop()
                card._reloading = false
            }
        }
    }

    Connections {
        target:                         card._vehicle ? card._vehicle.parameterManager : null
        function onParametersReadyChanged() { card._revision++ }
    }

    ColumnLayout {
        id:                 col
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.margins:    ScreenTools.defaultFontPixelWidth * 1.2
        anchors.topMargin:  ScreenTools.defaultFontPixelHeight * 0.8
        spacing:            ScreenTools.defaultFontPixelHeight * 0.5

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth

            Rectangle {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 0.9
                Layout.preferredHeight: Layout.preferredWidth
                radius:                 width / 2
                color:                  card._levelColor(card._verdict.level)
            }
            QGCLabel {
                Layout.fillWidth:   true
                text:               qsTr("Status script agri: %1").arg(card._verdict.title)
                font.bold:          true
                color:              IteragriTheme.navy
                wrapMode:           Text.WordWrap
            }
        }

        QGCLabel {
            Layout.fillWidth:   true
            text:               card._verdict.text
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.navy
        }

        // Checklist
        GridLayout {
            columns:        2
            rowSpacing:     ScreenTools.defaultFontPixelHeight * 0.15
            columnSpacing:  ScreenTools.defaultFontPixelWidth * 2
            visible:        !!card._vehicle

            QGCLabel { text: qsTr("Data AG_* dari FC"); font.pointSize: ScreenTools.smallFontPointSize; color: IteragriTheme.textMuted }
            QGCLabel { text: card._telemetry ? qsTr("diterima") : qsTr("tidak ada"); font.pointSize: ScreenTools.smallFontPointSize; font.bold: true
                       color: card._telemetry ? IteragriTheme.greenDark : IteragriTheme.red }

            QGCLabel { text: "SCR_ENABLE"; font.pointSize: ScreenTools.smallFontPointSize; font.family: "monospace"; color: IteragriTheme.textMuted }
            QGCLabel { text: card._scrFact ? card._scrFact.valueString : (card._paramsReady ? qsTr("tidak ada di firmware") : "-")
                       font.pointSize: ScreenTools.smallFontPointSize; font.bold: true
                       color: (card._scrFact && Math.round(card._scrFact.rawValue) >= 1) ? IteragriTheme.greenDark : IteragriTheme.red }

            QGCLabel { text: qsTr("Parameter AGR_*"); font.pointSize: ScreenTools.smallFontPointSize; color: IteragriTheme.textMuted }
            QGCLabel { text: card._agrFact ? qsTr("ada di QGC") : qsTr("belum ada di QGC"); font.pointSize: ScreenTools.smallFontPointSize; font.bold: true
                       color: card._agrFact ? IteragriTheme.greenDark : IteragriTheme.amberDark }
        }

        // Actions
        Flow {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth
            visible:            !!card._vehicle

            ShellButton {
                text:       qsTr("Aktifkan scripting")
                iconSource: "/iteragri/icons/check.svg"
                visible:    !!card._scrFact && Math.round(card._scrFact.rawValue) === 0
                onClicked:  card._scrFact.rawValue = 1
            }
            ShellButton {
                text:       card._reloading ? qsTr("Memuat parameter...") : qsTr("Muat ulang parameter")
                iconSource: "/iteragri/icons/refresh.svg"
                variant:    "secondary"
                enabled:    !card._reloading
                onClicked:  card._reloadParams()
            }
            ShellButton {
                text:       qsTr("Reboot FC")
                iconSource: "/iteragri/icons/power.svg"
                variant:    "secondary"
                enabled:    !!card._vehicle && !card._vehicle.armed
                onClicked:  card._reboot()
            }
        }

        // Data source quick switch (AGR_DUMMY)
        ColumnLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelHeight * 0.3
            visible:            !!card._dummyFact

            QGCLabel {
                text:           qsTr("Sumber data sensor (AGR_DUMMY)")
                font.bold:      true
                font.pointSize: ScreenTools.smallFontPointSize
                color:          IteragriTheme.navy
            }
            Flow {
                Layout.fillWidth:   true
                spacing:            ScreenTools.defaultFontPixelWidth

                Repeater {
                    model: [ { v: 0, t: qsTr("0 · Sensor asli") }, { v: 1, t: qsTr("1 · Demo tampilan") }, { v: 2, t: qsTr("2 · SITL dummy") } ]

                    ShellButton {
                        required property var modelData
                        text:       modelData.t
                        variant:    card._dummyMode === modelData.v ? "primary" : "secondary"
                        onClicked:  if (card._dummyFact) card._dummyFact.rawValue = modelData.v
                    }
                }
            }
            QGCLabel {
                Layout.fillWidth:   true
                text:               qsTr("Demo tampilan: semua sensor berputar melewati semua state, drone tidak digerakkan. SITL dummy: data mengikuti terbang di misi AUTO.")
                wrapMode:           Text.WordWrap
                font.pointSize:     ScreenTools.smallFontPointSize
                color:              IteragriTheme.textMuted
            }
        }

        // File location hint
        QGCLabel {
            Layout.fillWidth:   true
            visible:            !card._telemetry
            text:               qsTr("Lokasi file: iteragri_agri.lua dan folder modules/MAVLink di APM/scripts/ pada SD card. SITL sim_vehicle.py: folder scripts/ di folder tempat perintah dijalankan. Mission Planner SITL: Documents\\Mission Planner\\sitl\\scripts\\. Reboot FC setelah menyalin.")
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              IteragriTheme.textMuted
        }

        // FC messages about Lua / AGR
        QGCLabel {
            text:           qsTr("PESAN FC (LUA / AGR)")
            font.bold:      true
            font.pointSize: ScreenTools.smallFontPointSize
            color:          IteragriTheme.textMuted
            visible:        !!card._vehicle
        }
        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: logText.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6
            radius:                 ScreenTools.defaultFontPixelHeight * 0.3
            color:                  IteragriTheme.card
            border.width:           1
            border.color:           IteragriTheme.border
            visible:                !!card._vehicle

            QGCLabel {
                id:                     logText
                anchors.left:           parent.left
                anchors.right:          parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins:        ScreenTools.defaultFontPixelWidth * 0.8
                text:                   card._log.length > 0 ? card._log.join("\n")
                                                             : qsTr("Belum ada pesan Lua / AGR sejak drone terhubung. Pesan error Lua muncul beberapa detik setelah FC menyala.")
                wrapMode:               Text.WrapAnywhere
                font.family:            card._log.length > 0 ? "monospace" : ScreenTools.normalFontFamily
                font.pointSize:         ScreenTools.smallFontPointSize
                color:                  IteragriTheme.navy
            }
        }
    }
}
