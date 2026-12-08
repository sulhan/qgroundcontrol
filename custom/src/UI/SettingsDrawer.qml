import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// "⋯" settings drawer that slides in from the right.
///
/// It is only an entry point: vehicle setup, parameters, application settings and analyze
/// tools open the normal QGC pages. The mission profile page (choice of profile, profile
/// actions and the profile's own settings) lives inside the drawer.
Popup {
    id:          drawer
    parent:      Overlay.overlay
    x:           parent ? parent.width - width : 0
    y:           ScreenTools.toolbarHeight
    width:       parent ? Math.min(parent.width, ScreenTools.defaultFontPixelWidth * 70) : 0
    height:      parent ? parent.height - y : 0
    modal:       true
    dim:         true
    focus:       true
    padding:     0
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    property int currentPage: 0

    property var  _profiles: QGroundControl.corePlugin.profiles
    property var  _active:   QGroundControl.multiVehicleManager.activeVehicle
    property real _margin:   ScreenTools.defaultFontPixelWidth
    property real _railWidth: ScreenTools.defaultFontPixelWidth * 13

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 150 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 100 }
    }

    background: Rectangle {
        color: qgcPal.window
        Rectangle {
            anchors.left:   parent.left
            anchors.top:    parent.top
            anchors.bottom: parent.bottom
            width:          1
            color:          qgcPal.windowShadeDark
        }
    }

    /// Opens a normal QGC tool page and closes the drawer.
    function _open(fn) {
        if (!mainWindow.allowViewSwitch()) {
            return
        }
        drawer.close()
        fn()
    }

    // id, text, icon, kind ("page" = inside the drawer, else a QGC page)
    property var _entries: [
        { text: qsTr("Profil misi"),     icon: "/iteragri/icons/profile.svg", page: 0 },
        { text: qsTr("Kendaraan"),       icon: "/iteragri/icons/setup.svg",   page: -1, run: function() { mainWindow.showVehicleConfig() } },
        { text: qsTr("Parameter"),       icon: "/iteragri/icons/params.svg",  page: -1, needsVehicle: true, run: function() { mainWindow.showVehicleConfigParametersPage() } },
        { text: qsTr("Koneksi"),         icon: "/iteragri/icons/link.svg",    page: -1, run: function() { mainWindow.showSettingsTool("Comm Links") } },
        { text: qsTr("Peta & tampilan"), icon: "/iteragri/icons/map.svg",     page: -1, run: function() { mainWindow.showSettingsTool("Fly View") } },
        { text: qsTr("Aplikasi"),        icon: "/iteragri/icons/settings.svg", page: -1, run: function() { mainWindow.showSettingsTool("General") } },
        { text: qsTr("Log & analisis"),  icon: "/iteragri/icons/chart.svg",   page: -1, advanced: true, run: function() { mainWindow.showAnalyzeTool() } },
        { text: qsTr("Tentang"),         icon: "/iteragri/icons/info.svg",    page: 1 }
    ]

    contentItem: ColumnLayout {
        spacing: 0

        // ---- header -----------------------------------------------------------------
        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 3.2
            color:                  qgcPal.button

            RowLayout {
                anchors.fill:        parent
                anchors.leftMargin:  drawer._margin * 2
                anchors.rightMargin: drawer._margin
                spacing:             drawer._margin

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing:          0

                    QGCLabel {
                        text:           qsTr("Pengaturan")
                        font.bold:      true
                        font.pointSize: ScreenTools.mediumFontPointSize
                    }
                    QGCLabel {
                        text:           drawer._active ? qsTr("Drone %1 · %2").arg(drawer._active.id).arg(drawer._profiles ? drawer._profiles.profileNameFor(drawer._active) : "")
                                                       : qsTr("Tidak ada drone terhubung")
                        font.pointSize: ScreenTools.smallFontPointSize
                        opacity:        0.8
                    }
                }

                Rectangle {
                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2.4
                    Layout.preferredHeight: Layout.preferredWidth
                    radius:                 ScreenTools.defaultBorderRadius * 2
                    color:                  closeArea.pressed ? qgcPal.windowShade : "transparent"

                    QGCColoredImage {
                        anchors.centerIn: parent
                        width:            parent.width * 0.5
                        height:           width
                        source:           "/iteragri/icons/close.svg"
                        color:            qgcPal.text
                    }
                    QGCMouseArea {
                        id:           closeArea
                        anchors.fill: parent
                        onClicked:    drawer.close()
                    }
                }
            }
        }

        // ---- rail + page ----------------------------------------------------------
        RowLayout {
            Layout.fillWidth:  true
            Layout.fillHeight: true
            spacing:           0

            Rectangle {
                Layout.preferredWidth: drawer._railWidth
                Layout.fillHeight:     true
                color:                 qgcPal.button

                QGCFlickable {
                    anchors.fill:    parent
                    anchors.margins: drawer._margin * 0.6
                    contentHeight:   railColumn.implicitHeight

                    Column {
                        id:      railColumn
                        width:   parent.width
                        spacing: drawer._margin * 0.4

                        Repeater {
                            model: drawer._entries

                            Rectangle {
                                required property var modelData

                                width:   railColumn.width
                                height:  railItem.implicitHeight + drawer._margin * 1.4
                                radius:  ScreenTools.defaultBorderRadius * 2
                                visible: !modelData.advanced || QGroundControl.corePlugin.showAdvancedUI
                                enabled: !modelData.needsVehicle || drawer._active !== null
                                opacity: enabled ? 1 : 0.4
                                color:   (modelData.page >= 0 && modelData.page === drawer.currentPage) ? Qt.rgba(IteragriTheme.brand.r, IteragriTheme.brand.g, IteragriTheme.brand.b, 0.25)
                                                                                                    : (railArea.pressed ? qgcPal.windowShade : "transparent")

                                Column {
                                    id:               railItem
                                    anchors.centerIn: parent
                                    width:            parent.width - drawer._margin
                                    spacing:          2

                                    QGCColoredImage {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width:                    ScreenTools.defaultFontPixelHeight * 1.5
                                        height:                   width
                                        source:                   modelData.icon
                                        color:                    (modelData.page >= 0 && modelData.page === drawer.currentPage) ? IteragriTheme.primary : qgcPal.text
                                    }
                                    QGCLabel {
                                        width:               parent.width
                                        text:                modelData.text
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode:            Text.WordWrap
                                        font.pointSize:      ScreenTools.smallFontPointSize
                                        font.bold:           modelData.page >= 0 && modelData.page === drawer.currentPage
                                    }
                                }

                                QGCMouseArea {
                                    id:           railArea
                                    anchors.fill: parent
                                    onClicked: {
                                        if (modelData.page >= 0) {
                                            drawer.currentPage = modelData.page
                                        } else {
                                            drawer._open(modelData.run)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight:     true
                color:                 qgcPal.windowShadeDark
            }

            Loader {
                Layout.fillWidth:  true
                Layout.fillHeight: true
                sourceComponent:   drawer.currentPage === 1 ? aboutPage : profilePage
            }
        }
    }

    // ---- page: mission profile --------------------------------------------------------
    Component {
        id: profilePage

        QGCFlickable {
            id:            profileFlick
            contentHeight: profileColumn.implicitHeight + drawer._margin * 4
            clip:          true

            property var _module: drawer._profiles ? drawer._profiles.activeModule : null
            property var _status: drawer._profiles ? drawer._profiles.activeStatus : null

            ColumnLayout {
                id:      profileColumn
                x:       drawer._margin * 2
                y:       drawer._margin * 2
                width:   parent.width - drawer._margin * 4
                spacing: drawer._margin

                QGCLabel {
                    text:           qsTr("Profil misi")
                    font.bold:      true
                    font.pointSize: ScreenTools.mediumFontPointSize
                }
                QGCLabel {
                    Layout.fillWidth: true
                    wrapMode:         Text.WordWrap
                    font.pointSize:   ScreenTools.smallFontPointSize
                    opacity:          0.85
                    text:             qsTr("Profil menentukan isi status, strip bawah dan tombol khusus di layar Terbang. Otomatis: dipilih per drone dari telemetri yang dikirim (script agri, status winch). Pola misi QGC (Survey, Corridor, Structure) selalu tersedia.")
                }

                // profile choice
                Flow {
                    Layout.fillWidth: true
                    spacing:          drawer._margin * 0.6
                    visible:          drawer._profiles !== null && drawer._profiles !== undefined

                    Repeater {
                        model: drawer._profiles ? drawer._profiles.profileIds : []

                        Rectangle {
                            required property var modelData
                            required property int index

                            width:  choiceLabel.implicitWidth + drawer._margin * 3
                            height: Math.max(ScreenTools.defaultFontPixelHeight * 2.2, ScreenTools.minTouchPixels * 0.85)
                            radius: ScreenTools.defaultBorderRadius * 2
                            color:  _selected ? IteragriTheme.primary : qgcPal.button
                            border.color: _selected ? IteragriTheme.primary : qgcPal.windowShadeDark
                            border.width: 1

                            property bool _selected: drawer._profiles.selectedProfile === modelData

                            QGCLabel {
                                id:               choiceLabel
                                anchors.centerIn: parent
                                text:             drawer._profiles.profileNames[index]
                                color:            parent._selected ? "white" : qgcPal.text
                                font.bold:        parent._selected
                            }
                            QGCMouseArea {
                                anchors.fill: parent
                                onClicked:    drawer._profiles.selectedProfile = modelData
                            }
                        }
                    }
                }

                QGCLabel {
                    Layout.fillWidth: true
                    wrapMode:         Text.WordWrap
                    text: drawer._active ? qsTr("Dipakai untuk Drone %1: %2").arg(drawer._active.id).arg(drawer._profiles ? drawer._profiles.profileNameFor(drawer._active) : "-")
                                         : qsTr("Hubungkan drone untuk melihat status profil.")
                }

                // profile actions of the active vehicle
                QGCLabel {
                    text:      qsTr("Aksi profil")
                    font.bold: true
                    visible:   actionRepeater.count > 0
                }
                Repeater {
                    id:    actionRepeater
                    model: profileFlick._status ? profileFlick._status.actions : []

                    Loader {
                        id:               actionLoader
                        required property var modelData
                        Layout.fillWidth: true
                        sourceComponent:  modelData.confirm === IteragriTheme.confirmHold ? holdButton : normalButton

                        property var _action: modelData

                        Component {
                            id: normalButton
                            QGCButton {
                                text:      actionLoader._action.text
                                enabled:   actionLoader._action.enabled
                                onClicked: ProfileActions.run(mainWindow, profileFlick._status, actionLoader._action)
                            }
                        }
                        Component {
                            id: holdButton
                            QGCDelayButton {
                                text:        qsTr("Tahan: %1").arg(actionLoader._action.text)
                                enabled:     actionLoader._action.enabled
                                delay:       1500
                                onActivated: profileFlick._status.triggerAction(actionLoader._action.id)
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth:       true
                    Layout.preferredHeight: 1
                    color:                  qgcPal.windowShadeDark
                    visible:                moduleLoader.active
                }

                // module settings page (e.g. sprayer / winch parameters)
                Loader {
                    id:               moduleLoader
                    Layout.fillWidth: true
                    active:           profileFlick._module !== null && profileFlick._module !== undefined && profileFlick._module.settingsQml !== ""
                    source:           active ? profileFlick._module.settingsQml : ""
                }
            }
        }
    }

    // ---- page: about -------------------------------------------------------------------
    Component {
        id: aboutPage

        ColumnLayout {
            spacing: drawer._margin

            Item { Layout.preferredHeight: drawer._margin * 2 }

            Image {
                Layout.alignment:       Qt.AlignHCenter
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 6
                Layout.preferredHeight: Layout.preferredWidth
                source:                 "/iteragri/IteragriLogo.svg"
                sourceSize.width:       width
                fillMode:               Image.PreserveAspectFit
            }
            QGCLabel {
                Layout.alignment: Qt.AlignHCenter
                text:             QGroundControl.appName
                font.bold:        true
                font.pointSize:   ScreenTools.largeFontPointSize
            }
            QGCLabel {
                Layout.alignment: Qt.AlignHCenter
                text:             qsTr("Berbasis QGroundControl %1").arg(QGroundControl.qgcVersion)
                opacity:          0.8
            }
            Item { Layout.fillHeight: true }
            QGCButton {
                Layout.alignment: Qt.AlignHCenter
                text:             qsTr("Tutup aplikasi")
                onClicked:        drawer._open(function() { mainWindow.close() })
            }
            Item { Layout.preferredHeight: drawer._margin * 3 }
        }
    }
}
