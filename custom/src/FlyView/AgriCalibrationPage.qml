import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import Iteragri.UI

import "AgriCalibration.js" as Cal

/// Aircraft > Kalibrasi: calibration of the spray sensors of the active drone, wired as in
/// docs/WIRING_X7PRO.md (CUAV X7 Pro):
///   Radar bawah   NRA24 on CAN2 (RNGFNDn, ORIENT 25): ground clearance, check at a known height
///   Radar depan   MR72 on CAN2 (PRX1) or a forward rangefinder: check at a known distance,
///                 false alarms with nothing ahead, stop distance
///   Waterflow     fuel-flow monitor BATTn on M13 (GPIO 62): datasheet pulses per litre, pump
///                 test into a measuring jug -> BATTn_AMP_PERVLT, hover flow
///   Pelampung     0/5 V sensor on ADC 6V6 (pin 18): dry and wet readings -> AGR_FLT_THR / _INV
/// Readings come from the agri script (AG_*, v1.9 for the flow and float steps); the radars also
/// work from ArduPilot's DISTANCE_SENSOR without the script. Parameters are written through a
/// FactPanelController of the active drone.
ColumnLayout {
    id:      cal
    spacing: ScreenTools.defaultFontPixelHeight * 0.8

    property var  vehicle:      QGroundControl.multiVehicleManager.activeVehicle
    property var  _profiles:    QGroundControl.corePlugin.profiles
    property var  _agri:        QGroundControl.corePlugin.agri
    property var  status:       { const rev = _profiles ? _profiles.revision : 0; return (_agri && vehicle) ? _agri.statusFor(vehicle) : null }
    property var  controller:   null
    property int  revision:     0
    property int  sensor:       0

    readonly property bool armed:       vehicle ? vehicle.armed : false
    readonly property bool scriptLive:  status ? status.telemetryAvailable : false
    /// AG_VOL arrives from script v1.9 on (once per second)
    readonly property bool scriptV19:   status ? status.volumeLiters >= 0 : false

    // ---------------------------------------------------------------- parameters
    function exists(name) {
        const r = revision
        return !!controller && !!vehicle && controller.parameterExists(-1, name)
    }
    function fact(name) {
        return exists(name) ? controller.getParameterFact(-1, name, false) : null
    }
    function value(name) {
        const f = fact(name)
        return f ? Number(f.rawValue) : NaN
    }
    function setValue(name, v) {
        const f = fact(name)
        if (!f) {
            return false
        }
        f.rawValue = v
        revision++
        return true
    }
    function fmtValue(v, decimals) {
        if (!(typeof v === "number" && isFinite(v))) {
            return "-"
        }
        if (decimals === undefined) {
            decimals = Number.isInteger(v) ? 0 : (Math.abs(v) < 1 ? 3 : 2)
        }
        return Cal.fmt(v, decimals)
    }

    /// First enabled rangefinder instance (1..10) facing orient (25 down, 0 forward), 0 = none
    function rangefinderIndex(orient) {
        const r = revision
        for (let n = 1; n <= 10; n++) {
            if (value("RNGFND" + n + "_TYPE") > 0 && value("RNGFND" + n + "_ORIENT") === orient) {
                return n
            }
        }
        return 0
    }
    /// First rangefinder instance without a type, 0 = none
    function freeRangefinder() {
        for (let n = 1; n <= 10; n++) {
            if (exists("RNGFND" + n + "_TYPE") && value("RNGFND" + n + "_TYPE") === 0) {
                return n
            }
        }
        return 0
    }
    /// Battery monitor parameter prefix: instance 1 is BATT_, the others BATTn_
    function battPrefix(n) {
        return n === 1 ? "BATT_" : "BATT" + n + "_"
    }

    /// Set a list of parameters [ { name, value } ] after the operator confirms the changes.
    /// Names the drone does not have yet (they appear after a reboot, e.g. RNGFND1_RECV_ID once
    /// RNGFND1_TYPE is set) are left for the next press. done(text) reports what happened.
    /// live = true: parameters the agri script reads while running (AGR_*), no reboot needed.
    function applyParams(title, list, done, live) {
        if (!vehicle) {
            return
        }
        const lines = []
        let changes = 0
        for (const p of list) {
            if (exists(p.name)) {
                const cur = value(p.name)
                if (Math.abs(cur - p.value) > 1e-6) {
                    lines.push(p.name + ": " + fmtValue(cur) + " → " + fmtValue(p.value))
                    changes++
                }
            } else {
                lines.push(p.name + ": " + qsTr("belum ada, tekan lagi setelah reboot"))
            }
        }
        if (lines.length === 0) {
            done(qsTr("Semua parameter sudah sesuai wiring."))
            return
        }
        QGroundControl.showMessageDialog(cal, title,
                                         qsTr("Parameter yang diubah:\n%1").arg(lines.join("\n"))
                                         + (live ? "" : "\n\n" + qsTr("Setelah diubah, reboot FC agar berlaku.")),
                                         Dialog.Yes | Dialog.Cancel,
                                         function() {
                                             const missing = []
                                             for (const p of list) {
                                                 if (!setValue(p.name, p.value)) {
                                                     missing.push(p.name)
                                                 }
                                             }
                                             done(missing.length ? qsTr("%1 parameter diubah. Reboot FC, muat ulang parameter, lalu tekan lagi untuk: %2").arg(changes).arg(missing.join(", "))
                                                                 : (live ? qsTr("%1 parameter diubah, langsung dipakai script.").arg(changes)
                                                                         : qsTr("%1 parameter diubah. Reboot FC agar berlaku.").arg(changes)))
                                         })
    }

    function reboot() {
        if (!vehicle || armed) {
            return
        }
        QGroundControl.showMessageDialog(cal, qsTr("Reboot FC"),
                                         qsTr("Flight controller drone ini akan di-restart. Koneksi putus sebentar, lalu parameter dimuat ulang. Lanjutkan?"),
                                         Dialog.Yes | Dialog.Cancel,
                                         function() { cal.vehicle.rebootVehicle() })
    }

    function _recreateController() {
        if (controller) {
            controller.destroy()
            controller = null
        }
        if (vehicle) {
            controller = controllerComponent.createObject(cal)
        }
        revision++
    }
    onVehicleChanged:       _recreateController()
    Component.onCompleted:  _recreateController()

    Component {
        id: controllerComponent
        FactPanelController { }
    }
    Connections {
        target: cal.vehicle ? cal.vehicle.parameterManager : null
        function onParametersReadyChanged() { cal.revision++ }
    }

    // ---------------------------------------------------------------- header
    QGCLabel {
        text:           qsTr("Kalibrasi sensor")
        font.bold:      true
        font.pointSize: ScreenTools.mediumFontPointSize
        color:          IteragriTheme.navy
    }
    QGCLabel {
        Layout.fillWidth:   true
        wrapMode:           Text.WordWrap
        color:              IteragriTheme.navy
        text:               qsTr("Drone di darat dan disarm, baling-baling dilepas untuk uji pompa. Parameter mengikuti wiring CUAV X7 Pro: kedua radar di CAN2 (MR72 ID 1, NRA24 ID 2), waterflow di M13, pelampung di ADC 6V6. Tombol \"Atur sesuai wiring\" mengisi parameter itu, lalu reboot FC.")
    }

    ColumnLayout {
        Layout.fillWidth:   true
        spacing:            ScreenTools.defaultFontPixelHeight * 0.4
        visible:            !cal.vehicle || cal.armed || !cal.scriptLive || !cal.scriptV19

    Repeater {
        model: [
            { show: !cal.vehicle,                                   level: 2, text: qsTr("Hubungkan drone untuk kalibrasi.") },
            { show: !!cal.vehicle && cal.armed,                     level: 3, text: qsTr("Drone armed: disarm dulu. Kalibrasi hanya di darat.") },
            { show: !!cal.vehicle && !cal.scriptLive,               level: 2, text: qsTr("Script agri belum mengirim data. Radar tetap terbaca dari ArduPilot (DISTANCE_SENSOR); waterflow dan pelampung perlu script agri v1.9.") },
            { show: !!cal.vehicle && cal.scriptLive && !cal.scriptV19, level: 2, text: qsTr("Script agri di drone lebih lama dari v1.9: salin fc/scripts/iteragri_agri.lua v1.9 ke APM/scripts lalu reboot. Uji pompa dan pelampung perlu v1.9.") }
        ]

        Rectangle {
            required property var modelData
            Layout.fillWidth:       true
            Layout.preferredHeight: noteLabel.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.8
            visible:                modelData.show
            radius:                 ScreenTools.defaultBorderRadius * 2
            color:                  modelData.level === 3 ? "#fde7e7" : "#fff4d6"
            border.color:           modelData.level === 3 ? IteragriTheme.red : IteragriTheme.amberDark
            border.width:           1
            QGCLabel {
                id:                     noteLabel
                anchors.left:           parent.left
                anchors.right:          parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins:        ScreenTools.defaultFontPixelWidth
                text:                   parent.modelData.text
                wrapMode:               Text.WordWrap
                color:                  IteragriTheme.navy
            }
        }
    }
    }

    // ---------------------------------------------------------------- sensor tabs
    Flow {
        Layout.fillWidth:       true
        Layout.preferredHeight: childrenRect.height
        spacing:                ScreenTools.defaultFontPixelWidth * 0.6

        Repeater {
            model: [
                { title: qsTr("Radar bawah"), ok: radarDown.healthy },
                { title: qsTr("Radar depan"), ok: radarFront.healthy },
                { title: qsTr("Waterflow"),   ok: flow.healthy },
                { title: qsTr("Pelampung"),   ok: floatPanel.healthy }
            ]

            Rectangle {
                required property var modelData
                required property int index

                width:  tabRow.implicitWidth + ScreenTools.defaultFontPixelWidth * 3
                height: Math.max(ScreenTools.defaultFontPixelHeight * 2.2, ScreenTools.minTouchPixels * 0.8)
                radius: height / 2
                color:  index === cal.sensor ? IteragriTheme.primary : IteragriTheme.card
                border.width:   1
                border.color:   index === cal.sensor ? IteragriTheme.primary : IteragriTheme.border

                Row {
                    id:                 tabRow
                    anchors.centerIn:   parent
                    spacing:            ScreenTools.defaultFontPixelWidth * 0.7
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width:                  ScreenTools.defaultFontPixelHeight * 0.55
                        height:                 width
                        radius:                 width / 2
                        color:                  modelData.ok ? IteragriTheme.green : IteragriTheme.grey
                    }
                    QGCLabel {
                        text:       modelData.title
                        font.bold:  true
                        color:      index === cal.sensor ? "white" : IteragriTheme.navy
                    }
                }
                QGCMouseArea {
                    anchors.fill:   parent
                    onClicked:      cal.sensor = index
                }
            }
        }
    }

    // ---------------------------------------------------------------- panels (kept alive: a
    // measurement keeps running and its result stays when another sensor is looked at)
    AgriCalRadarDown {
        id:                 radarDown
        Layout.fillWidth:   true
        cal:                cal
        visible:            cal.sensor === 0
    }
    AgriCalRadarFront {
        id:                 radarFront
        Layout.fillWidth:   true
        cal:                cal
        visible:            cal.sensor === 1
    }
    AgriCalFlow {
        id:                 flow
        Layout.fillWidth:   true
        cal:                cal
        visible:            cal.sensor === 2
    }
    AgriCalFloat {
        id:                 floatPanel
        Layout.fillWidth:   true
        cal:                cal
        visible:            cal.sensor === 3
    }
}
