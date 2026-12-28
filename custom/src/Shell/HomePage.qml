import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Home page: logo top-left, mission carousel in the middle (swipe or < / > buttons, no auto
/// slide), "Masuk" opens the mission page, and Akun / Setting / Aircraft / Log at the bottom.
/// The mission card uses panoramic artwork (shown up to 3.8:1) so it fills the width of landscape
/// screens; the bottom buttons span the card plus its < / > buttons.
Rectangle {
    id:     page
    color:  IteragriTheme.pageBackground

    // Missions of the carousel. ready = has a mission page in this build.
    readonly property var missions: [
        { id: "agri",     title: qsTr("Agriculture"),     subtitle: qsTr("Penyemprotan lahan padi dan perkebunan"),          image: "/iteragri/missions/agri.svg",     ready: true },
        { id: "cargo",    title: qsTr("Cargo"),           subtitle: qsTr("Antar barang dengan gripper atau winch"),          image: "/iteragri/missions/cargo.svg",    ready: false },
        { id: "window",   title: qsTr("Window Cleaning"), subtitle: qsTr("Pembersihan kaca gedung bertingkat"),              image: "/iteragri/missions/window.svg",   ready: false },
        { id: "corridor", title: qsTr("Corridor"),        subtitle: qsTr("Pemetaan koridor: jalan, pipa dan jalur listrik"), image: "/iteragri/missions/corridor.svg", ready: false }
    ]

    property int  _vehicleCount: QGroundControl.multiVehicleManager.vehicles.count
    property real _pad:          ScreenTools.defaultFontPixelWidth * 2

    function _enter() {
        if (carousel.currentIndex >= 0) {
            mainWindow.enterMission(missions[carousel.currentIndex].id)
        }
    }

    function _open(target) {
        switch (target) {
        case "account":  mainWindow.showAccount();      break
        case "settings": mainWindow.showSettingsTool(); break
        case "aircraft": mainWindow.showAircraft();     break
        case "log":      mainWindow.showAnalyzeTool();  break
        }
    }

    // ---- top bar: logo left, connection chip right ----
    RowLayout {
        id:                 topBar
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.margins:    page._pad
        height:             ScreenTools.defaultFontPixelHeight * 3.2
        spacing:            ScreenTools.defaultFontPixelWidth

        Image {
            Layout.preferredWidth:  topBar.height
            Layout.preferredHeight: topBar.height
            source:                 "/iteragri/IteragriLogo.svg"
            sourceSize.width:       width
            sourceSize.height:      height
            mipmap:                 true
        }

        ColumnLayout {
            spacing: 0
            QGCLabel {
                text:           "Iteragri"
                font.bold:      true
                font.pointSize: ScreenTools.largeFontPointSize * 1.2
                color:          IteragriTheme.navy
            }
            QGCLabel {
                text:           qsTr("Ground Control Station")
                font.pointSize: ScreenTools.smallFontPointSize
                color:          IteragriTheme.textMuted
            }
        }

        Item { Layout.fillWidth: true }

        Rectangle {
            Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 2.2
            Layout.preferredWidth:  chipRow.implicitWidth + ScreenTools.defaultFontPixelWidth * 2
            radius:                 height / 2
            color:                  IteragriTheme.card
            border.width:           1
            border.color:           IteragriTheme.border

            RowLayout {
                id:                 chipRow
                anchors.centerIn:   parent
                spacing:            ScreenTools.defaultFontPixelWidth * 0.6

                Rectangle {
                    Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 0.6
                    Layout.preferredHeight: Layout.preferredWidth
                    radius:                 width / 2
                    color:                  page._vehicleCount > 0 ? IteragriTheme.green : IteragriTheme.grey
                }
                QGCLabel {
                    text:       page._vehicleCount > 0 ? qsTr("%1 drone terhubung").arg(page._vehicleCount) : qsTr("Belum ada drone terhubung")
                    font.bold:  true
                    color:      IteragriTheme.navy
                }
            }
        }
    }

    // ---- bottom buttons: one row as wide as the mission card plus its < / > buttons ----
    Row {
        id:                         bottomBar
        anchors.bottom:             parent.bottom
        anchors.bottomMargin:       page._pad
        anchors.horizontalCenter:   parent.horizontalCenter
        spacing:                    ScreenTools.defaultFontPixelWidth * 1.5

        readonly property real _span:       Math.min(page.width - page._pad * 2,
                                                     carouselArea._cardWidth + (carouselArea._arrowSize + ScreenTools.defaultFontPixelWidth * 1.5) * 2)
        readonly property real _tileWidth:  Math.max(ScreenTools.defaultFontPixelWidth * 13, (_span - spacing * 3) / 4)
        // Wide tiles put the icon beside the text (lower row, more room for the card)
        readonly property bool _wide:       _tileWidth >= ScreenTools.defaultFontPixelWidth * 19

        Repeater {
            model: [
                { text: qsTr("Akun"),     caption: qsTr("Profil pengguna"),          icon: "user",     page: "account" },
                { text: qsTr("Setting"),  caption: qsTr("Aplikasi dan koneksi"),     icon: "settings", page: "settings" },
                { text: qsTr("Aircraft"), caption: qsTr("Kondisi tiap drone"),       icon: "drone",    page: "aircraft" },
                { text: qsTr("Log"),      caption: qsTr("Log terbang dan analisis"), icon: "log",      page: "log" }
            ]

            Rectangle {
                required property var modelData

                width:          bottomBar._tileWidth
                height:         bottomBar._wide ? ScreenTools.defaultFontPixelHeight * 3.6
                                                : tileCol.implicitHeight + ScreenTools.defaultFontPixelHeight * 1.2
                radius:         ScreenTools.defaultFontPixelHeight * 0.6
                color:          tileMouse.pressed ? IteragriTheme.border : IteragriTheme.card
                border.width:   1
                border.color:   IteragriTheme.border

                GridLayout {
                    id:                 tileCol
                    anchors.verticalCenter: parent.verticalCenter
                    x:                  bottomBar._wide ? ScreenTools.defaultFontPixelWidth * 1.6 : (parent.width - width) / 2
                    width:              bottomBar._wide ? parent.width - ScreenTools.defaultFontPixelWidth * 3.2 : implicitWidth
                    flow:               bottomBar._wide ? GridLayout.LeftToRight : GridLayout.TopToBottom
                    columnSpacing:      ScreenTools.defaultFontPixelWidth * 1.2
                    rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.3

                    Rectangle {
                        Layout.alignment:       Qt.AlignHCenter | Qt.AlignVCenter
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2.4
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
                        Layout.fillWidth:   bottomBar._wide
                        Layout.alignment:   bottomBar._wide ? Qt.AlignVCenter : Qt.AlignHCenter
                        spacing:            0

                        QGCLabel {
                            Layout.alignment:   bottomBar._wide ? Qt.AlignLeft : Qt.AlignHCenter
                            text:               modelData.text
                            font.bold:          true
                            color:              IteragriTheme.navy
                        }
                        QGCLabel {
                            Layout.fillWidth:   true
                            visible:            bottomBar._wide
                            text:               modelData.caption
                            elide:              Text.ElideRight
                            font.pointSize:     ScreenTools.smallFontPointSize
                            color:              IteragriTheme.textMuted
                        }
                    }
                }

                QGCMouseArea {
                    id:             tileMouse
                    anchors.fill:   parent
                    onClicked:      page._open(modelData.page)
                }
            }
        }
    }

    // ---- mission carousel ----
    ColumnLayout {
        anchors.left:           parent.left
        anchors.right:          parent.right
        anchors.top:            topBar.bottom
        anchors.bottom:         bottomBar.top
        anchors.topMargin:      ScreenTools.defaultFontPixelHeight * 0.5
        anchors.bottomMargin:   ScreenTools.defaultFontPixelHeight
        spacing:                ScreenTools.defaultFontPixelHeight * 0.7

        QGCLabel {
            Layout.alignment:   Qt.AlignHCenter
            text:               qsTr("Pilih misi")
            font.bold:          true
            font.pointSize:     ScreenTools.largeFontPointSize
            color:              IteragriTheme.navy
        }

        Item {
            id:                 carouselArea
            Layout.fillWidth:   true
            Layout.fillHeight:  true

            // Card size: panoramic image (artwork is 1200 x 360) + caption, as wide as the free width
            // allows. Above 3.33:1 the artwork loses a little sky / ground, below it the sides
            property real _arrowSize:  ScreenTools.defaultFontPixelHeight * 3
            property real _maxImageAspect: 3.8
            property real _cardWidth:  Math.max(ScreenTools.defaultFontPixelWidth * 30,
                                                Math.min(width - _arrowSize * 2 - ScreenTools.defaultFontPixelWidth * 6,
                                                         (height - _captionHeight) * _maxImageAspect))
            property real _captionHeight: ScreenTools.defaultFontPixelHeight * 4.2

            // SwipeView keeps the selected mission when the window is resized / rotated
            SwipeView {
                id:                     carousel
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top:            parent.top
                anchors.bottom:         parent.bottom
                width:                  carouselArea._cardWidth
                clip:                   true
                background:             Item { }

                Repeater {
                    model: page.missions

                    Item {
                        required property var modelData
                        required property int index

                        Rectangle {
                            id:                 card
                            anchors.fill:       parent
                            anchors.margins:    2
                            radius:             ScreenTools.defaultFontPixelHeight
                            color:              IteragriTheme.card
                            border.width:       1
                            border.color:       IteragriTheme.border
                            clip:               true

                            Image {
                                id:                 cardImage
                                anchors.left:       parent.left
                                anchors.right:      parent.right
                                anchors.top:        parent.top
                                anchors.margins:    1
                                height:             parent.height - carouselArea._captionHeight
                                source:             modelData.image
                                sourceSize.width:   width
                                sourceSize.height:  height
                                fillMode:           Image.PreserveAspectCrop
                                mipmap:             true
                            }

                            // "next stage" badge
                            Rectangle {
                                anchors.top:        parent.top
                                anchors.right:      parent.right
                                anchors.margins:    ScreenTools.defaultFontPixelWidth
                                width:              badgeLabel.implicitWidth + ScreenTools.defaultFontPixelWidth * 2
                                height:             ScreenTools.defaultFontPixelHeight * 1.8
                                radius:             height / 2
                                color:              modelData.ready ? IteragriTheme.green : IteragriTheme.amber

                                QGCLabel {
                                    id:                 badgeLabel
                                    anchors.centerIn:   parent
                                    text:               modelData.ready ? qsTr("Tersedia") : qsTr("Tahap berikutnya")
                                    font.bold:          true
                                    font.pointSize:     ScreenTools.smallFontPointSize
                                    color:              IteragriTheme.navy
                                }
                            }

                            ColumnLayout {
                                anchors.left:           parent.left
                                anchors.right:          parent.right
                                anchors.top:            cardImage.bottom
                                anchors.bottom:         parent.bottom
                                anchors.leftMargin:     ScreenTools.defaultFontPixelWidth * 2
                                anchors.rightMargin:    ScreenTools.defaultFontPixelWidth * 2
                                spacing:                0

                                Item { Layout.fillHeight: true }
                                QGCLabel {
                                    text:           modelData.title
                                    font.bold:      true
                                    font.pointSize: ScreenTools.largeFontPointSize
                                    color:          IteragriTheme.navy
                                }
                                QGCLabel {
                                    Layout.fillWidth:   true
                                    text:               modelData.subtitle
                                    elide:              Text.ElideRight
                                    color:              IteragriTheme.textMuted
                                }
                                Item { Layout.fillHeight: true }
                            }

                            QGCMouseArea {
                                anchors.fill:   parent
                                onDoubleClicked: page._enter()
                            }
                        }
                    }
                }
            }

            // < and > buttons
            Repeater {
                model: [ { dir: -1, icon: "chev-left" }, { dir: 1, icon: "chev-right" } ]

                Rectangle {
                    required property var modelData

                    width:          carouselArea._arrowSize
                    height:         width
                    radius:         width / 2
                    anchors.verticalCenter: carousel.verticalCenter
                    anchors.verticalCenterOffset: -carouselArea._captionHeight / 2
                    x:              modelData.dir < 0 ? carousel.x - width - ScreenTools.defaultFontPixelWidth * 1.5
                                                      : carousel.x + carousel.width + ScreenTools.defaultFontPixelWidth * 1.5
                    color:          arrowMouse.pressed ? IteragriTheme.mapButtonPressed : IteragriTheme.mapButton
                    opacity:        _enabled ? 1 : 0.3

                    property bool _enabled: modelData.dir < 0 ? carousel.currentIndex > 0 : carousel.currentIndex < page.missions.length - 1

                    QGCColoredImage {
                        anchors.centerIn:   parent
                        width:              parent.width * 0.5
                        height:             width
                        source:             "/iteragri/icons/" + modelData.icon + ".svg"
                        color:              "white"
                    }

                    QGCMouseArea {
                        id:             arrowMouse
                        anchors.fill:   parent
                        enabled:        parent._enabled
                        onClicked:      carousel.currentIndex = Math.max(0, Math.min(page.missions.length - 1, carousel.currentIndex + modelData.dir))
                    }
                }
            }
        }

        // page dots
        Row {
            Layout.alignment:   Qt.AlignHCenter
            spacing:            ScreenTools.defaultFontPixelWidth * 0.8

            Repeater {
                model: page.missions.length

                Rectangle {
                    required property int index
                    width:      index === carousel.currentIndex ? ScreenTools.defaultFontPixelHeight * 1.6 : ScreenTools.defaultFontPixelHeight * 0.6
                    height:     ScreenTools.defaultFontPixelHeight * 0.6
                    radius:     height / 2
                    color:      index === carousel.currentIndex ? IteragriTheme.primary : IteragriTheme.border

                    Behavior on width { NumberAnimation { duration: 150 } }

                    QGCMouseArea {
                        anchors.fill:       parent
                        anchors.margins:    -ScreenTools.defaultFontPixelHeight * 0.4
                        onClicked:          carousel.currentIndex = index
                    }
                }
            }
        }

        ShellButton {
            Layout.alignment:       Qt.AlignHCenter
            Layout.preferredWidth:  Math.max(implicitWidth, ScreenTools.defaultFontPixelWidth * 26)
            text:                   qsTr("Masuk")
            iconSource:             "/iteragri/icons/play.svg"
            variant:                "success"
            large:                  true
            onClicked:              page._enter()
        }
    }
}
