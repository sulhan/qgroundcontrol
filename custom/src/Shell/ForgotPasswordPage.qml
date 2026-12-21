import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Forgot-password page (content comes with the account backend).
AuthFrame {
    title:      qsTr("Lupa kata sandi")
    subtitle:   qsTr("Atur ulang kata sandi lewat email atau nomor telepon terdaftar.")

    PlaceholderPanel {
        Layout.fillWidth:   true
        iconSource:         "/iteragri/icons/mail.svg"
        title:              qsTr("Segera tersedia")
        text:               qsTr("Fitur atur ulang kata sandi disiapkan bersama server login.")
    }

    ShellButton {
        Layout.fillWidth:   true
        text:               qsTr("Kembali ke halaman masuk")
        iconSource:         "/iteragri/icons/arrow-left.svg"
        variant:            "secondary"
        onClicked:          mainWindow.showLogin()
    }
}
