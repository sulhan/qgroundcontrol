import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

import "AgriCalibration.js" as Cal

/// Aircraft > Kalibrasi > Radar bawah (downward radar, e.g. Nanoradar NRA24 on CAN2, sensor ID 2):
///   1 parameters (RNGFNDn with ORIENT 25), "Atur sesuai wiring"
///   2 on the ground: mean reading -> RNGFNDn_GNDCLEAR (cm, ArduPilot 4.6) / _GNDCLR (m, 4.7);
///     a tape-measured height when the radar cannot see that close
///   3 known height: reading vs tape measure
///   4 range: MIN / MAX
ColumnLayout {
    id:      panel
    spacing: ScreenTools.defaultFontPixelHeight * 0.6

    property var    cal
    property string applyNote
    property string saveNote
    property real   manualCm:   NaN
    property real   actualM:    2.0

    readonly property int    inst:      { cal.revision; return cal.rangefinderIndex(25) }
    readonly property int    useInst:   inst > 0 ? inst : Math.max(1, cal.freeRangefinder())
    readonly property string pre:       "RNGFND" + useInst + "_"
    /// ArduPilot 4.7 renamed the rangefinder distances to metres (MIN, MAX, GNDCLR)
    readonly property bool   metres:    { cal.revision; return cal.exists(pre + "GNDCLR") || cal.exists(pre + "MIN") }
    readonly property string minName:   metres ? pre + "MIN" : pre + "MIN_CM"
    readonly property string maxName:   metres ? pre + "MAX" : pre + "MAX_CM"
    readonly property string clrName:   metres ? pre + "GNDCLR" : pre + "GNDCLEAR"
    readonly property real   unitM:     metres ? 1 : 0.01      // parameter unit in metres

    readonly property real   live:      cal.status ? cal.status.groundDistance : -1
    readonly property bool   healthy:   inst > 0 && live >= 0

    readonly property var    groundRes: groundSampler.result
    readonly property real   heightM:   (groundRes && groundRes.n > 0) ? groundRes.mean : manualCm / 100
    readonly property var    clearance: Cal.groundClearance(heightM, metres)
    readonly property var    check:     checkSampler.result ? Cal.distanceCheck(checkSampler.result.mean, actualM, 0.10, 0.03) : null

    AgriCalSampler { id: groundSampler; durationMs: 5000; read: function() { return panel.live } }
    AgriCalSampler { id: checkSampler;  durationMs: 5000; read: function() { return panel.live } }

    AgriCalLive {
        Layout.fillWidth:   true
        label:              qsTr("RADAR BAWAH")
        value:              panel.live >= 0 ? Cal.fmt(panel.live, 2) : "—"
        unit:               panel.live >= 0 ? "m" : ""
        detail:             panel.live >= 0 ? qsTr("jarak radar ke tanah / tanaman") : qsTr("tidak ada bacaan: radar belum terbaca, terlalu dekat, atau di luar jangkauan")
        source:             panel.cal.scriptLive ? qsTr("dari script agri (AG_GND)") : qsTr("dari ArduPilot (DISTANCE_SENSOR ke bawah)")
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             1
        title:              qsTr("Parameter radar bawah")
        stepState:          panel.inst > 0 ? "ok" : "warn"
        text:               panel.inst > 0 ? qsTr("Radar bawah = RNGFND%1 (ORIENT 25).").arg(panel.inst)
                                           : qsTr("Belum ada rangefinder yang menghadap ke bawah (ORIENT 25). Untuk NRA24 di CAN2: tekan Atur sesuai wiring, reboot FC, lalu tekan lagi untuk RECV_ID. ID sensor radar harus sudah 2 (software Nanoradar).")

        AgriCalParamList {
            Layout.fillWidth:   true
            cal:                panel.cal
            rows: [
                { name: panel.pre + "TYPE",     label: qsTr("Jenis (39 = NRA24 CAN, 11 = UART)"), expect: 39 },
                { name: panel.pre + "ORIENT",   label: qsTr("Arah (25 = ke bawah)"),               expect: 25 },
                { name: panel.pre + "RECV_ID",  label: qsTr("ID sensor radar"),                    expect: 2 },
                { name: "CAN_D2_PROTOCOL",      label: qsTr("CAN2: RadarCAN"),                     expect: 14 },
                { name: panel.minName,          label: qsTr("Jarak minimum") },
                { name: panel.maxName,          label: qsTr("Jarak maksimum") },
                { name: panel.clrName,          label: qsTr("Tinggi radar di darat (langkah 2)") }
            ]
        }
        RowLayout {
            spacing: ScreenTools.defaultFontPixelWidth
            QGCButton {
                text:       qsTr("Atur sesuai wiring (NRA24, CAN2)")
                enabled:    !!panel.cal.vehicle && !panel.cal.armed
                onClicked:  panel.cal.applyParams(qsTr("Radar bawah NRA24 di CAN2"), [
                                { name: "CAN_P2_DRIVER",       value: 2 },
                                { name: "CAN_D2_PROTOCOL",     value: 14 },
                                { name: "CAN_P2_BITRATE",      value: 500000 },
                                { name: panel.pre + "TYPE",    value: 39 },
                                { name: panel.pre + "ORIENT",  value: 25 },
                                { name: panel.pre + "RECV_ID", value: 2 },
                                { name: panel.minName,         value: panel.metres ? 0.5 : 50 },
                                { name: panel.maxName,         value: panel.metres ? 40 : 4000 }
                            ], function(text) { panel.applyNote = text })
            }
            QGCButton {
                text:       qsTr("Reboot FC")
                enabled:    !!panel.cal.vehicle && !panel.cal.armed
                onClicked:  panel.cal.reboot()
            }
        }
        QGCLabel {
            Layout.fillWidth:   true
            text:               panel.applyNote
            visible:            text !== ""
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.primary
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             2
        title:              qsTr("Tinggi radar di darat")
        stepState:          panel.saveNote !== "" ? "ok" : ""
        text:               qsTr("Drone di tanah datar dan keras (bukan rumput tinggi). Tidak ada kaki, selang atau tangki di bawah radar. ArduPilot memakai nilai ini sebagai bacaan radar saat mendarat.")

        AgriCalMeasure { Layout.fillWidth: true; sampler: groundSampler; allowed: !!panel.cal.vehicle }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            !!panel.groundRes
            color:              IteragriTheme.navy
            text: {
                const r = panel.groundRes
                if (!r) {
                    return ""
                }
                if (r.n === 0) {
                    return qsTr("Tidak ada bacaan: radar tidak bisa mengukur sedekat ini (minimum %1). Ukur tinggi radar dari tanah dengan meteran dan isi di bawah.")
                           .arg(panel.cal.exists(panel.minName) ? Cal.fmt(panel.cal.value(panel.minName) * panel.unitM, 2) + " m" : "-")
                }
                let t = qsTr("Rata-rata %1 m dari %2 bacaan, noise ±%3 m.").arg(Cal.fmt(r.mean, 2)).arg(r.n).arg(Cal.fmt(r.std, 3))
                if (r.std > 0.05) {
                    t += " " + qsTr("Bacaan bergoyang: cek dudukan radar dan permukaan di bawahnya.")
                }
                return t
            }
        }
        AgriCalNumber {
            Layout.fillWidth:   true
            visible:            !!panel.groundRes && panel.groundRes.n === 0
            label:              qsTr("Tinggi radar dari tanah (meteran)")
            unit:               "cm"
            decimals:           0
            value:              panel.manualCm
            onEdited:           (v) => panel.manualCm = v
        }
        QGCButton {
            text:       panel.clearance.ok ? qsTr("Simpan %1 = %2 %3").arg(panel.clrName).arg(Cal.fmt(panel.clearance.value, panel.metres ? 2 : 0)).arg(panel.metres ? "m" : "cm")
                                           : qsTr("Simpan tinggi di darat")
            enabled:    panel.clearance.ok && panel.cal.exists(panel.clrName) && !panel.cal.armed
            onClicked: {
                if (panel.cal.setValue(panel.clrName, panel.clearance.value)) {
                    panel.saveNote = qsTr("%1 = %2 %3 tersimpan.").arg(panel.clrName).arg(Cal.fmt(panel.clearance.value, panel.metres ? 2 : 0)).arg(panel.metres ? "m" : "cm")
                                     + (panel.clearance.clamped ? " " + qsTr("(dibatasi ke 5–127 cm)") : "")
                }
            }
        }
        QGCLabel {
            Layout.fillWidth:   true
            text:               panel.saveNote
            visible:            text !== ""
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.greenDark
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             3
        title:              qsTr("Uji pada jarak yang diketahui")
        stepState:          panel.check ? (panel.check.ok ? "ok" : "warn") : ""
        text:               qsTr("Angkat drone atau arahkan radar tegak lurus ke permukaan datar (lantai, tembok) pada jarak yang diukur dengan meteran, misalnya 2 m. Tahan diam, lalu ukur.")

        AgriCalNumber {
            Layout.fillWidth:   true
            label:              qsTr("Jarak sebenarnya (meteran)")
            unit:               "m"
            value:              panel.actualM
            onEdited:           (v) => panel.actualM = v
        }
        AgriCalMeasure { Layout.fillWidth: true; sampler: checkSampler; allowed: !!panel.cal.vehicle }
        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            !!checkSampler.result
            color:              panel.check && panel.check.ok ? IteragriTheme.greenDark : IteragriTheme.amberDark
            text: {
                const r = checkSampler.result
                if (!r) {
                    return ""
                }
                if (r.n === 0) {
                    return qsTr("Tidak ada bacaan. Cek kabel CAN, ID sensor radar dan %1, lalu arah radar.").arg(panel.pre + "RECV_ID")
                }
                const c = panel.check
                return qsTr("Terbaca %1 m, selisih %2 m (%3 %), batas ±%4 m: %5")
                           .arg(Cal.fmt(r.mean, 2)).arg(Cal.fmt(c.error, 2)).arg(Cal.fmt(c.errorPct, 1)).arg(Cal.fmt(c.tol, 2))
                           .arg(c.ok ? qsTr("baik.") : qsTr("terlalu jauh. Cek radar tegak lurus ke bawah, permukaan target tidak miring, dan tidak ada benda lain di depan radar."))
            }
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             4
        title:              qsTr("Jangkauan dipakai")
        text:               qsTr("NRA24: minimum 0,5 m. Maksimum cukup 40 m untuk terbang semprot.")

        AgriCalNumber {
            Layout.fillWidth:   true
            follow:             true
            label:              panel.minName
            unit:               panel.metres ? "m" : "cm"
            decimals:           panel.metres ? 2 : 0
            value:              { panel.cal.revision; return panel.cal.value(panel.minName) }
            enabled:            panel.cal.exists(panel.minName) && !panel.cal.armed
            onEdited:           (v) => panel.cal.setValue(panel.minName, v)
        }
        AgriCalNumber {
            Layout.fillWidth:   true
            follow:             true
            label:              panel.maxName
            unit:               panel.metres ? "m" : "cm"
            decimals:           panel.metres ? 2 : 0
            value:              { panel.cal.revision; return panel.cal.value(panel.maxName) }
            enabled:            panel.cal.exists(panel.maxName) && !panel.cal.armed
            onEdited:           (v) => panel.cal.setValue(panel.maxName, v)
        }
    }
}
