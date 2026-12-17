import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Register page (content comes with the account backend).
AuthFrame {
    title:      qsTr("Daftar akun")
    subtitle:   qsTr("Buat akun Iteragri untuk operator dan perusahaan Anda.")

    PlaceholderPanel {
        Layout.fillWidth:   true
        iconSource:         "/iteragri/icons/user.svg"
        title:              qsTr("Segera tersedia")
        text:               qsTr("Pendaftaran akun disiapkan bersama server login. Untuk sementara, gunakan tombol Masuk di halaman login.")
    }

    ShellButton {
        Layout.fillWidth:   true
        text:               qsTr("Kembali ke halaman masuk")
        iconSource:         "/iteragri/icons/arrow-left.svg"
        variant:            "secondary"
        onClicked:          mainWindow.showLogin()
    }
}
