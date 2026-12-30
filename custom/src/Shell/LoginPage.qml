import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Login page. The backend is not connected yet: "Masuk" opens the app directly.
AuthFrame {
    id:         page
    title:      qsTr("Masuk")
    subtitle:   qsTr("Masuk untuk mengelola drone dan misi Anda.")

    function _submit() {
        // TODO(backend): send userField.text / passwordField.text / captchaField.text + captcha.code
        mainWindow.showHome()
    }

    ShellTextField {
        id:                 userField
        Layout.fillWidth:   true
        label:              qsTr("Username / email / no. telepon")
        placeholder:        qsTr("mis. budi, budi@contoh.com, 0812xxxx")
        iconSource:         "/iteragri/icons/user.svg"
        onAccepted:         passwordField.field.forceActiveFocus()
    }

    ShellTextField {
        id:                 passwordField
        Layout.fillWidth:   true
        label:              qsTr("Kata sandi")
        placeholder:        qsTr("Kata sandi")
        iconSource:         "/iteragri/icons/lock.svg"
        password:           true
        onAccepted:         captchaField.field.forceActiveFocus()
    }

    // Captcha
    ColumnLayout {
        Layout.fillWidth:   true
        spacing:            ScreenTools.defaultFontPixelHeight * 0.3

        QGCLabel {
            text:           qsTr("Kode verifikasi")
            font.bold:      true
            font.pointSize: ScreenTools.smallFontPointSize
            color:          IteragriTheme.navy
        }

        RowLayout {
            Layout.fillWidth:   true
            spacing:            ScreenTools.defaultFontPixelWidth

            Captcha {
                id: captcha
            }

            Rectangle {
                Layout.preferredWidth:  captcha.height
                Layout.preferredHeight: captcha.height
                radius:                 height * 0.2
                color:                  refreshMouse.pressed ? IteragriTheme.border : IteragriTheme.pageBackground

                QGCColoredImage {
                    anchors.centerIn:   parent
                    width:              parent.width * 0.5
                    height:             width
                    source:             "/iteragri/icons/refresh.svg"
                    color:              IteragriTheme.primary
                }
                QGCMouseArea {
                    id:             refreshMouse
                    anchors.fill:   parent
                    onClicked:      captcha.regenerate()
                }
            }

            ShellTextField {
                id:                 captchaField
                Layout.fillWidth:   true
                placeholder:        qsTr("Ketik kode")
                onAccepted:         page._submit()
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true

        QGCCheckBox {
            text:       qsTr("Ingat saya")
            checked:    true
        }
        Item { Layout.fillWidth: true }
        QGCLabel {
            text:           qsTr("Lupa kata sandi?")
            color:          IteragriTheme.primary
            font.bold:      true
            QGCMouseArea {
                anchors.fill:   parent
                onClicked:      mainWindow.showForgotPassword()
            }
        }
    }

    ShellButton {
        Layout.fillWidth:   true
        text:               qsTr("Masuk")
        large:              true
        onClicked:          page._submit()
    }

    RowLayout {
        Layout.alignment:   Qt.AlignHCenter
        spacing:            ScreenTools.defaultFontPixelWidth * 0.5

        QGCLabel {
            text:   qsTr("Belum punya akun?")
            color:  IteragriTheme.textMuted
        }
        QGCLabel {
            text:       qsTr("Daftar")
            color:      IteragriTheme.primary
            font.bold:  true
            QGCMouseArea {
                anchors.fill:   parent
                onClicked:      mainWindow.showRegister()
            }
        }
    }

    QGCLabel {
        Layout.fillWidth:   true
        text:               qsTr("Mode uji: login belum terhubung ke server. Tombol Masuk langsung membuka aplikasi.")
        wrapMode:           Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
        font.pointSize:     ScreenTools.smallFontPointSize
        color:              IteragriTheme.amberDark
    }
}
