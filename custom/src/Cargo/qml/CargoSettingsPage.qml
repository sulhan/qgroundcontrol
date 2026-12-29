import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Aircraft > Sistem cargo: servo output, parameters and test of the release device (gripper) and
/// the winch of the active drone.
ColumnLayout {
    id:      root
    spacing: ScreenTools.defaultFontPixelHeight * 0.8

    property var  _cargo:   QGroundControl.corePlugin.cargo
    property var  _vehicle: QGroundControl.multiVehicleManager.activeVehicle
    property var  _status:  _vehicle && _cargo ? _cargo.statusFor(_vehicle) : null
    property bool _ground:  !!_vehicle && !_vehicle.armed
    property int  _tick:    0
    Timer { interval: 1000; repeat: true; running: root.visible; onTriggered: root._tick++ }

    readonly property int _fnGripper: 28
    readonly property int _fnWinch:   88

    function _param(name) { _tick; return _cargo.param(_vehicle, name) }
    /// output that has the servo function, 0 = none
    function _outputOf(fn) {
        for (let i = 1; i <= 16; i++) {
            if (_param("SERVO" + i + "_FUNCTION") === fn) {
                return i
            }
        }
        return 0
    }
    function _isMotor(fn) { return (fn >= 33 && fn <= 40) || (fn >= 82 && fn <= 85) || (fn >= 160 && fn <= 179) }

    /// extra: [[name, value], ...]
    function _assign(output, fn, extra, title) {
        const name = "SERVO" + output + "_FUNCTION"
        const now = _param(name)
        if (isNaN(now)) {
            QGroundControl.showMessageDialog(root, title, qsTr("%1 tidak ada di drone ini (atau parameter belum selesai dimuat).").arg(name))
            return
        }
        if (_isMotor(now)) {
            QGroundControl.showMessageDialog(root, title, qsTr("Output %1 dipakai motor (fungsi %2). Pilih output lain.").arg(output).arg(now))
            return
        }
        const old = _outputOf(fn)
        let text = qsTr("Output %1 dijadikan %2 (%3 = %4).").arg(output).arg(title).arg(name).arg(fn)
        if (now !== 0 && now !== fn) {
            text += "\n\n" + qsTr("PERHATIAN: output ini sekarang punya fungsi %1, yang akan diganti.").arg(now)
        }
        if (old > 0 && old !== output) {
            text += "\n\n" + qsTr("Output %1 yang lama dikosongkan.").arg(old)
        }
        text += "\n\n" + qsTr("Setelah itu reboot FC. Lepas baling-baling sebelum menguji.")
        QGroundControl.showMessageDialog(root, title, text, Dialog.Ok | Dialog.Cancel, function() {
            if (old > 0 && old !== output) {
                root._cargo.setParam(root._vehicle, "SERVO" + old + "_FUNCTION", 0)
            }
            root._cargo.setParam(root._vehicle, name, fn)
            const missing = extra.filter(p => !root._cargo.setParam(root._vehicle, p[0], p[1])).map(p => p[0])
            if (missing.length > 0) {
                QGroundControl.showMessageDialog(root, title, qsTr("Belum ada di drone: %1. Reboot FC, muat ulang parameter, lalu tekan tombol ini sekali lagi.").arg(missing.join(", ")))
            }
        })
    }

    component OutputRow: RowLayout {
        id: outRow
        property string title
        property int    fn
        property var    extra: []
        property int    output: 9
        property int    _now:  root._outputOf(fn)
        Layout.fillWidth: true
        spacing: ScreenTools.defaultFontPixelWidth

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            text:               outRow._now > 0 ? qsTr("Sekarang di output %1").arg(outRow._now) : qsTr("Belum ada output servo")
        }
        ShellButton { text: "−"; variant: "secondary"; _minWidth: ScreenTools.defaultFontPixelWidth * 5; enabled: outRow.output > 1;  onClicked: outRow.output-- }
        QGCLabel { text: qsTr("Output %1").arg(outRow.output); font.bold: true }
        ShellButton { text: "+"; variant: "secondary"; _minWidth: ScreenTools.defaultFontPixelWidth * 5; enabled: outRow.output < 16; onClicked: outRow.output++ }
        ShellButton { text: qsTr("Pasang"); enabled: root._ground; onClicked: root._assign(outRow.output, outRow.fn, outRow.extra, outRow.title) }
    }

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Gripper (perangkat lepas muatan)")
        note:   qsTr("Servo atau kait elektromagnet yang digerakkan PWM. PWM kunci dan lepas disesuaikan dengan servo Anda. GRIP_TYPE: 1 = servo PWM, 2 = magnet EPM.")
        params: [
            { name: "GRIP_ENABLE",    label: qsTr("Aktifkan gripper") },
            { name: "GRIP_TYPE",      label: qsTr("Jenis gripper") },
            { name: "GRIP_GRAB",      label: qsTr("PWM kunci") },
            { name: "GRIP_RELEASE",   label: qsTr("PWM lepas") },
            { name: "GRIP_NEUTRAL",   label: qsTr("PWM saat FC baru menyala") },
            { name: "GRIP_AUTOCLOSE", label: qsTr("Tutup sendiri setelah lepas (s, 0 = tidak)") }
        ]
    }
    QGCLabel {
        Layout.fillWidth:   true
        wrapMode:           Text.WordWrap
        color:              IteragriTheme.red
        visible:            isFinite(neutral) && isFinite(release) && Math.abs(neutral - release) < Math.abs(neutral - grab)
        property real neutral: root._param("GRIP_NEUTRAL")
        property real release: root._param("GRIP_RELEASE")
        property real grab:    root._param("GRIP_GRAB")
        text:               qsTr("PWM netral lebih dekat ke posisi lepas: muatan bisa terbuka saat FC baru menyala. Samakan dengan PWM kunci.")
    }
    OutputRow {
        title: qsTr("gripper")
        fn:    root._fnGripper
        extra: [ ["GRIP_ENABLE", 1], ["GRIP_TYPE", 1] ]
    }
    RowLayout {
        spacing: ScreenTools.defaultFontPixelWidth
        ShellButton { text: qsTr("Uji kunci"); variant: "secondary"; iconSource: "/iteragri/icons/grab.svg";    enabled: root._ground && !!root._status; onClicked: root._status.grabPayload() }
        ShellButton { text: qsTr("Uji lepas"); variant: "secondary"; iconSource: "/iteragri/icons/release.svg"; enabled: root._ground && !!root._status; onClicked: root._status.releasePayload() }
        QGCLabel { text: root._ground ? "" : qsTr("Uji hanya saat drone di darat dan disarm"); font.pointSize: ScreenTools.smallFontPointSize }
    }

    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: IteragriTheme.border }

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Winch")
        note:   qsTr("WINCH_TYPE: 1 = PWM (ESC / servo putar; panjang tali hanya perkiraan dari kecepatan), 2 = Daiwa. WINCH_RATE_MAX harus sama dengan kecepatan winch hasil ukur, karena dari situ ArduPilot menghitung panjang tali.")
        params: [
            { name: "WINCH_TYPE",     label: qsTr("Jenis winch") },
            { name: "WINCH_RATE_MAX", label: qsTr("Kecepatan maksimum (m/s)") },
            { name: "WINCH_POS_P",    label: qsTr("Gain posisi") },
            { name: "WINCH_OPTIONS",  label: qsTr("Opsi winch") }
        ]
    }
    QGCLabel {
        Layout.fillWidth:   true
        wrapMode:           Text.WordWrap
        color:              IteragriTheme.red
        property real options: root._param("WINCH_OPTIONS")
        visible:            isFinite(options) && (options & 1) === 1 && root._param("WINCH_TYPE") === 1
        text:               qsTr("WINCH_OPTIONS bit 0 aktif: PWM winch mati saat FC menyala sehingga tali bebas terulur. Untuk winch PWM hapus bit itu (nilai 6).")
    }
    OutputRow {
        title: qsTr("winch")
        fn:    root._fnWinch
        output: 10
        extra: [ ["WINCH_TYPE", 1] ]
    }
}
