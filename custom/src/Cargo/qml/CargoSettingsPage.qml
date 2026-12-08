import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Settings drawer page of the cargo profile: ArduPilot gripper and winch parameters.
ColumnLayout {
    spacing: ScreenTools.defaultFontPixelHeight * 0.5

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Gripper")
        note:   qsTr("Pengait muatan (AP_Gripper). Perintah lepas/kunci dari aplikasi memakai MAV_CMD_DO_GRIPPER.")
        params: [
            { name: "GRIP_ENABLE",  label: qsTr("Aktifkan gripper") },
            { name: "GRIP_TYPE",    label: qsTr("Jenis gripper") },
            { name: "GRIP_GRAB",    label: qsTr("PWM kunci") },
            { name: "GRIP_RELEASE", label: qsTr("PWM lepas") },
            { name: "GRIP_NEUTRAL", label: qsTr("PWM netral") },
            { name: "GRIP_REGRAB",  label: qsTr("Kunci ulang otomatis (s)") }
        ]
    }

    ParamListPage {
        Layout.fillWidth: true
        title:  qsTr("Winch")
        note:   qsTr("Winch (AP_Winch). Status tali dikirim sebagai WINCH_STATUS dan tampil di strip bawah.")
        params: [
            { name: "WINCH_TYPE",     label: qsTr("Jenis winch") },
            { name: "WINCH_RATE_MAX", label: qsTr("Kecepatan maksimum (m/s)") },
            { name: "WINCH_POS_P",    label: qsTr("Gain posisi") },
            { name: "WINCH_OPTIONS",  label: qsTr("Opsi winch") }
        ]
    }
}
