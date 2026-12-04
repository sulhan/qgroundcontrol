import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// One row per connected drone: battery, tank, agri state, quick actions.
/// Lets one operator supervise several sprayers and resume them after refilling.
Rectangle {
    id:     _root
    width:  mainLayout.implicitWidth + (_margin * 2)
    height: mainLayout.implicitHeight + (_margin * 2)
    radius: ScreenTools.defaultFontPixelWidth / 2
    color:  Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.85)

    property var  agriManager
    property var  _statuses:      agriManager ? agriManager.statuses : null
    property var  _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property real _margin:        ScreenTools.defaultFontPixelWidth * 0.75
    property real _cellWidth:     ScreenTools.defaultFontPixelWidth * 9

    /// Same colour coding as AgriStatusPanel
    property var  stateColorFn

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    function batteryText(vehicle) {
        if (!vehicle || vehicle.batteries.count === 0) {
            return "-"
        }
        var pct = vehicle.batteries.get(0).percentRemaining.rawValue
        return isNaN(pct) ? "-" : pct.toFixed(0) + "%"
    }

    ColumnLayout {
        id:               mainLayout
        anchors.centerIn: parent
        spacing:          _margin / 2

        RowLayout {
            spacing: _margin

            QGCLabel {
                text:      qsTr("Armada (%1 drone)").arg(_statuses ? _statuses.count : 0)
                font.bold: true
            }
            QGCDelayButton {
                delay:       1500
                enabled:     agriManager && agriManager.readyCount > 0
                text:        qsTr("Tahan: lanjutkan %1 yang siap").arg(agriManager ? agriManager.readyCount : 0)
                onActivated: agriManager.resumeAllReady()
            }
            QGCButton {
                text:      qsTr("Pause semua")
                onClicked: agriManager.pauseAll()
            }
        }

        // header row
        RowLayout {
            spacing: _margin
            QGCLabel { Layout.preferredWidth: _cellWidth * 0.6; text: qsTr("ID");        font.pointSize: ScreenTools.smallFontPointSize }
            QGCLabel { Layout.preferredWidth: _cellWidth;       text: qsTr("Mode");      font.pointSize: ScreenTools.smallFontPointSize }
            QGCLabel { Layout.preferredWidth: _cellWidth * 0.7; text: qsTr("Baterai");   font.pointSize: ScreenTools.smallFontPointSize }
            QGCLabel { Layout.preferredWidth: _cellWidth * 0.7; text: qsTr("Tangki");    font.pointSize: ScreenTools.smallFontPointSize }
            QGCLabel { Layout.preferredWidth: _cellWidth * 1.5; text: qsTr("Status");    font.pointSize: ScreenTools.smallFontPointSize }
            Item     { Layout.preferredWidth: _cellWidth * 1.6 }
        }

        Repeater {
            model: _statuses

            RowLayout {
                id:      row
                spacing: _margin

                property var  st:       object
                property var  vehicle:  object.vehicle
                property bool isActive: vehicle && vehicle === _activeVehicle

                QGCLabel {
                    Layout.preferredWidth: _cellWidth * 0.6
                    text:                  row.st.vehicleId
                    font.bold:             row.isActive
                }
                QGCLabel {
                    Layout.preferredWidth: _cellWidth
                    text:                  row.vehicle ? row.vehicle.flightMode : "-"
                    elide:                 Text.ElideRight
                }
                QGCLabel {
                    Layout.preferredWidth: _cellWidth * 0.7
                    text:                  batteryText(row.vehicle)
                }
                QGCLabel {
                    Layout.preferredWidth: _cellWidth * 0.7
                    text:                  row.st.tankPercent >= 0 ? row.st.tankPercent.toFixed(0) + "%" : (row.st.telemetryAvailable ? row.st.tankLiters.toFixed(1) + " L" : "-")
                    color:                 row.st.tankPercent >= 0 && row.st.tankPercent < 15 ? qgcPal.colorRed : qgcPal.text
                }
                Rectangle {
                    Layout.preferredWidth:  _cellWidth * 1.5
                    Layout.preferredHeight: stLabel.implicitHeight + 4
                    radius:                 height / 2
                    color:                  row.st.telemetryAvailable && stateColorFn ? stateColorFn(row.st.state) : qgcPal.colorGrey

                    QGCLabel {
                        id:               stLabel
                        anchors.centerIn: parent
                        width:            parent.width - 4
                        horizontalAlignment: Text.AlignHCenter
                        elide:            Text.ElideRight
                        color:            "white"
                        font.pointSize:   ScreenTools.smallFontPointSize
                        text:             row.st.telemetryAvailable ? row.st.stateText : qsTr("No data")
                    }
                }
                RowLayout {
                    Layout.preferredWidth: _cellWidth * 1.6
                    spacing:               _margin / 2

                    QGCButton {
                        text:      qsTr("Pilih")
                        enabled:   !row.isActive
                        onClicked: QGroundControl.multiVehicleManager.activeVehicle = row.vehicle
                    }
                    QGCDelayButton {
                        delay:       1500
                        visible:     row.st.canResume
                        text:        qsTr("Lanjut")
                        onActivated: row.st.resume()
                    }
                }
            }
        }
    }
}
