import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Settings drawer page of the agri profile: ArduPilot sprayer parameters (AC_Sprayer).
ColumnLayout {
    spacing: ScreenTools.defaultFontPixelHeight * 0.5

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Sistem semprot")
        note:   qsTr("Parameter AC_Sprayer ArduPilot. Pompa dan spinner memakai output SERVOx_FUNCTION 22 (pompa) dan 23 (spinner). Isyarat tangki, debit dan titik henti datang dari script Lua agri (lihat docs/PROTOKOL_FC.md).")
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
}
