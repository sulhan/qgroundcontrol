import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Shown while no vehicle is connected: one-tap connections for ArduPilot SITL testing.
///  - UDP 14550 is always listening (QGC auto-connect): sim_vehicle.py / MAVProxy default.
///  - TCP host:port: SITL without MAVProxy (5760), or extra SITL serial ports (5762/5763).
///  - Extra UDP listen port: MAVProxy's second output (14551) or a custom --out.
Rectangle {
    id:           _root
    width:        mainLayout.implicitWidth + (_margin * 2)
    height:       mainLayout.implicitHeight + (_margin * 2)
    radius:       ScreenTools.defaultFontPixelWidth / 2
    color:        Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.92)
    border.color: qgcPal.groupBorder
    border.width: 1

    property var  agriManager
    property bool expanded:   true
    property real _margin:    ScreenTools.defaultFontPixelWidth * 0.6
    property real _smallFont: ScreenTools.smallFontPointSize
    property string _error:   ""

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    ColumnLayout {
        id:               mainLayout
        anchors.centerIn: parent
        spacing:          _margin / 2

        RowLayout {
            spacing: _margin

            QGCColoredImage {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 0.6
                Layout.preferredHeight: Layout.preferredWidth
                source:                 _root.expanded ? "/InstrumentValueIcons/arrow-simple-down.svg" : "/InstrumentValueIcons/arrow-simple-right.svg"
                color:                  qgcPal.text
            }
            QGCLabel {
                text:      qsTr("Belum ada drone terhubung · Koneksi uji (SITL)")
                font.bold: true

                MouseArea {
                    anchors.fill: parent
                    onClicked:    _root.expanded = !_root.expanded
                }
            }
        }

        QGCLabel {
            visible:        _root.expanded
            font.pointSize: _smallFont
            text:           qsTr("UDP 14550 sudah mendengarkan otomatis (sim_vehicle.py / MAVProxy, telemetri WiFi).")
        }

        GridLayout {
            visible:       _root.expanded
            columns:       4
            columnSpacing: _margin
            rowSpacing:    _margin / 2

            QGCLabel { text: qsTr("TCP"); font.pointSize: _smallFont }
            QGCTextField {
                id:                     tcpHost
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 14
                text:                   agriManager ? agriManager.sitlHost : "127.0.0.1"
                inputMethodHints:       Qt.ImhNoAutoUppercase | Qt.ImhPreferNumbers
            }
            QGCTextField {
                id:                     tcpPort
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 7
                text:                   agriManager ? agriManager.sitlTcpPort : "5760"
                inputMethodHints:       Qt.ImhDigitsOnly
                validator:              IntValidator { bottom: 1; top: 65535 }
            }
            QGCButton {
                text:      qsTr("Hubungkan")
                pointSize: _smallFont
                onClicked: {
                    _root._error = agriManager.connectSitlTcp(tcpHost.text, parseInt(tcpPort.text)) ? "" : qsTr("Alamat atau port TCP tidak valid")
                }
            }

            QGCLabel { text: qsTr("UDP"); font.pointSize: _smallFont }
            QGCLabel {
                Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 14
                font.pointSize:        _smallFont
                text:                  qsTr("dengarkan port")
            }
            QGCTextField {
                id:                     udpPort
                Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 7
                text:                   agriManager ? agriManager.sitlUdpPort : "14551"
                inputMethodHints:       Qt.ImhDigitsOnly
                validator:              IntValidator { bottom: 1; top: 65535 }
            }
            QGCButton {
                text:      qsTr("Dengarkan")
                pointSize: _smallFont
                onClicked: {
                    _root._error = agriManager.connectSitlUdp(parseInt(udpPort.text)) ? "" : qsTr("Port UDP tidak valid")
                }
            }
        }

        QGCLabel {
            visible:        _root.expanded && _root._error !== ""
            font.pointSize: _smallFont
            color:          qgcPal.warningText
            text:           _root._error
        }

        QGCLabel {
            visible:          _root.expanded
            Layout.maximumWidth: ScreenTools.defaultFontPixelWidth * 48
            wrapMode:         Text.WordWrap
            font.pointSize:   _smallFont
            text:             qsTr("SITL tanpa MAVProxy: TCP 127.0.0.1:5760. Dari tablet ke SITL di komputer: isi IP komputer, port 5762 atau 5763, atau jalankan MAVProxy dengan --out=udp:IP_TABLET:14550.")
        }

        QGCButton {
            visible:   _root.expanded
            text:      qsTr("Pengaturan koneksi lain...")
            pointSize: _smallFont
            onClicked: mainWindow.showSettingsTool("Comm Links")
        }
    }
}
