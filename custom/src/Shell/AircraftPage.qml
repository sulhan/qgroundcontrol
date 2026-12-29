import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Agri.Controls
import Iteragri.Cargo
import Iteragri.UI

/// Aircraft page (multi-drone / multi-connection): pick a drone on the left, check it on the right.
///   Ringkasan      - identity, flight state, battery, GPS and spray sensor values
///   Sistem semprot - ArduPilot sprayer parameters and the agri Lua script parameters (AGR_*)
///   Kalibrasi      - radar bawah, radar depan, waterflow, pelampung (AgriCalibrationPage)
///   Konfigurasi    - QGroundControl vehicle setup (sensors, radio, flight modes, parameters, ...)
/// The QGC setup pages work on the active drone, so selecting a drone makes it active.
Rectangle {
    id:     page
    color:  IteragriTheme.pageBackground

    property int  currentTab:       0
    property var  _mvm:             QGroundControl.multiVehicleManager
    property var  _vehicle:         _mvm.activeVehicle
    property var  _linkManager:     QGroundControl.linkManager
    property var  _profiles:        QGroundControl.corePlugin.profiles
    property var  _agri:            QGroundControl.corePlugin.agri
    // revision is read so the binding re-runs when statuses are created for new vehicles
    property var  _agriStatus:      { const rev = _profiles ? _profiles.revision : 0; return (_agri && _vehicle) ? _agri.statusFor(_vehicle) : null }
    property real _pad:             ScreenTools.defaultFontPixelWidth * 1.5

    // The QGC setup pages (FactPanelController) stay bound to the drone that was active when
    // they were created, so they are rebuilt when another drone is picked.
    property bool _rebuilding: false
    property bool _calibrationSeen: false     // Kalibrasi stays loaded once opened
    onCurrentTabChanged: if (currentTab === 2) _calibrationSeen = true
    on_VehicleChanged: {
        _calibrationSeen = currentTab === 2
        _rebuilding = true
        Qt.callLater(() => { page._rebuilding = false })
    }

    // ---- called by the main window (stock "vehicle setup" entry points) ----
    function showConfiguration() {
        currentTab = 3
    }
    function showParameters() {
        currentTab = 3
        if (configLoader.item) {
            configLoader.item.showParametersPanel()
        }
    }
    function showKnownVehicleComponent(knownVehicleComponent) {
        currentTab = 3
        if (configLoader.item && _vehicle) {
            const vehicleComponent = _vehicle.autopilotPlugin.findKnownVehicleComponent(knownVehicleComponent)
            if (vehicleComponent) {
                configLoader.item.showVehicleComponentPanel(vehicleComponent)
            }
        }
    }

    // Each drone keeps its own colour everywhere (map icon, plan, fleet panel): DroneUtil.colorFor
    function _vehicleColor(vehicle) {
        return DroneUtil.colorFor(vehicle.id)
    }

    function _battery(vehicle) {
        return (vehicle && vehicle.batteries.count > 0) ? vehicle.batteries.get(0) : null
    }

    function _fmt(v, decimals, unit) {
        return (v === undefined || v === null || isNaN(v)) ? "-" : v.toFixed(decimals) + (unit ? " " + unit : "")
    }

    function _gpsText(vehicle) {
        if (!vehicle || !vehicle.gps.telemetryAvailable) {
            return "-"
        }
        return vehicle.gps.lock.enumStringValue + " · " + qsTr("%1 satelit").arg(vehicle.gps.count.valueString)
    }

    PageHeader {
        id:             header
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        title:          qsTr("Aircraft")
        subtitle:       qsTr("Multi-drone: pilih drone untuk dicek dan diatur")
        onBackClicked:  mainWindow.goBack()
    }

    RowLayout {
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        header.bottom
        anchors.bottom:     parent.bottom
        anchors.margins:    page._pad
        spacing:            page._pad

        // ================= drone list =================
        Rectangle {
            Layout.fillHeight:      true
            Layout.preferredWidth:  Math.min(ScreenTools.defaultFontPixelWidth * 38, page.width * 0.36)
            radius:                 ScreenTools.defaultFontPixelHeight * 0.6
            color:                  IteragriTheme.card
            border.width:           1
            border.color:           IteragriTheme.border

            QGCFlickable {
                anchors.fill:       parent
                anchors.margins:    page._pad * 0.7
                contentHeight:      listColumn.implicitHeight
                flickableDirection: Flickable.VerticalFlick
                clip:               true

                ColumnLayout {
                    id:         listColumn
                    width:      parent.width
                    spacing:    ScreenTools.defaultFontPixelHeight * 0.5

                    QGCLabel {
                        text:           qsTr("DRONE TERHUBUNG (%1)").arg(page._mvm.vehicles.count)
                        font.bold:      true
                        font.pointSize: ScreenTools.smallFontPointSize
                        color:          IteragriTheme.textMuted
                    }

                    QGCLabel {
                        Layout.fillWidth:   true
                        text:               qsTr("Belum ada drone terhubung.")
                        color:              IteragriTheme.textMuted
                        visible:            page._mvm.vehicles.count === 0
                    }

                    Repeater {
                        model: page._mvm.vehicles

                        Rectangle {
                            required property var object
                            property var    vehicle:    object
                            property bool   isActive:   vehicle === page._vehicle
                            property var    battery:    page._battery(vehicle)
                            property string idWarning:  DroneUtil.sharedIdWarning(vehicle)

                            Layout.fillWidth:       true
                            Layout.preferredHeight: cardCol.implicitHeight + ScreenTools.defaultFontPixelHeight
                            radius:                 ScreenTools.defaultFontPixelHeight * 0.5
                            color:                  isActive ? "#e3f3fb" : (cardMouse.pressed ? IteragriTheme.pageBackground : IteragriTheme.card)
                            border.width:           isActive ? 2 : 1
                            border.color:           isActive ? IteragriTheme.brand : IteragriTheme.border

                            ColumnLayout {
                                id:                     cardCol
                                anchors.left:           parent.left
                                anchors.right:          parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins:        ScreenTools.defaultFontPixelWidth
                                spacing:                ScreenTools.defaultFontPixelHeight * 0.3

                                RowLayout {
                                    id:                     cardRow
                                    Layout.fillWidth:       true
                                    spacing:                ScreenTools.defaultFontPixelWidth

                                    Rectangle {
                                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2.2
                                        Layout.preferredHeight: Layout.preferredWidth
                                        radius:                 width / 2
                                        color:                  page._vehicleColor(vehicle)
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
                                            text:               vehicle.flightMode + (vehicle.armed ? " · " + qsTr("ARMED") : "")
                                            elide:              Text.ElideRight
                                            font.pointSize:     ScreenTools.smallFontPointSize
                                            color:              vehicle.armed ? IteragriTheme.amberDark : IteragriTheme.textMuted
                                        }
                                    }

                                    ColumnLayout {
                                        spacing: 0
                                        QGCLabel {
                                            Layout.alignment:   Qt.AlignRight
                                            text:               battery ? page._fmt(battery.percentRemaining.rawValue, 0, "%") : "-"
                                            font.bold:          true
                                            color:              IteragriTheme.navy
                                        }
                                        QGCLabel {
                                            Layout.alignment:   Qt.AlignRight
                                            text:               vehicle.gps.telemetryAvailable ? qsTr("%1 sat").arg(vehicle.gps.count.valueString) : "-"
                                            font.pointSize:     ScreenTools.smallFontPointSize
                                            color:              IteragriTheme.textMuted
                                        }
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
                                id:             cardMouse
                                anchors.fill:   parent
                                onClicked:      DroneUtil.activate(vehicle)
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: IteragriTheme.border }

                    QGCLabel {
                        text:           qsTr("KONEKSI TERDAFTAR")
                        font.bold:      true
                        font.pointSize: ScreenTools.smallFontPointSize
                        color:          IteragriTheme.textMuted
                    }

                    QGCLabel {
                        Layout.fillWidth:   true
                        text:               qsTr("Belum ada koneksi. Tambahkan lewat tombol di bawah.")
                        wrapMode:           Text.WordWrap
                        color:              IteragriTheme.textMuted
                        visible:            page._linkManager.linkConfigurations.count === 0
                    }

                    Repeater {
                        model: page._linkManager.linkConfigurations

                        RowLayout {
                            required property var object
                            property var    config: object
                            property string drones: { page._mvm.vehicles.count; config.linkActive; return DroneUtil.linkDronesText(config.name) }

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
                                    text:               (page._linkManager.linkTypeStrings[config.linkType] || "") + " · " +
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
                                        onClicked:      DroneUtil.activate(DroneUtil.vehiclesOnLink(config.name)[0])
                                    }
                                }
                            }
                            ShellButton {
                                text:       config.linkActive ? qsTr("Putuskan") : qsTr("Hubungkan")
                                variant:    config.linkActive ? "secondary" : "primary"
                                onClicked: {
                                    if (config.linkActive) {
                                        page._linkManager.disconnectLinkConfiguration(config)
                                    } else {
                                        page._linkManager.createConnectedLink(config)
                                    }
                                }
                            }
                        }
                    }

                    ShellButton {
                        Layout.fillWidth:   true
                        Layout.topMargin:   ScreenTools.defaultFontPixelHeight * 0.3
                        text:               qsTr("Kelola koneksi (Comm Links)")
                        iconSource:         "/iteragri/icons/settings.svg"
                        variant:            "ghost"
                        onClicked:          mainWindow.showSettingsTool("Comm Links")
                    }
                }
            }
        }

        // ================= details =================
        ColumnLayout {
            Layout.fillWidth:   true
            Layout.fillHeight:  true
            spacing:            page._pad * 0.7

            // tabs
            Rectangle {
                Layout.preferredWidth:  tabRow.implicitWidth + 4
                Layout.preferredHeight: tabRow.implicitHeight + 4
                radius:                 ScreenTools.defaultBorderRadius * 2
                color:                  IteragriTheme.card
                border.width:           1
                border.color:           IteragriTheme.border

                Row {
                    id:                 tabRow
                    anchors.centerIn:   parent
                    spacing:            2

                    Repeater {
                        model: [ qsTr("Ringkasan"), qsTr("Sistem semprot"), qsTr("Kalibrasi"), qsTr("Konfigurasi"), qsTr("Sistem cargo") ]

                        Rectangle {
                            required property var  modelData
                            required property int  index

                            width:  tabLabel.implicitWidth + ScreenTools.defaultFontPixelWidth * 3
                            height: Math.max(ScreenTools.defaultFontPixelHeight * 2.1, ScreenTools.minTouchPixels * 0.8)
                            radius: ScreenTools.defaultBorderRadius * 1.6
                            color:  index === page.currentTab ? IteragriTheme.primary : "transparent"

                            QGCLabel {
                                id:                 tabLabel
                                anchors.centerIn:   parent
                                text:               modelData
                                font.bold:          true
                                color:              index === page.currentTab ? "white" : IteragriTheme.navy
                            }
                            QGCMouseArea {
                                anchors.fill:   parent
                                onClicked:      page.currentTab = index
                            }
                        }
                    }
                }
            }

            // ---- Ringkasan ----
            Rectangle {
                Layout.fillWidth:   true
                Layout.fillHeight:  true
                radius:             ScreenTools.defaultFontPixelHeight * 0.6
                color:              IteragriTheme.card
                border.width:       1
                border.color:       IteragriTheme.border
                visible:            page.currentTab === 0

                PlaceholderPanel {
                    anchors.centerIn:   parent
                    width:              Math.min(parent.width * 0.8, ScreenTools.defaultFontPixelWidth * 50)
                    iconSource:         "/iteragri/icons/drone.svg"
                    title:              qsTr("Belum ada drone dipilih")
                    text:               qsTr("Hubungkan koneksi di kiri, lalu pilih drone untuk melihat datanya.")
                    visible:            !page._vehicle
                }

                QGCFlickable {
                    anchors.fill:       parent
                    anchors.margins:    page._pad
                    contentHeight:      summaryColumn.implicitHeight
                    flickableDirection: Flickable.VerticalFlick
                    clip:               true
                    visible:            !!page._vehicle

                    ColumnLayout {
                        id:         summaryColumn
                        width:      parent.width
                        spacing:    page._pad

                        RowLayout {
                            spacing: ScreenTools.defaultFontPixelWidth

                            Rectangle {
                                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 3
                                Layout.preferredHeight: Layout.preferredWidth
                                radius:                 width / 2
                                color:                  page._vehicle ? DroneUtil.colorFor(page._vehicle.id) : IteragriTheme.grey
                                QGCLabel {
                                    anchors.centerIn:   parent
                                    text:               page._vehicle ? page._vehicle.id : ""
                                    color:              page._vehicle ? DroneUtil.textColorFor(page._vehicle.id) : "white"
                                    font.bold:          true
                                    font.pointSize:     ScreenTools.largeFontPointSize
                                }
                            }
                            ColumnLayout {
                                spacing: 0
                                QGCLabel {
                                    text:           page._vehicle ? qsTr("Drone %1").arg(page._vehicle.id) : ""
                                    font.bold:      true
                                    font.pointSize: ScreenTools.largeFontPointSize
                                    color:          IteragriTheme.navy
                                }
                                QGCLabel {
                                    text:           page._vehicle ? (page._vehicle.firmwareTypeString + " " + page._vehicle.firmwareMajorVersion + "." +
                                                                     page._vehicle.firmwareMinorVersion + "." + page._vehicle.firmwarePatchVersion +
                                                                     " · " + page._vehicle.vehicleTypeString) : ""
                                    color:          IteragriTheme.textMuted
                                }
                            }
                        }

                        // Same System ID over several links: QGC sees one drone
                        Rectangle {
                            Layout.fillWidth:       true
                            Layout.preferredHeight: idWarnLabel.implicitHeight + ScreenTools.defaultFontPixelHeight
                            radius:                 ScreenTools.defaultFontPixelHeight * 0.4
                            color:                  "#fff4dc"
                            border.width:           1
                            border.color:           IteragriTheme.amber
                            visible:                idWarnLabel.text !== ""

                            QGCLabel {
                                id:                     idWarnLabel
                                anchors.left:           parent.left
                                anchors.right:          parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins:        ScreenTools.defaultFontPixelWidth
                                text:                   DroneUtil.sharedIdWarning(page._vehicle)
                                wrapMode:               Text.WordWrap
                                color:                  IteragriTheme.navy
                            }
                        }

                        GridLayout {
                            Layout.fillWidth:   true
                            columns:            Math.max(1, Math.floor(summaryColumn.width / (ScreenTools.defaultFontPixelWidth * 26)))
                            rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.6
                            columnSpacing:      page._pad

                            Repeater {
                                model: {
                                    const v = page._vehicle
                                    if (!v) {
                                        return []
                                    }
                                    const b = page._battery(v)
                                    return [
                                        { icon: "link",        label: qsTr("Koneksi"),       value: v.vehicleLinkManager.primaryLinkName },
                                        { icon: "profile",     label: qsTr("System ID"),     value: String(v.id) },
                                        { icon: "params",      label: qsTr("Mode terbang"),  value: v.flightMode },
                                        { icon: "shield",      label: qsTr("Arming"),        value: v.armed ? qsTr("ARMED") : qsTr("Disarmed") },
                                        { icon: "battery",     label: qsTr("Baterai"),       value: b ? page._fmt(b.percentRemaining.rawValue, 0, "%") + " · " + page._fmt(b.voltage.rawValue, 1, "V") : "-" },
                                        { icon: "gps",         label: qsTr("GPS"),           value: page._gpsText(v) },
                                        { icon: "altitude",    label: qsTr("Tinggi"),        value: page._fmt(v.altitudeRelative.rawValue, 1, "m") },
                                        { icon: "speed-h",     label: qsTr("Kecepatan"),     value: page._fmt(v.groundSpeed.rawValue, 1, "m/s") }
                                    ]
                                }

                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth:   true
                                    spacing:            ScreenTools.defaultFontPixelWidth

                                    Rectangle {
                                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2
                                        Layout.preferredHeight: Layout.preferredWidth
                                        radius:                 width * 0.3
                                        color:                  "#e3f3fb"
                                        QGCColoredImage {
                                            anchors.centerIn:   parent
                                            width:              parent.width * 0.58
                                            height:             width
                                            source:             "/iteragri/icons/" + modelData.icon + ".svg"
                                            color:              IteragriTheme.primary
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth:   true
                                        spacing:            0
                                        QGCLabel {
                                            text:           modelData.label.toUpperCase()
                                            font.bold:      true
                                            font.pointSize: ScreenTools.smallFontPointSize
                                            color:          IteragriTheme.textMuted
                                        }
                                        QGCLabel {
                                            Layout.fillWidth:   true
                                            text:               modelData.value
                                            elide:              Text.ElideRight
                                            font.bold:          true
                                            color:              IteragriTheme.navy
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: IteragriTheme.border }

                        QGCLabel {
                            text:           qsTr("SENSOR SEMPROT")
                            font.bold:      true
                            font.pointSize: ScreenTools.smallFontPointSize
                            color:          IteragriTheme.textMuted
                        }

                        QGCLabel {
                            Layout.fillWidth:   true
                            text:               qsTr("Belum ada data dari script agri (AG_*). Pasang iteragri_agri.lua di FC; untuk uji tampilan pakai AGR_DUMMY = 1.")
                            wrapMode:           Text.WordWrap
                            color:              IteragriTheme.textMuted
                            visible:            !page._agriStatus || !page._agriStatus.telemetryAvailable
                        }

                        Flow {
                            Layout.fillWidth:   true
                            spacing:            0
                            visible:            !!page._agriStatus && page._agriStatus.telemetryAvailable

                            StatusPill {
                                status:         page._agriStatus
                            }

                            ProfileCells {
                                status:         page._agriStatus
                                firstSeparator: true
                            }
                        }
                    }
                }
            }

            // ---- Sistem semprot ----
            Rectangle {
                Layout.fillWidth:   true
                Layout.fillHeight:  true
                radius:             ScreenTools.defaultFontPixelHeight * 0.6
                color:              IteragriTheme.card
                border.width:       1
                border.color:       IteragriTheme.border
                visible:            page.currentTab === 1

                QGCFlickable {
                    anchors.fill:       parent
                    anchors.margins:    page._pad
                    contentHeight:      sprayLoader.height
                    flickableDirection: Flickable.VerticalFlick
                    clip:               true

                    Loader {
                        id:         sprayLoader
                        width:      parent.width
                        active:     page.currentTab === 1 && !page._rebuilding
                        sourceComponent: AgriSettingsPage { }
                    }
                }
            }

            // ---- Sistem cargo (gripper, winch) ----
            Rectangle {
                Layout.fillWidth:   true
                Layout.fillHeight:  true
                radius:             ScreenTools.defaultFontPixelHeight * 0.6
                color:              IteragriTheme.card
                border.width:       1
                border.color:       IteragriTheme.border
                visible:            page.currentTab === 4

                QGCFlickable {
                    anchors.fill:       parent
                    anchors.margins:    page._pad
                    contentHeight:      cargoLoader.height
                    flickableDirection: Flickable.VerticalFlick
                    clip:               true

                    Loader {
                        id:         cargoLoader
                        width:      parent.width
                        active:     page.currentTab === 4 && !page._rebuilding
                        sourceComponent: CargoSettingsPage { }
                    }
                }
            }

            // ---- Kalibrasi (radar bawah / depan, waterflow, pelampung) ----
            // Kept loaded while another tab is shown, so a running measurement or pump test
            // and its result survive a look at another tab (rebuilt on a drone switch).
            Rectangle {
                Layout.fillWidth:   true
                Layout.fillHeight:  true
                radius:             ScreenTools.defaultFontPixelHeight * 0.6
                color:              IteragriTheme.card
                border.width:       1
                border.color:       IteragriTheme.border
                visible:            page.currentTab === 2

                QGCFlickable {
                    anchors.fill:       parent
                    anchors.margins:    page._pad
                    contentHeight:      calibrationLoader.height
                    flickableDirection: Flickable.VerticalFlick
                    clip:               true

                    Loader {
                        id:         calibrationLoader
                        width:      parent.width
                        active:     page._calibrationSeen && !page._rebuilding
                        sourceComponent: AgriCalibrationPage { }
                    }
                }
            }

            // ---- Konfigurasi (QGC vehicle setup) ----
            Rectangle {
                Layout.fillWidth:   true
                Layout.fillHeight:  true
                radius:             ScreenTools.defaultFontPixelHeight * 0.6
                color:              IteragriTheme.card
                border.width:       1
                border.color:       IteragriTheme.border
                visible:            page.currentTab === 3
                clip:               true

                Loader {
                    id:                 configLoader
                    anchors.fill:       parent
                    anchors.margins:    2
                    active:             page.currentTab === 3 && !page._rebuilding
                    source:             "qrc:/qml/QGroundControl/VehicleSetup/VehicleConfigView.qml"
                }
            }
        }
    }
}
