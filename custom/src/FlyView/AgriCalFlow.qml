import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

import "AgriCalibration.js" as Cal

/// Aircraft > Kalibrasi > Waterflow (Hall flow sensor on M13 = GPIO 62, ArduPilot fuel-flow
/// battery monitor BATTn, BATTn_AMP_PERVLT = millilitres per pulse):
///   1 parameters, "Atur sesuai wiring" (SERVO13_FUNCTION -1, BATT2_MONITOR 11, BATT2_CURR_PIN 62,
///     AGR_FLOW_IDX 2)
///   2 start value from the datasheet pulses per litre
///   3 pump test into a measuring jug (script v1.9 PUMP_TEST): counted volume (AG_VOL) vs the jug
///     -> new BATTn_AMP_PERVLT
///   4 flow at the tested output % (hover flow for spraying tree by tree at SPRAY_PUMP_MIN)
ColumnLayout {
    id:      panel
    spacing: ScreenTools.defaultFontPixelHeight * 0.6

    property var    cal
    property string applyNote
    property string kNote
    property string saveNote
    property string pumpNote
    property real   kFactor:    NaN
    property real   pct:        60
    property real   seconds:    30
    property string phase:      "idle"      // idle | running | settling | done
    property real   vol0:       NaN
    property double t0:         0
    property real   runS:       0
    property bool   started:    false
    property bool   manualStop: false
    property real   countedL:   NaN
    property real   jugMl:      NaN

    readonly property int    idx:        { cal.revision; const v = cal.value("AGR_FLOW_IDX"); return isFinite(v) ? Math.round(v) : 0 }
    readonly property int    useIdx:     idx > 0 ? idx : 2
    readonly property string bpre:       cal.battPrefix(useIdx)
    readonly property real   mlPerPulse: { cal.revision; return cal.value(bpre + "AMP_PERVLT") }
    readonly property real   pumpMin:    { cal.revision; return cal.value("SPRAY_PUMP_MIN") }

    readonly property real   flowLive:   cal.status ? cal.status.flowLpm : 0
    readonly property real   volLive:    cal.status ? cal.status.volumeLiters : -1
    readonly property real   pumpLeft:   cal.status ? cal.status.pumpSeconds : 0
    readonly property bool   healthy:    { cal.revision; return idx > 0 && cal.value(bpre + "MONITOR") === 11 && !(cal.value(bpre + "LOW_VOLT") > 0) && cal.scriptV19 }

    readonly property var    scale:      phase === "done" ? Cal.flowScale(mlPerPulse, countedL, jugMl) : null
    readonly property real   jugFlow:    Cal.flowLpm(jugMl, runS)
    readonly property real   liveMl:     (phase === "running" || phase === "settling") && volLive >= 0 ? (volLive - vol0) * 1000 : NaN

    function startPump() {
        if (!cal.status) {
            return
        }
        vol0 = volLive
        t0 = Date.now()
        started = false
        manualStop = false
        countedL = NaN
        jugMl = NaN
        saveNote = ""
        pumpNote = ""
        phase = "running"
        cal.status.pumpTest(seconds, pct)
        watchdog.restart()
    }
    function stopPump() {
        if (cal.status) {
            cal.status.pumpTest(0, pct)
        }
        if (phase === "running") {
            manualStop = true
            _finish()
        }
    }
    function _finish() {
        runS = manualStop ? Math.min(seconds, (Date.now() - t0) / 1000) : seconds
        phase = "settling"
        settle.restart()       // the last AG_VOL arrives up to a second later
    }

    onPumpLeftChanged: {
        if (phase !== "running") {
            return
        }
        if (pumpLeft > 0) {
            started = true
        } else if (started) {
            _finish()
        }
    }
    Timer {
        id:         settle
        interval:   1600
        onTriggered: {
            panel.countedL = panel.volLive >= 0 ? panel.volLive - panel.vol0 : NaN
            panel.phase = "done"
        }
    }
    Timer {
        id:         watchdog
        interval:   4000
        onTriggered: {
            if (panel.phase === "running" && !panel.started) {
                panel.phase = "idle"
                panel.pumpNote = qsTr("Pompa tidak jalan. Lihat pesan FC \"uji pompa ditolak: ...\" (drone armed, tidak ada SERVOx_FUNCTION 22, atau script lebih lama dari v1.9).")
            }
        }
    }

    AgriCalLive {
        Layout.fillWidth:   true
        label:              qsTr("WATERFLOW")
        value:              panel.cal.scriptLive ? Cal.fmt(panel.flowLive, 2) : "—"
        unit:               panel.cal.scriptLive ? qsTr("L/mnt") : ""
        detail:             panel.volLive >= 0 ? qsTr("terhitung %1 L sejak script mulai").arg(Cal.fmt(panel.volLive, 3))
                                               : qsTr("volume terhitung perlu script agri v1.9")
        source:             panel.idx > 0 ? qsTr("dari %1 (fuel flow) lewat script agri").arg(panel.bpre + "MONITOR")
                                          : qsTr("AGR_FLOW_IDX = 0: belum ada sensor flow, debit hanya perkiraan")
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             1
        title:              qsTr("Parameter waterflow")
        stepState:          panel.healthy ? "ok" : "warn"
        text:               qsTr("Sensor di M13 (GPIO 62) lewat papan antarmuka. ArduPilot menghitung pulsa sebagai monitor fuel flow; script agri membacanya lewat AGR_FLOW_IDX. BATT2_CURR_PIN dan BATT2_AMP_PERVLT baru muncul setelah BATT2_MONITOR = 11 dan reboot. BATT2_LOW_VOLT harus 0: monitor flow selalu melapor 1,0 V, dengan default Copter 10,5 V FC menolak arming.")

        AgriCalParamList {
            Layout.fillWidth:   true
            cal:                panel.cal
            rows: [
                { name: "AGR_FLOW_IDX",             label: qsTr("Script membaca BATTn"),       expect: 2 },
                { name: panel.bpre + "MONITOR",     label: qsTr("Jenis monitor (11 = fuel flow)"), expect: 11 },
                { name: panel.bpre + "CURR_PIN",    label: qsTr("Pin pulsa (62 = M13)"),       expect: 62 },
                { name: "SERVO13_FUNCTION",         label: qsTr("M13 jadi GPIO (-1)"),          expect: -1 },
                { name: panel.bpre + "LOW_VOLT",    label: qsTr("Failsafe tegangan mati (0): monitor flow selalu 1 V"), expect: 0 },
                { name: panel.bpre + "AMP_PERVLT",  label: qsTr("mL per pulsa (langkah 2–3)"),  decimals: 4 }
            ]
        }
        RowLayout {
            spacing: ScreenTools.defaultFontPixelWidth
            QGCButton {
                text:       qsTr("Atur sesuai wiring (BATT2, M13)")
                enabled:    !!panel.cal.vehicle && !panel.cal.armed
                onClicked:  panel.cal.applyParams(qsTr("Waterflow di M13"), [
                                { name: "SERVO13_FUNCTION", value: -1 },
                                { name: "BATT2_MONITOR",    value: 11 },
                                { name: "BATT2_CURR_PIN",   value: 62 },
                                { name: "BATT2_LOW_VOLT",   value: 0 },
                                { name: "BATT2_CRT_VOLT",   value: 0 },
                                { name: "AGR_FLOW_IDX",     value: 2 }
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
        title:              qsTr("Nilai awal dari datasheet")
        stepState:          panel.mlPerPulse > 0 ? "ok" : ""
        text:               panel.mlPerPulse > 0
                            ? qsTr("Sekarang %1 = %2 mL per pulsa (≈ %3 pulsa per liter). Isi ulang hanya bila sensor diganti.")
                                .arg(panel.bpre + "AMP_PERVLT").arg(Cal.fmt(panel.mlPerPulse, 4)).arg(Cal.fmt(1000 / panel.mlPerPulse, 0))
                            : qsTr("Isi jumlah pulsa per liter dari datasheet sensor (misal 450 untuk YF-S201, 5880 untuk YF-S401). Tanpa nilai awal, volume terhitung selalu 0.")

        AgriCalNumber {
            Layout.fillWidth:   true
            label:              qsTr("Pulsa per liter (datasheet)")
            unit:               qsTr("pulsa/L")
            decimals:           0
            value:              panel.kFactor
            onEdited:           (v) => panel.kFactor = v
        }
        QGCButton {
            readonly property real _ml: Cal.mlPerPulseFromK(panel.kFactor)
            text:       isFinite(_ml) ? qsTr("Simpan %1 = %2").arg(panel.bpre + "AMP_PERVLT").arg(Cal.fmt(_ml, 4)) : qsTr("Simpan nilai awal")
            enabled:    isFinite(_ml) && panel.cal.exists(panel.bpre + "AMP_PERVLT") && !panel.cal.armed
            onClicked: {
                if (panel.cal.setValue(panel.bpre + "AMP_PERVLT", _ml)) {
                    panel.kNote = qsTr("Tersimpan. Lanjutkan dengan uji pompa untuk nilai yang tepat.")
                }
            }
        }
        QGCLabel {
            Layout.fillWidth:   true
            text:               panel.kNote
            visible:            text !== ""
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.greenDark
        }
    }

    AgriCalStep {
        Layout.fillWidth:   true
        number:             3
        title:              qsTr("Uji pompa ke wadah takar")
        stepState:          panel.saveNote !== "" ? "ok" : (panel.scale && !panel.scale.ok ? "warn" : "")
        text:               qsTr("Isi tangki. Lepas baling-baling. Arahkan nozzle ke wadah takar (gelas ukur atau ember berskala). Drone disarm; saklar safety harus mati atau BRD_SAFETY_DEFLT = 0 agar output pompa aktif. Pompa berhenti sendiri setelah waktunya habis.")

        AgriCalNumber {
            Layout.fillWidth:   true
            label:              qsTr("Output pompa")
            unit:               "%"
            decimals:           0
            value:              panel.pct
            enabled:            panel.phase !== "running"
            onEdited:           (v) => panel.pct = Math.max(5, Math.min(100, v))
        }
        AgriCalNumber {
            Layout.fillWidth:   true
            label:              qsTr("Lama pompa (maks. 120)")
            unit:               qsTr("detik")
            decimals:           0
            value:              panel.seconds
            enabled:            panel.phase !== "running"
            onEdited:           (v) => panel.seconds = Math.max(3, Math.min(120, v))
        }
        Flow {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth
            QGCButton {
                text:       panel.phase === "running" ? qsTr("Stop pompa") : qsTr("Mulai pompa")
                primary:    true
                enabled:    panel.phase === "running" || (!!panel.cal.status && panel.cal.scriptV19 && !panel.cal.armed && panel.phase !== "settling")
                onClicked:  panel.phase === "running" ? panel.stopPump() : panel.startPump()
            }
            QGCButton {
                text:       qsTr("Pakai SPRAY_PUMP_MIN (%1 %)").arg(Cal.fmt(panel.pumpMin, 0))
                visible:    isFinite(panel.pumpMin) && panel.pumpMin > 0
                enabled:    panel.phase !== "running"
                onClicked:  panel.pct = Math.max(5, Math.min(100, panel.pumpMin))
            }
        }
        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            panel.phase === "running" || panel.phase === "settling"
            color:              IteragriTheme.primary
            font.bold:          true
            text:               panel.phase === "settling" ? qsTr("Pompa berhenti, menunggu hitungan terakhir...")
                                                           : (panel.started ? qsTr("Pompa jalan %1 %, sisa %2 s · terhitung %3 mL · debit %4 L/mnt")
                                                                                .arg(Cal.fmt(panel.pct, 0)).arg(Cal.fmt(panel.pumpLeft, 0))
                                                                                .arg(Cal.fmt(panel.liveMl, 0)).arg(Cal.fmt(panel.flowLive, 2))
                                                                            : qsTr("Menunggu pompa jalan..."))
        }
        QGCLabel {
            Layout.fillWidth:   true
            text:               panel.pumpNote
            visible:            text !== ""
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.amberDark
        }
        QGCLabel {
            Layout.fillWidth:   true
            visible:            panel.phase === "done"
            wrapMode:           Text.WordWrap
            color:              IteragriTheme.navy
            text:               qsTr("Sensor menghitung %1 mL dalam %2 s. Ukur isi wadah lalu isi di bawah.").arg(Cal.fmt(panel.countedL * 1000, 0)).arg(Cal.fmt(panel.runS, 0))
        }
        AgriCalNumber {
            Layout.fillWidth:   true
            visible:            panel.phase === "done"
            label:              qsTr("Volume di wadah")
            unit:               "mL"
            decimals:           0
            value:              panel.jugMl
            onEdited:           (v) => panel.jugMl = v
        }
        QGCLabel {
            Layout.fillWidth:   true
            visible:            !!panel.scale && isFinite(panel.jugMl)
            wrapMode:           Text.WordWrap
            color:              panel.scale && panel.scale.ok && !panel.scale.large ? IteragriTheme.navy : IteragriTheme.amberDark
            text: {
                const s = panel.scale
                if (!s) {
                    return ""
                }
                if (!s.ok) {
                    return ({
                        mlPerPulse: qsTr("Isi nilai awal di langkah 2 dulu."),
                        noPulses:   qsTr("Sensor hampir tidak menghitung (< 20 mL). Cek kabel sinyal ke M13, papan antarmuka, SERVO13_FUNCTION = -1, BATT2_CURR_PIN = 62, lalu reboot. Pesan FC \"FuelFlow: Failed to attach to pin\" berarti pin belum jadi GPIO."),
                        jug:        qsTr("Isi volume wadah (minimal 50 mL; makin banyak makin teliti)."),
                        range:      qsTr("Selisih terlalu besar (faktor %1). Cek pulsa per liter datasheet dan kabel sinyal sebelum menyimpan.").arg(Cal.fmt(s.factor, 2))
                    })[s.reason] || ""
                }
                let t = qsTr("Selisih sensor %1 %. %2: %3 → %4 mL per pulsa (≈ %5 pulsa/L).")
                           .arg(Cal.fmt(s.errorPct, 1)).arg(panel.bpre + "AMP_PERVLT")
                           .arg(Cal.fmt(panel.mlPerPulse, 4)).arg(Cal.fmt(s.mlPerPulse, 4)).arg(Cal.fmt(s.pulsesPerL, 0))
                if (s.large) {
                    t += " " + qsTr("Perubahan besar: pastikan wadah menampung semua cairan dan selang sudah terisi sebelum uji.")
                }
                return t
            }
        }
        QGCButton {
            visible:    panel.phase === "done"
            text:       panel.scale && panel.scale.ok ? qsTr("Simpan %1 = %2").arg(panel.bpre + "AMP_PERVLT").arg(Cal.fmt(panel.scale.mlPerPulse, 4))
                                                      : qsTr("Simpan")
            enabled:    !!panel.scale && panel.scale.ok && panel.cal.exists(panel.bpre + "AMP_PERVLT") && !panel.cal.armed
            onClicked: {
                if (panel.cal.setValue(panel.bpre + "AMP_PERVLT", panel.scale.mlPerPulse)) {
                    panel.saveNote = qsTr("Tersimpan. Ulangi uji pompa sampai selisih di bawah 3 %.")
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
        number:             4
        title:              qsTr("Debit pompa")
        stepState:          isFinite(panel.jugFlow) ? "ok" : ""
        text:               isFinite(panel.jugFlow)
                            ? qsTr("Debit pada output %1 % = %2 L/mnt (isi wadah dibagi lama pompa).").arg(Cal.fmt(panel.pct, 0)).arg(Cal.fmt(panel.jugFlow, 2))
                              + (Math.abs(panel.pct - panel.pumpMin) < 0.5
                                 ? " " + qsTr("Ini output SPRAY_PUMP_MIN: isi \"Debit saat hover\" di rencana semprot per pohon dengan nilai ini.")
                                 : " " + qsTr("Untuk debit saat hover (semprot per pohon), uji dengan tombol Pakai SPRAY_PUMP_MIN."))
                            : qsTr("Setelah uji pompa dan isi wadah diisi, debit pompa pada output itu tampil di sini.")
    }
}
