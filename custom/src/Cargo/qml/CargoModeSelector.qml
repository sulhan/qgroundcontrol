import QtQuick
import QtQuick.Controls

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Mode of the cargo page (toolbar pill, Terbang and Rencana): Manual, AB, Waypoint.
///   Manual    fly by hand, use the cargo panel (no plan needed)    -> Terbang
///   AB        A -> B, deliver, return                              -> Rencana
///   Waypoint  route with an action per point                       -> Rencana
Rectangle {
    id:             control
    implicitWidth:  pillRow.implicitWidth + ScreenTools.defaultFontPixelWidth * 2.4
    implicitHeight: ScreenTools.defaultFontPixelHeight * 2.1
    radius:         ScreenTools.defaultFontPixelHeight * 0.45
    color:          mouse.pressed ? IteragriTheme.border : IteragriTheme.card
    border.width:   1
    border.color:   IteragriTheme.primary

    property var _cargo: QGroundControl.corePlugin.cargo
    readonly property var _modes: [
        { mode: 0, name: qsTr("Manual"),   text: qsTr("Terbang manual. Lepas muatan dan winch dari panel cargo."),   icon: "rc" },
        { mode: 1, name: qsTr("AB"),       text: qsTr("Lepas landas dari A, antar ke B, lalu pulang atau selesai."), icon: "distance" },
        { mode: 2, name: qsTr("Waypoint"), text: qsTr("Beberapa titik, tiap titik punya aksi sendiri."),            icon: "route" }
    ]

    function _pick(mode) {
        popup.close()
        if (!mainWindow.allowViewSwitch()) {
            return
        }
        _cargo.mode = mode
        if (mode === 0) {
            mainWindow.showFlyView()
        } else {
            mainWindow.showPlanView()
        }
    }

    Row {
        id:                 pillRow
        anchors.centerIn:   parent
        spacing:            ScreenTools.defaultFontPixelWidth * 0.7

        QGCColoredImage {
            anchors.verticalCenter: parent.verticalCenter
            width:      ScreenTools.defaultFontPixelHeight * 1.1
            height:     width
            source:     "/iteragri/icons/" + control._modes[control._cargo.mode].icon + ".svg"
            color:      IteragriTheme.primary
        }
        QGCLabel {
            anchors.verticalCenter: parent.verticalCenter
            text:       control._modes[control._cargo.mode].name
            font.bold:  true
            color:      IteragriTheme.navy
        }
        QGCColoredImage {
            anchors.verticalCenter: parent.verticalCenter
            width:      ScreenTools.defaultFontPixelHeight * 0.9
            height:     width
            source:     "/iteragri/icons/chev-down.svg"
            color:      IteragriTheme.navy
        }
    }

    QGCMouseArea {
        id:             mouse
        anchors.fill:   parent
        onClicked:      popup.opened ? popup.close() : popup.open()
    }

    Popup {
        id:             popup
        y:              control.height + 4
        width:          ScreenTools.defaultFontPixelWidth * 44
        padding:        ScreenTools.defaultFontPixelWidth * 0.6
        closePolicy:    Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

        background: Rectangle {
            radius:         ScreenTools.defaultFontPixelHeight * 0.5
            color:          IteragriTheme.card
            border.width:   1
            border.color:   IteragriTheme.border
        }

        contentItem: Column {
            spacing: 2

            Repeater {
                model: control._modes

                Rectangle {
                    id:         row
                    required property var modelData
                    property bool _sel: modelData.mode === control._cargo.mode
                    width:      popup.availableWidth
                    height:     textCol.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.9
                    radius:     ScreenTools.defaultFontPixelHeight * 0.4
                    color:      _sel ? "#e3f3fb" : (rowMouse.pressed ? IteragriTheme.pageBackground : "transparent")

                    QGCColoredImage {
                        id:             rowIcon
                        x:              ScreenTools.defaultFontPixelWidth
                        anchors.verticalCenter: parent.verticalCenter
                        width:          ScreenTools.defaultFontPixelHeight * 1.6
                        height:         width
                        source:         "/iteragri/icons/" + row.modelData.icon + ".svg"
                        color:          IteragriTheme.primary
                    }
                    Column {
                        id:             textCol
                        anchors.left:   rowIcon.right
                        anchors.leftMargin: ScreenTools.defaultFontPixelWidth * 1.2
                        anchors.right:  parent.right
                        anchors.rightMargin: ScreenTools.defaultFontPixelWidth
                        anchors.verticalCenter: parent.verticalCenter

                        QGCLabel { text: row.modelData.name; font.bold: true; color: IteragriTheme.navy }
                        QGCLabel {
                            width:          parent.width
                            text:           row.modelData.text
                            wrapMode:       Text.WordWrap
                            font.pointSize: ScreenTools.smallFontPointSize
                            color:          IteragriTheme.textMuted
                        }
                    }
                    QGCMouseArea {
                        id:             rowMouse
                        anchors.fill:   parent
                        onClicked:      control._pick(row.modelData.mode)
                    }
                }
            }
        }
    }
}
