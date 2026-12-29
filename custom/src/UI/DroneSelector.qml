import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Toolbar button "③ Drone 3 · 3 terhubung ▾". Replaces the stock "Disconnected - Click to manually
/// connect" text. Tap: list of connected drones (pick the active one) and of the connections
/// registered in Setting > Comm Links (connect / disconnect).
Rectangle {
    id:             control
    implicitWidth:  row.implicitWidth + ScreenTools.defaultFontPixelWidth * 2
    implicitHeight: Math.max(ScreenTools.defaultFontPixelHeight * 2.2, ScreenTools.minTouchPixels * 0.8)
    radius:         height * 0.25
    color:          mouse.pressed || popup.opened ? IteragriTheme.border : IteragriTheme.card
    border.width:   1
    border.color:   IteragriTheme.border

    signal vehicleStatusRequested     ///< "Status & arming" (QGC main status page)

    property bool showStatusButton: true  ///< false on the Plan view (no status page there)

    function openList() {
        popup.open()
    }

    property var  _mvm:             QGroundControl.multiVehicleManager
    property var  _activeVehicle:   _mvm.activeVehicle
    property int  _count:           _mvm.vehicles.count
    property var  _linkManager:     QGroundControl.linkManager

    // Same colours as the fleet panel: active drone = primary blue, the others grey
    // each drone keeps its own colour (map icon, plan, badges); DroneUtil.colorFor
    function _vehicleColor(vehicle) {
        return DroneUtil.colorFor(vehicle.id)
    }

    function _batteryText(vehicle) {
        if (!vehicle || vehicle.batteries.count === 0) {
            return "--"
        }
        const pct = vehicle.batteries.get(0).percentRemaining.rawValue
        return isNaN(pct) ? "--" : Math.round(pct) + "%"
    }

    RowLayout {
        id:                 row
        anchors.centerIn:   parent
        spacing:            ScreenTools.defaultFontPixelWidth * 0.7

        Rectangle {
            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.4
            Layout.preferredHeight: Layout.preferredWidth
            radius:                 width / 2
            color:                  control._activeVehicle ? DroneUtil.colorFor(control._activeVehicle.id) : IteragriTheme.grey  // same colour as the map icon

            QGCLabel {
                anchors.centerIn:   parent
                text:               control._activeVehicle ? control._activeVehicle.id : "–"
                color:              control._activeVehicle ? DroneUtil.textColorFor(control._activeVehicle.id) : "white"
                font.bold:          true
                font.pointSize:     ScreenTools.smallFontPointSize
            }
        }

        QGCLabel {
            text:       control._activeVehicle ? qsTr("Drone %1").arg(control._activeVehicle.id) : qsTr("Pilih drone")
            font.bold:  true
            color:      IteragriTheme.navy
        }

        QGCLabel {
            text:           qsTr("· %1 terhubung").arg(control._count)
            color:          IteragriTheme.textMuted
            font.pointSize: ScreenTools.smallFontPointSize
        }

        QGCColoredImage {
            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight
            Layout.preferredHeight: Layout.preferredWidth
            source:                 "/iteragri/icons/chev-down.svg"
            color:                  IteragriTheme.navy
        }
    }

    QGCMouseArea {
        id:             mouse
        anchors.fill:   parent
        onClicked:      popup.opened ? popup.close() : popup.open()
    }

    Popup {
        id:             popup
        y:              control.height + ScreenTools.defaultFontPixelHeight * 0.4
        width:          ScreenTools.defaultFontPixelWidth * 46
        padding:        ScreenTools.defaultFontPixelWidth
        modal:          false
        focus:          true
        closePolicy:    Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

        background: Rectangle {
            color:          IteragriTheme.card
            radius:         ScreenTools.defaultFontPixelHeight * 0.5
            border.width:   1
            border.color:   IteragriTheme.border
        }

        contentItem: ColumnLayout {
            spacing: ScreenTools.defaultFontPixelHeight * 0.5

            // ---- connected drones ----
            QGCLabel {
                text:           qsTr("DRONE TERHUBUNG")
                font.bold:      true
                font.pointSize: ScreenTools.smallFontPointSize
                color:          IteragriTheme.textMuted
            }

            QGCLabel {
                Layout.fillWidth:   true
                text:               qsTr("Belum ada drone terhubung. Hubungkan salah satu koneksi di bawah, atau tambahkan koneksi di Setting > Comm Links.")
                wrapMode:           Text.WordWrap
                color:              IteragriTheme.textMuted
                font.pointSize:     ScreenTools.smallFontPointSize
                visible:            control._count === 0
            }

            Repeater {
                model: control._mvm.vehicles

                Rectangle {
                    required property var object
                    property var    vehicle:    object
                    property bool   isActive:   vehicle === control._activeVehicle
                    property string idWarning:  DroneUtil.sharedIdWarning(vehicle)

                    Layout.fillWidth:       true
                    Layout.preferredHeight: vCol.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.8
                    radius:                 ScreenTools.defaultFontPixelHeight * 0.35
                    color:                  isActive ? "#e3f3fb" : (vMouse.pressed ? IteragriTheme.pageBackground : "transparent")
                    border.width:           isActive ? 1.5 : 0
                    border.color:           IteragriTheme.brand

                    ColumnLayout {
                        id:                     vCol
                        anchors.left:           parent.left
                        anchors.right:          parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins:        ScreenTools.defaultFontPixelWidth * 0.8
                        spacing:                ScreenTools.defaultFontPixelHeight * 0.3

                        RowLayout {
                            id:                     vRow
                            Layout.fillWidth:       true
                            spacing:                ScreenTools.defaultFontPixelWidth

                            Rectangle {
                                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.8
                                Layout.preferredHeight: Layout.preferredWidth
                                radius:                 width / 2
                                color:                  control._vehicleColor(vehicle)
                                QGCLabel {
                                    anchors.centerIn:   parent
                                    text:               vehicle.id
                                    color:              DroneUtil.textColorFor(vehicle.id)
                                    font.bold:          true
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth:   true
                                spacing:            0
                                QGCLabel {
                                    text:       qsTr("Drone %1").arg(vehicle.id)
                                    font.bold:  true
                                    color:      IteragriTheme.navy
                                }
                                QGCLabel {
                                    Layout.fillWidth:   true
                                    text:               vehicle.flightMode + " · " + vehicle.vehicleLinkManager.primaryLinkName
                                    elide:              Text.ElideRight
                                    font.pointSize:     ScreenTools.smallFontPointSize
                                    color:              IteragriTheme.textMuted
                                }
                            }

                            QGCLabel {
                                text:           control._batteryText(vehicle)
                                font.bold:      true
                                color:          IteragriTheme.navy
                            }

                            QGCColoredImage {
                                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
                                Layout.preferredHeight: Layout.preferredWidth
                                source:                 "/iteragri/icons/check-circle.svg"
                                color:                  IteragriTheme.primary
                                visible:                isActive
                            }
                        }

                        // Same System ID over several links: QGC sees one drone
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               idWarning
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.amberDark
                            visible:            idWarning !== ""
                        }
                    }

                    QGCMouseArea {
                        id:             vMouse
                        anchors.fill:   parent
                        onClicked: {
                            DroneUtil.activate(vehicle)
                            popup.close()
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: IteragriTheme.border }

            // ---- registered connections (Setting > Comm Links) ----
            QGCLabel {
                text:           qsTr("KONEKSI TERDAFTAR")
                font.bold:      true
                font.pointSize: ScreenTools.smallFontPointSize
                color:          IteragriTheme.textMuted
            }

            QGCLabel {
                Layout.fillWidth:   true
                text:               qsTr("Belum ada koneksi. Tambahkan di Setting > Comm Links.")
                wrapMode:           Text.WordWrap
                color:              IteragriTheme.textMuted
                font.pointSize:     ScreenTools.smallFontPointSize
                visible:            control._linkManager.linkConfigurations.count === 0
            }

            Repeater {
                model: control._linkManager.linkConfigurations

                RowLayout {
                    required property var object
                    property var    config: object
                    // drones heard on this link (re-read when vehicles or links change)
                    property string drones: { control._count; config.linkActive; return DroneUtil.linkDronesText(config.name) }

                    Layout.fillWidth:   true
                    spacing:            ScreenTools.defaultFontPixelWidth

                    QGCColoredImage {
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.2
                        Layout.preferredHeight: Layout.preferredWidth
                        source:                 "/iteragri/icons/link.svg"
                        color:                  config.linkActive ? IteragriTheme.greenDark : IteragriTheme.grey
                    }

                    ColumnLayout {
                        Layout.fillWidth:   true
                        spacing:            0
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               config.name
                            elide:              Text.ElideRight
                            font.bold:          true
                            color:              IteragriTheme.navy
                        }
                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               (control._linkManager.linkTypeStrings[config.linkType] || "") + " · " +
                                                (!config.linkActive ? qsTr("Terputus")
                                                                    : (drones !== "" ? qsTr("Terhubung → %1").arg(drones)
                                                                                     : qsTr("Terhubung, belum ada drone")))
                            wrapMode:           Text.WordWrap
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              config.linkActive ? IteragriTheme.greenDark : IteragriTheme.textMuted

                            // tap the link to make its drone active
                            QGCMouseArea {
                                anchors.fill:   parent
                                enabled:        drones !== ""
                                onClicked: {
                                    DroneUtil.activate(DroneUtil.vehiclesOnLink(config.name)[0])
                                    popup.close()
                                }
                            }
                        }
                    }

                    ShellButton {
                        text:       config.linkActive ? qsTr("Putuskan") : qsTr("Hubungkan")
                        variant:    config.linkActive ? "secondary" : "primary"
                        onClicked: {
                            if (config.linkActive) {
                                control._linkManager.disconnectLinkConfiguration(config)
                            } else {
                                control._linkManager.createConnectedLink(config)
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth:   true
                Layout.topMargin:   ScreenTools.defaultFontPixelHeight * 0.3
                spacing:            ScreenTools.defaultFontPixelWidth

                ShellButton {
                    Layout.fillWidth:   true
                    text:               qsTr("Status & arming")
                    iconSource:         "/iteragri/icons/shield.svg"
                    variant:            "secondary"
                    visible:            control.showStatusButton && control._activeVehicle !== null && control._activeVehicle !== undefined
                    onClicked: {
                        popup.close()
                        control.vehicleStatusRequested()
                    }
                }
                ShellButton {
                    Layout.fillWidth:   true
                    text:               qsTr("Kelola koneksi")
                    iconSource:         "/iteragri/icons/settings.svg"
                    variant:            "ghost"
                    onClicked: {
                        popup.close()
                        mainWindow.showSettingsTool("Comm Links")
                    }
                }
            }
        }
    }
}
