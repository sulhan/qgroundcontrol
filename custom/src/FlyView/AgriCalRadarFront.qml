import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

import "AgriCalibration.js" as Cal

/// Aircraft > Kalibrasi > Radar depan (forward radar: Nanoradar MR72 on CAN2 as proximity PRX1,
/// sensor ID 1, or a forward rangefinder RNGFNDn with ORIENT 0):
///   1 parameters, "Atur sesuai wiring"
///   2 flat target straight ahead at a tape-measured distance: reading vs tape
///   3 open area, nothing ahead: no reading closer than the stop distance (false alarms)
///   4 stop distance, brake in AUTO, angle counted ahead (AGR_OBST_M / _ACT / _FOV)
ColumnLayout {
    id:      panel
    spacing: ScreenTools.defaultFontPixelHeight * 0.6

    property var    cal
    property string applyNote
    property real   actualM:    5.0

    readonly property int    rfInst:    { cal.revision; return cal.rangefinderIndex(0) }
    readonly property bool   usesPrx:   { cal.revision; return rfInst === 0 && cal.value("PRX1_TYPE") > 0 }
    readonly property real   stopM:     { cal.revision; const v = cal.value("AGR_OBST_M"); return isFinite(v) ? v : 6 }

    readonly property real   live:      cal.status ? cal.status.obstacleDistance : -1
    readonly property bool   healthy:   (rfInst > 0 || usesPrx) && !!cal.status && (cal.scriptLive || live >= 0)

    readonly property var    check:     targetSampler.result ? Cal.distanceCheck(targetSampler.result.mean, actualM, 0.30, 0.05) : null
    readonly property var    alarms:    openSampler.result ? Cal.falseAlarms(openSampler.samples, stopM) : null

    AgriCalSampler { id: targetSampler; durationMs: 5000;  read: function() { return panel.live } }
    AgriCalSampler { id: openSampler;   durationMs: 10000; read: function() { return panel.live } }

    AgriCalLive {
        Layout.fillWidth:   true
        label:              qsTr("RADAR DEPAN")
        value:              panel.live >= 0 ? Cal.fmt(panel.live, 1) : qsTr("aman")
        unit:               panel.live >= 0 ? "m" : ""
        valueColor:         panel.live >= 0 && panel.live < panel.stopM ? "#ff8a8a" : "white"
        detail:             panel.live >= 0 ? qsTr("benda terdekat di depan (berhenti di bawah %1 m)").arg(Cal.fmt(panel.stopM, 1))
                                            : qsTr("tidak ada benda di depan dalam jangkauan")
        source:             panel.cal.scriptLive ? qsTr("dari script agri (AG_OBST: rangefinder depan atau proximity ±AGR_OBST_FOV)")
                                                 : qsTr("dari ArduPilot (DISTANCE_SENSOR ke depan)")
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             1
        title:              qsTr("Parameter radar depan")
        stepState:          (panel.rfInst > 0 || panel.usesPrx) ? "ok" : "warn"
        text:               panel.rfInst > 0 ? qsTr("Radar depan = rangefinder RNGFND%1 (ORIENT 0).").arg(panel.rfInst)
                                             : (panel.usesPrx ? qsTr("Radar depan = proximity PRX1 (MR72: PRX1_TYPE 17).")
                                                              : qsTr("Belum ada radar depan. Untuk MR72 di CAN2: tekan Atur sesuai wiring, reboot FC, lalu tekan lagi untuk PRX1_RECV_ID. ID sensor radar harus sudah 1 (software Nanoradar)."))

        AgriCalParamList {
            Layout.fillWidth:   true
            visible:            panel.rfInst === 0
            cal:                panel.cal
            rows: [
                { name: "PRX1_TYPE",        label: qsTr("Jenis (17 = MR72 CAN)"),          expect: 17 },
                { name: "PRX1_RECV_ID",     label: qsTr("ID sensor radar"),                expect: 1 },
                { name: "PRX1_ORIENT",      label: qsTr("Pemasangan (0 normal, 1 terbalik)") },
                { name: "PRX1_YAW_CORR",    label: qsTr("Koreksi arah (°)") },
                { name: "CAN_D2_PROTOCOL",  label: qsTr("CAN2: RadarCAN"),                 expect: 14 },
                { name: "AGR_OBST_FOV",     label: qsTr("Sudut dihitung kiri/kanan (°)") }
            ]
        }
        AgriCalParamList {
            Layout.fillWidth:   true
            visible:            panel.rfInst > 0
            cal:                panel.cal
            rows: [
                { name: "RNGFND" + panel.rfInst + "_TYPE",   label: qsTr("Jenis rangefinder") },
                { name: "RNGFND" + panel.rfInst + "_ORIENT", label: qsTr("Arah (0 = ke depan)"), expect: 0 }
            ]
        }
        RowLayout {
            spacing: ScreenTools.defaultFontPixelWidth
            QGCButton {
                text:       qsTr("Atur sesuai wiring (MR72, CAN2)")
                enabled:    !!panel.cal.vehicle && !panel.cal.armed
                onClicked:  panel.cal.applyParams(qsTr("Radar depan MR72 di CAN2"), [
                                { name: "CAN_P2_DRIVER",   value: 2 },
                                { name: "CAN_D2_PROTOCOL", value: 14 },
                                { name: "CAN_P2_BITRATE",  value: 500000 },
                                { name: "PRX1_TYPE",       value: 17 },
                                { name: "PRX1_RECV_ID",    value: 1 },
                                { name: "PRX1_ORIENT",     value: 0 },
                                { name: "AGR_OBST_FOV",    value: 30 }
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
        title:              qsTr("Target di depan")
        stepState:          panel.check ? (panel.check.ok ? "ok" : "warn") : ""
        text:               qsTr("Pasang target datar (papan minimal 50 × 50 cm, tembok, atau mobil) lurus di depan drone pada jarak yang diukur meteran. Jauhkan orang dan benda lain dari depan radar, lalu ukur.")

        AgriCalNumber {
            Layout.fillWidth:   true
            label:              qsTr("Jarak target (meteran)")
            unit:               "m"
            value:              panel.actualM
            onEdited:           (v) => panel.actualM = v
        }
        AgriCalMeasure { Layout.fillWidth: true; sampler: targetSampler; allowed: !!panel.cal.vehicle }
        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            !!targetSampler.result
            color:              panel.check && panel.check.ok ? IteragriTheme.greenDark : IteragriTheme.amberDark
            text: {
                const r = targetSampler.result
                if (!r) {
                    return ""
                }
                if (r.n === 0) {
                    return qsTr("Radar tidak melihat target. Cek kabel CAN, ID sensor radar dan PRX1_RECV_ID, PRX1_ORIENT, dan arah radar. Mission Planner > Proximity bisa menunjukkan arah yang terbaca.")
                }
                const c = panel.check
                return qsTr("Terbaca %1 m (%2 bacaan), selisih %3 m (%4 %), batas ±%5 m: %6")
                           .arg(Cal.fmt(r.mean, 2)).arg(r.n).arg(Cal.fmt(c.error, 2)).arg(Cal.fmt(c.errorPct, 1)).arg(Cal.fmt(c.tol, 2))
                           .arg(c.ok ? qsTr("baik.") : qsTr("terlalu jauh. Pastikan target tepat di depan dan tegak, dan radar tidak terhalang rangka atau kaki."))
            }
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             3
        title:              qsTr("Tanpa target (cek alarm palsu)")
        stepState:          panel.alarms ? (panel.alarms.count === 0 ? "ok" : "warn") : ""
        text:               qsTr("Hadapkan drone ke area terbuka tanpa benda sampai %1 m di depannya. Radar tidak boleh membaca benda lebih dekat dari jarak berhenti (%2 m). Ukur 10 detik.")
                                .arg(Cal.fmt(panel.stopM * 2, 0)).arg(Cal.fmt(panel.stopM, 1))

        AgriCalMeasure { Layout.fillWidth: true; sampler: openSampler; allowed: !!panel.cal.vehicle }
        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            !!panel.alarms
            color:              panel.alarms && panel.alarms.count === 0 ? IteragriTheme.greenDark : IteragriTheme.amberDark
            text: {
                const a = panel.alarms
                if (!a) {
                    return ""
                }
                if (a.count === 0) {
                    return isFinite(a.nearest) ? qsTr("Tidak ada alarm palsu. Benda terdekat terbaca %1 m.").arg(Cal.fmt(a.nearest, 1))
                                               : qsTr("Tidak ada alarm palsu, tidak ada benda terbaca.")
                }
                return qsTr("%1 bacaan lebih dekat dari %2 m (terdekat %3 m). Biasanya radar terlalu menunduk dan melihat tanah: tegakkan dudukan radar, atau kurangi AGR_OBST_FOV.")
                           .arg(a.count).arg(Cal.fmt(panel.stopM, 1)).arg(Cal.fmt(a.nearest, 1))
            }
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             4
        title:              qsTr("Aksi rintangan")
        text:               qsTr("Script agri mengerem drone (BRAKE) di AUTO bila radar membaca benda lebih dekat dari jarak berhenti dan aksi = 1. Sudut: benda dalam ±sudut ini dari arah depan yang dihitung (proximity).")

        AgriCalNumber {
            Layout.fillWidth:   true
            follow:             true
            label:              qsTr("Jarak berhenti (AGR_OBST_M)")
            unit:               "m"
            decimals:           1
            value:              { panel.cal.revision; return panel.cal.value("AGR_OBST_M") }
            enabled:            panel.cal.exists("AGR_OBST_M") && !panel.cal.armed
            onEdited:           (v) => panel.cal.setValue("AGR_OBST_M", v)
        }
        AgriCalNumber {
            Layout.fillWidth:   true
            follow:             true
            label:              qsTr("Aksi: 0 lapor saja, 1 rem (AGR_OBST_ACT)")
            decimals:           0
            value:              { panel.cal.revision; return panel.cal.value("AGR_OBST_ACT") }
            enabled:            panel.cal.exists("AGR_OBST_ACT") && !panel.cal.armed
            onEdited:           (v) => panel.cal.setValue("AGR_OBST_ACT", v >= 1 ? 1 : 0)
        }
        AgriCalNumber {
            Layout.fillWidth:   true
            follow:             true
            label:              qsTr("Sudut kiri/kanan (AGR_OBST_FOV)")
            unit:               "°"
            decimals:           0
            value:              { panel.cal.revision; return panel.cal.value("AGR_OBST_FOV") }
            enabled:            panel.cal.exists("AGR_OBST_FOV") && !panel.cal.armed
            onEdited:           (v) => panel.cal.setValue("AGR_OBST_FOV", Math.max(5, Math.min(90, v)))
        }
    }
}
