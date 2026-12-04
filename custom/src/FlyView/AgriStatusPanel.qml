import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Agri status of the active vehicle: state, tank, flow, sensors and refill actions.
Rectangle {
    id:      _root
    width:   mainLayout.implicitWidth + (_margin * 2)
    height:  mainLayout.implicitHeight + (_margin * 2)
    radius:  ScreenTools.defaultFontPixelWidth / 2
    color:   Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.85)
    border.color: qgcPal.text
    border.width: _status && _status.needsAttention ? 2 : 0

    property var  status                                    ///< AgriVehicleStatus of the active vehicle
    property var  _status:   status
    property bool _haveTlm:  _status ? _status.telemetryAvailable : false
    property real _margin:   ScreenTools.defaultFontPixelWidth * 0.75
    property real _barWidth: ScreenTools.defaultFontPixelWidth * 22

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    /// Colour per AgriProtocol state (see AgriProtocol.h)
    function stateColor(state) {
        switch (state) {
        case 1:  return "#2e9e44"   // spraying
        case 2:  return "#f0ad4e"   // paused
        case 3:  return "#d93025"   // tank empty
        case 4:  return "#f0ad4e"   // returning
        case 5:  return "#1a73e8"   // landed, waiting refill
        case 6:  return "#00a3a3"   // ready
        case 7:  return "#1a73e8"   // resuming
        case 8:  return "#5f6368"   // done
        case 9:  return "#d93025"   // fault
        default: return "#5f6368"
        }
    }

    function tankColor(percent) {
        if (percent < 0)   return qgcPal.colorGrey
        if (percent < 15)  return qgcPal.colorRed
        if (percent < 35)  return qgcPal.colorOrange
        return qgcPal.colorGreen
    }

    ColumnLayout {
        id:               mainLayout
        anchors.centerIn: parent
        spacing:          _margin / 2

        RowLayout {
            spacing: _margin

            QGCLabel {
                text:      qsTr("Agri #%1").arg(_status ? _status.vehicleId : "-")
                font.bold: true
            }
            Rectangle {
                Layout.preferredWidth:  stateText.implicitWidth + _margin * 2
                Layout.preferredHeight: stateText.implicitHeight + _margin / 2
                radius:                 height / 2
                color:                  _haveTlm ? stateColor(_status.state) : qgcPal.colorGrey

                QGCLabel {
                    id:               stateText
                    anchors.centerIn: parent
                    color:            "white"
                    text:             _haveTlm ? _status.stateText : qsTr("Tidak ada data agri")
                }
            }
        }

        // ---- tank level ---------------------------------------------------------
        ColumnLayout {
            spacing: 2
            visible: _haveTlm

            QGCLabel {
                text: _status && _status.tankPercent >= 0
                      ? qsTr("Tangki: %1 / %2 L (%3%)").arg(_status.tankLiters.toFixed(1)).arg(_status.tankCapacity.toFixed(0)).arg(_status.tankPercent.toFixed(0))
                      : qsTr("Tangki: %1 L").arg(_status ? _status.tankLiters.toFixed(1) : "-")
            }
            Rectangle {
                Layout.preferredWidth:  _barWidth
                Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 0.6
                radius:                 height / 2
                color:                  qgcPal.windowShade

                Rectangle {
                    width:  _status && _status.tankPercent > 0 ? parent.width * _status.tankPercent / 100 : 0
                    height: parent.height
                    radius: parent.radius
                    color:  tankColor(_status ? _status.tankPercent : -1)
                }
            }
        }

        GridLayout {
            columns:       2
            columnSpacing: _margin * 2
            rowSpacing:    0
            visible:       _haveTlm

            QGCLabel { text: qsTr("Debit") }
            QGCLabel { text: _status ? qsTr("%1 L/menit").arg(_status.flowLpm.toFixed(2)) : "-" }

            QGCLabel { text: qsTr("Pelampung") }
            QGCLabel {
                text:  !_status || !_status.floatKnown ? "-" : (_status.floatHasLiquid ? qsTr("Ada cairan") : qsTr("KOSONG"))
                color: _status && _status.floatKnown && !_status.floatHasLiquid ? qgcPal.colorRed : qgcPal.text
            }

            QGCLabel { text: qsTr("Rintangan") }
            QGCLabel {
                text:  !_status || _status.obstacleDistance < 0 ? qsTr("Aman") : qsTr("%1 m").arg(_status.obstacleDistance.toFixed(1))
                color: _status && _status.obstacleDistance >= 0 && _status.obstacleDistance < 5 ? qgcPal.colorRed : qgcPal.text
            }

            QGCLabel { text: qsTr("Tersemprot") }
            QGCLabel { text: _status ? qsTr("%1 ha").arg(_status.areaHa.toFixed(2)) : "-" }

            QGCLabel { text: qsTr("Titik henti"); visible: _status && _status.hasBreakpoint }
            QGCLabel { text: _status ? qsTr("WP %1").arg(_status.breakpointWp) : ""; visible: _status && _status.hasBreakpoint }
        }

        // ---- actions --------------------------------------------------------------
        QGCDelayButton {
            Layout.fillWidth: true
            visible:          _status && _status.canResume
            delay:            1500
            text:             qsTr("Tahan: Lanjutkan semprot")
            onActivated:      _status.resume()
        }

        RowLayout {
            Layout.fillWidth: true
            spacing:          _margin
            visible:          _haveTlm

            QGCButton {
                Layout.fillWidth: true
                text:             qsTr("Pause")
                enabled:          _status && (_status.state === 1 || _status.state === 7)
                onClicked:        _status.pause()
            }
            QGCButton {
                Layout.fillWidth: true
                text:             qsTr("Pulang isi ulang")
                enabled:          _status && (_status.state === 1 || _status.state === 2)
                onClicked:        _status.returnToRefill()
            }
        }

        QGCButton {
            Layout.fillWidth: true
            text:             qsTr("Hapus titik henti")
            visible:          _haveTlm && _status.hasBreakpoint && (_status.state === 0 || _status.state === 5 || _status.state === 6 || _status.state === 8)
            onClicked:        _status.clearBreakpoint()
        }
    }
}
