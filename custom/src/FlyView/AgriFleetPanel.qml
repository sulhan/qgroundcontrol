import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// One row per connected drone: battery, tank, agri state, quick actions.
/// Lets one operator supervise several sprayers and resume them after refilling.
/// Tap the header to collapse it to a one-line summary.
Rectangle {
    id:           _root
    width:        mainLayout.implicitWidth + (_margin * 2)
    height:       mainLayout.implicitHeight + (_margin * 2)
    radius:       ScreenTools.defaultFontPixelWidth / 2
    color:        Qt.rgba(qgcPal.window.r, qgcPal.window.g, qgcPal.window.b, 0.9)
    border.color: qgcPal.groupBorder
    border.width: 1

    property var  agriManager
    property bool expanded:       true
    property var  _statuses:      agriManager ? agriManager.statuses : null
    property var  _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property real _margin:        ScreenTools.defaultFontPixelWidth * 0.5
    property real _cellWidth:     ScreenTools.defaultFontPixelWidth * 7
    property real _smallFont:     ScreenTools.smallFontPointSize

    /// Same colour coding as AgriStatusPanel
    property var  stateColorFn

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    function batteryText(vehicle) {
        if (!vehicle || vehicle.batteries.count === 0) {
            return "-"
        }
        let pct = vehicle.batteries.get(0).percentRemaining.rawValue
        return isNaN(pct) ? "-" : pct.toFixed(0) + "%"
    }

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
                text:      qsTr("Armada %1 drone · %2 siap").arg(_statuses ? _statuses.count : 0).arg(agriManager ? agriManager.readyCount : 0)
                font.bold: true

                MouseArea {
                    anchors.fill: parent
                    onClicked:    _root.expanded = !_root.expanded
                }
            }
            QGCDelayButton {
                delay:       1500
                visible:     agriManager && agriManager.readyCount > 0
                text:        qsTr("Tahan: lanjutkan semua")
                onActivated: agriManager.resumeAllReady()
            }
            QGCButton {
                text:      qsTr("Pause semua")
                pointSize: _smallFont
                visible:   _root.expanded
                onClicked: agriManager.pauseAll()
            }
        }

        // header row
        RowLayout {
            spacing: _margin
            visible: _root.expanded
            QGCLabel { Layout.preferredWidth: _cellWidth * 0.5; text: qsTr("ID");      font.pointSize: _smallFont }
            QGCLabel { Layout.preferredWidth: _cellWidth;       text: qsTr("Mode");    font.pointSize: _smallFont }
            QGCLabel { Layout.preferredWidth: _cellWidth * 0.7; text: qsTr("Baterai"); font.pointSize: _smallFont }
            QGCLabel { Layout.preferredWidth: _cellWidth * 0.7; text: qsTr("Tangki");  font.pointSize: _smallFont }
            QGCLabel { Layout.preferredWidth: _cellWidth * 1.6; text: qsTr("Status");  font.pointSize: _smallFont }
            Item     { Layout.preferredWidth: _cellWidth * 1.6 }
        }

        Repeater {
            model: _root.expanded ? _statuses : null

            RowLayout {
                id:      row
                spacing: _margin

                property var  st:       object
                property var  vehicle:  object.vehicle
                property bool isActive: vehicle && vehicle === _activeVehicle

                QGCLabel {
                    Layout.preferredWidth: _cellWidth * 0.5
                    text:                  row.st.vehicleId
                    font.bold:             row.isActive
                    font.pointSize:        _smallFont
                }
                QGCLabel {
                    Layout.preferredWidth: _cellWidth
                    text:                  row.vehicle ? row.vehicle.flightMode : "-"
                    elide:                 Text.ElideRight
                    font.pointSize:        _smallFont
                }
                QGCLabel {
                    Layout.preferredWidth: _cellWidth * 0.7
                    text:                  batteryText(row.vehicle)
                    font.pointSize:        _smallFont
                }
                QGCLabel {
                    Layout.preferredWidth: _cellWidth * 0.7
                    text:                  row.st.tankPercent >= 0 ? row.st.tankPercent.toFixed(0) + "%" : (row.st.telemetryAvailable ? row.st.tankLiters.toFixed(1) + " L" : "-")
                    color:                 row.st.tankPercent >= 0 && row.st.tankPercent < 15 ? qgcPal.colorRed : qgcPal.text
                    font.pointSize:        _smallFont
                }
                Rectangle {
                    Layout.preferredWidth:  _cellWidth * 1.6
                    Layout.preferredHeight: stLabel.implicitHeight + 2
                    radius:                 height / 2
                    color:                  row.st.telemetryAvailable && stateColorFn ? stateColorFn(row.st.state) : qgcPal.colorGrey

                    QGCLabel {
                        id:                  stLabel
                        anchors.centerIn:    parent
                        width:               parent.width - 4
                        horizontalAlignment: Text.AlignHCenter
                        elide:               Text.ElideRight
                        color:               "white"
                        font.pointSize:      _smallFont
                        text:                row.st.telemetryAvailable ? row.st.stateText : qsTr("No data")
                    }
                }
                RowLayout {
                    Layout.preferredWidth: _cellWidth * 1.6
                    spacing:               _margin / 2

                    QGCButton {
                        text:         qsTr("Pilih")
                        pointSize:    _smallFont
                        heightFactor: 0.3
                        enabled:      !row.isActive
                        onClicked:    QGroundControl.multiVehicleManager.activeVehicle = row.vehicle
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
