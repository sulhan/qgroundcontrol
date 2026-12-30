import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Agri parameters of the active drone (Aircraft page > Sistem semprot):
/// script status, ArduPilot sprayer (AC_Sprayer) and the agri Lua script (AGR_*, iteragri_agri.lua).
ColumnLayout {
    spacing: ScreenTools.defaultFontPixelHeight

    // Is iteragri_agri.lua running on this drone? What to do if not.
    AgriScriptStatus {
        Layout.fillWidth: true
    }

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Sistem semprot")
        note:   qsTr("Parameter AC_Sprayer ArduPilot. Pompa dan spinner memakai output SERVOx_FUNCTION 22 (pompa) dan 23 (spinner).")
        params: [
            { name: "SPRAY_ENABLE",    label: qsTr("Aktifkan penyemprot") },
            { name: "SPRAY_PUMP_RATE", label: qsTr("Laju pompa (% per m/s)") },
            { name: "SPRAY_PUMP_MIN",  label: qsTr("Pompa minimum (%)") },
            { name: "SPRAY_SPINNER",   label: qsTr("PWM spinner") },
            { name: "SPRAY_SPEED_MIN", label: qsTr("Kecepatan minimum (cm/s)") },
            { name: "WPNAV_RFND_USE",  label: qsTr("Ikuti terrain dengan radar bawah") },
            { name: "PRX1_TYPE",       label: qsTr("Radar penghindar (proximity)") }
        ]
    }

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Script agri (Lua)")
        note:   qsTr("Parameter script iteragri_agri.lua (tangki, debit, pelampung, rintangan, titik henti). Kalibrasi sensor: tab Kalibrasi. Muncul setelah SCR_ENABLE = 1, script disalin ke APM/scripts, FC di-reboot, lalu parameter dimuat ulang. AGR_DUMMY: 0 = sensor asli, 1 = demo tampilan (data dummy, drone tidak digerakkan), 2 = simulasi SITL (data dummy mengikuti terbang).")
        params: [
            { name: "AGR_ENABLE",   label: qsTr("Aktifkan script agri") },
            { name: "AGR_DUMMY",    label: qsTr("Sumber data (0 asli, 1 demo, 2 SITL)") },
            { name: "AGR_TANK_L",   label: qsTr("Kapasitas tangki (L)") },
            { name: "AGR_EMPTY_L",  label: qsTr("Ambang tangki habis (L)") },
            { name: "AGR_SWATH_M",  label: qsTr("Lebar semprot untuk hitung luas (m)") },
            { name: "AGR_FLOW_LPM", label: qsTr("Debit nominal data dummy (L/mnt)") },
            { name: "AGR_FLOW_IDX", label: qsTr("Monitor flow: nomor BATTn fuel-flow (0 = tidak ada)") },
            { name: "AGR_FLT_ADC",  label: qsTr("Pin analog pelampung (X7 ADC 6V6 = 18, -1 = tidak ada)") },
            { name: "AGR_FLT_PIN",  label: qsTr("Pin GPIO pelampung (-1 = tidak ada)") },
            { name: "AGR_FLT_THR",  label: qsTr("Ambang pelampung analog (V terbaca)") },
            { name: "AGR_FLT_INV",  label: qsTr("Pelampung terbalik (1 = rendah berarti ada cairan)") },
            { name: "AGR_OBST_M",   label: qsTr("Jarak rintangan untuk berhenti (m)") },
            { name: "AGR_OBST_ACT", label: qsTr("Aksi rintangan (0 lapor, 1 rem/BRAKE)") },
            { name: "AGR_OBST_FOV", label: qsTr("Radar depan proximity: sudut kiri/kanan (°)") },
            { name: "AGR_RES_ALT",  label: qsTr("Tinggi takeoff saat lanjut (m)") },
            { name: "AGR_BATT_MIN", label: qsTr("Baterai minimum untuk lanjut (%)") },
            { name: "AGR_REFILL_S", label: qsTr("Durasi isi ulang tanpa pelampung / dummy (s)") }
        ]
    }
}
