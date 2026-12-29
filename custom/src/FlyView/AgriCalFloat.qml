import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

import "AgriCalibration.js" as Cal

/// Aircraft > Kalibrasi > Pelampung (0/5 V float sensor on the X7 ADC 6V6 input = analog pin 18,
/// read by script v1.9; or a GPIO with AGR_FLT_PIN):
///   1 parameters, "Atur sesuai wiring" (AGR_FLT_ADC 18, AGR_FLT_PIN -1)
///   2 dry reading, 3 wet reading -> AGR_FLT_THR (middle, analog only) and AGR_FLT_INV
ColumnLayout {
    id:      panel
    spacing: ScreenTools.defaultFontPixelHeight * 0.6

    property var    cal
    property string applyNote
    property string saveNote

    readonly property bool  analog:     { cal.revision; return cal.value("AGR_FLT_ADC") >= 0 }
    readonly property bool  gpio:       { cal.revision; return !analog && cal.value("AGR_FLT_PIN") >= 0 }
    readonly property real  thr:        { cal.revision; return cal.value("AGR_FLT_THR") }
    readonly property bool  inv:        { cal.revision; return cal.value("AGR_FLT_INV") >= 1 }

    readonly property real  raw:        cal.status ? cal.status.floatRaw : -1
    readonly property bool  known:      !!cal.status && cal.status.floatKnown && cal.scriptLive
    readonly property bool  wet:        !!cal.status && cal.status.floatHasLiquid
    readonly property bool  healthy:    (analog || gpio) && raw >= 0

    readonly property var   dry:        drySampler.result
    readonly property var   wetRes:     wetSampler.result
    readonly property var   calib:      (dry && wetRes) ? Cal.floatCalibration(dry.mean, wetRes.mean, analog) : null

    AgriCalSampler { id: drySampler; durationMs: 3000; read: function() { return panel.raw } }
    AgriCalSampler { id: wetSampler; durationMs: 3000; read: function() { return panel.raw } }

    function _rawText(v) {
        if (!(v >= 0)) {
            return "—"
        }
        return panel.analog ? Cal.fmt(v, 2) : (v > 0.5 ? qsTr("HIGH") : qsTr("LOW"))
    }

    AgriCalLive {
        Layout.fillWidth:   true
        label:              qsTr("PELAMPUNG")
        value:              panel.known ? (panel.wet ? qsTr("Ada cairan") : qsTr("Kering")) : "—"
        valueColor:         panel.known ? (panel.wet ? IteragriTheme.green : "#ffb3b3") : "white"
        detail:             panel.raw >= 0 ? (panel.analog ? qsTr("input terbaca %1 V (ambang %2 V%3)").arg(panel._rawText(panel.raw)).arg(Cal.fmt(panel.thr, 2)).arg(panel.inv ? qsTr(", terbalik") : "")
                                                           : qsTr("input GPIO %1%2").arg(panel._rawText(panel.raw)).arg(panel.inv ? qsTr(", terbalik") : ""))
                                           : qsTr("belum ada bacaan input (perlu script agri v1.9 dan AGR_FLT_ADC atau AGR_FLT_PIN)")
        source:             panel.analog ? qsTr("ADC pin %1 (X7 ADC 6V6 = 18, terbaca setengah tegangan)").arg(Cal.fmt(panel.cal.value("AGR_FLT_ADC"), 0))
                                         : (panel.gpio ? qsTr("GPIO %1").arg(Cal.fmt(panel.cal.value("AGR_FLT_PIN"), 0)) : qsTr("belum ada input pelampung"))
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             1
        title:              qsTr("Parameter pelampung")
        stepState:          panel.analog || panel.gpio ? "ok" : "warn"
        text:               qsTr("Pelampung 0/5 V di port ADC (pin 3, ADC 6V6) lewat papan antarmuka. ArduPilot X7 membaca input ini setengah dari tegangan sebenarnya: 5 V terbaca ±2,5 V. Kalibrasi memakai angka terbaca.")

        AgriCalParamList {
            Layout.fillWidth:   true
            cal:                panel.cal
            rows: [
                { name: "AGR_FLT_ADC", label: qsTr("Pin analog (18 = ADC 6V6)"), expect: 18 },
                { name: "AGR_FLT_PIN", label: qsTr("Pin GPIO (-1 = tidak dipakai)"), expect: -1 },
                { name: "AGR_FLT_THR", label: qsTr("Ambang tegangan (langkah 3)"), decimals: 2 },
                { name: "AGR_FLT_INV", label: qsTr("Terbalik (langkah 3)") }
            ]
        }
        RowLayout {
            spacing: ScreenTools.defaultFontPixelWidth
            QGCButton {
                text:       qsTr("Atur sesuai wiring (ADC 6V6)")
                enabled:    !!panel.cal.vehicle && !panel.cal.armed
                onClicked:  panel.cal.applyParams(qsTr("Pelampung di ADC 6V6"), [
                                { name: "AGR_FLT_ADC", value: 18 },
                                { name: "AGR_FLT_PIN", value: -1 }
                            ], function(text) { panel.applyNote = text }, true)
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
        title:              qsTr("Sensor kering")
        stepState:          panel.dry && panel.dry.n > 0 ? "ok" : ""
        text:               qsTr("Kosongkan tangki sampai di bawah sensor (sensor kapasitif: tangki kosong di titik sensor). Lalu ukur.")

        AgriCalMeasure { Layout.fillWidth: true; sampler: drySampler; allowed: !!panel.cal.vehicle }
        QGCLabel {
            Layout.fillWidth:   true
            visible:            !!panel.dry
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.navy
            text:               !panel.dry ? "" : (panel.dry.n > 0 ? qsTr("Kering: %1 %2").arg(panel._rawText(panel.dry.mean)).arg(panel.analog ? "V" : "")
                                                                   : qsTr("Tidak ada bacaan input pelampung."))
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             3
        title:              qsTr("Sensor terendam")
        stepState:          panel.saveNote !== "" ? "ok" : (panel.calib && !panel.calib.ok ? "warn" : "")
        text:               qsTr("Isi tangki sampai di atas sensor, tunggu beberapa detik, lalu ukur.")

        AgriCalMeasure { Layout.fillWidth: true; sampler: wetSampler; allowed: !!panel.cal.vehicle }
        QGCLabel {
            Layout.fillWidth:   true
            visible:            !!panel.wetRes
            wrapMode:           Text.WordWrap
            color:              panel.calib && !panel.calib.ok ? IteragriTheme.amberDark : IteragriTheme.navy
            text: {
                if (!panel.wetRes) {
                    return ""
                }
                if (panel.wetRes.n === 0) {
                    return qsTr("Tidak ada bacaan input pelampung.")
                }
                let t = qsTr("Terendam: %1 %2.").arg(panel._rawText(panel.wetRes.mean)).arg(panel.analog ? "V" : "")
                const c = panel.calib
                if (!c) {
                    return t + " " + qsTr("Ukur juga keadaan kering (langkah 2).")
                }
                if (!c.ok) {
                    return t + " " + qsTr("Bacaan kering dan terendam hampir sama: sensor tidak berubah. Cek kabel OUT ke J4, catu 5 V sensor, dan posisi sensor.")
                }
                return t + " " + (panel.analog ? qsTr("Ambang %1 V di tengah, arah %2.").arg(Cal.fmt(c.threshold, 2)).arg(c.invert ? qsTr("terbalik (tegangan rendah = ada cairan)") : qsTr("normal (tegangan tinggi = ada cairan)"))
                                               : qsTr("Arah %1.").arg(c.invert ? qsTr("terbalik (LOW = ada cairan)") : qsTr("normal (HIGH = ada cairan)")))
            }
        }
        QGCButton {
            text:       panel.calib && panel.calib.ok ? (panel.analog ? qsTr("Simpan AGR_FLT_THR = %1, AGR_FLT_INV = %2").arg(Cal.fmt(panel.calib.threshold, 2)).arg(panel.calib.invert ? 1 : 0)
                                                                      : qsTr("Simpan AGR_FLT_INV = %1").arg(panel.calib.invert ? 1 : 0))
                                                      : qsTr("Simpan")
            enabled:    !!panel.calib && panel.calib.ok && panel.cal.exists("AGR_FLT_INV") && !panel.cal.armed
            onClicked: {
                let ok = panel.cal.setValue("AGR_FLT_INV", panel.calib.invert ? 1 : 0)
                if (panel.analog) {
                    ok = panel.cal.setValue("AGR_FLT_THR", Math.round(panel.calib.threshold * 100) / 100) && ok
                }
                if (ok) {
                    panel.saveNote = qsTr("Tersimpan. Cek: status di atas harus \"Ada cairan\" sekarang, dan \"Kering\" saat tangki kosong.")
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
}
