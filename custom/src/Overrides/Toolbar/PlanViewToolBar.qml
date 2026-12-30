// ITERAGRI override of QGroundControl src/Toolbar/PlanViewToolBar.qml (base: Stable_V5.1 8229b89).
// Changes are marked "ITERAGRI:": logo (tap = Home) + Terbang/Rencana tabs, drone selector, "Penyemprotan" button
// that opens the slide-in menu (plan tree, Misi/Pagar/Rally, spray summary), plan buttons
// right-aligned. No settings button: settings live on the Setting page.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

import QGroundControl
import QGroundControl.Controls
import QGroundControl.PlanView

// ITERAGRI:
import Iteragri.UI
import Iteragri.Cargo

Rectangle {
    id: _root
    width: parent.width
    height: ScreenTools.toolbarHeight
    color: IteragriTheme.card   // ITERAGRI

    property var planMasterController
    property bool showRallyPointsHelp: false

    // ITERAGRI: Penyemprotan menu button (state set by PlanView)
    property bool sprayMenuOpen: false
    property bool cargoPage: false      ///< cargo mission page: "Cargo" menu + mode selector
    signal sprayMenuToggled()

    signal toolbarButtonClicked()

    property var _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property real _controllerProgressPct: planMasterController.missionController.progressPct

    QGCPalette { id: qgcPal }

    /// Bottom single pixel divider
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: "black"
        visible: qgcPal.globalTheme === QGCPalette.Light
    }

    // ITERAGRI: logo + view tabs + drone selector + Penyemprotan menu button (replaces the Q button)
    Row {
        id: leftRow
        anchors.left: parent.left
        anchors.leftMargin: ScreenTools.defaultFontPixelWidth * 0.5
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        spacing: ScreenTools.defaultFontPixelWidth

        ToolbarLogo {
            objectName: "toolbar_qgcLogo"
            height: parent.height
        }
        ViewTabs {
            anchors.verticalCenter: parent.verticalCenter
            planActive: true
        }
        // ITERAGRI: active drone (the plan is uploaded to / downloaded from this drone)
        DroneSelector {
            anchors.verticalCenter: parent.verticalCenter
            showStatusButton: false
        }
        // ITERAGRI: Manual / AB / Waypoint
        CargoModeSelector {
            anchors.verticalCenter: parent.verticalCenter
            visible: _root.cargoPage
        }
        ShellButton {
            anchors.verticalCenter: parent.verticalCenter
            text: _root.cargoPage ? qsTr("Cargo") : qsTr("Penyemprotan")
            iconSource: _root.cargoPage ? "/iteragri/icons/cargo.svg" : "/iteragri/icons/spray-menu.svg"
            variant: _root.sprayMenuOpen ? "primary" : "secondary"
            onClicked: _root.sprayMenuToggled()
        }
    }

    QGCFlickable {
        id: toolsFlickable
        anchors.bottomMargin: 1
        anchors.left: leftRow.right                       // ITERAGRI
        anchors.leftMargin: ScreenTools.defaultFontPixelWidth
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right                       // ITERAGRI
        anchors.rightMargin: ScreenTools.defaultFontPixelWidth * 0.5
        contentWidth: toolIndicators.width
        flickableDirection: Flickable.HorizontalFlick

        PlanToolBarIndicators {
            id: toolIndicators
            x: Math.max(0, toolsFlickable.width - width)   // ITERAGRI: right-aligned
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            planMasterController: _root.planMasterController
            showRallyPointsHelp: _root.showRallyPointsHelp
            onToolbarButtonClicked: _root.toolbarButtonClicked()
        }
    }

    // Small mission download progress bar
    Rectangle {
        id: progressBar
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        height: 4
        width: _controllerProgressPct * parent.width
        color: qgcPal.colorGreen
        visible: false

        onVisibleChanged: {
            if (visible) {
                largeProgressBar._userHide = false
            }
        }
    }

    // Large mission download progress bar
    Rectangle {
        id: largeProgressBar
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height
        color: qgcPal.window
        visible: _showLargeProgress

        property bool _userHide: false
        property bool _showLargeProgress: progressBar.visible && !_userHide && qgcPal.globalTheme === QGCPalette.Light

        Connections {
            target: QGroundControl.multiVehicleManager
            function onActiveVehicleChanged(activeVehicle) { largeProgressBar._userHide = false }
        }

        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: _controllerProgressPct * parent.width
            color: qgcPal.colorGreen
        }

        QGCLabel {
            anchors.centerIn: parent
            text: qsTr("Syncing Mission")
            font.pointSize: ScreenTools.largeFontPointSize
            visible: _controllerProgressPct !== 1
        }

        QGCLabel {
            anchors.centerIn: parent
            text: qsTr("Done")
            font.pointSize: ScreenTools.largeFontPointSize
            visible: _controllerProgressPct === 1
        }

        QGCLabel {
            anchors.margins: _margin
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            text: qsTr("Click anywhere to hide")

            property real _margin: ScreenTools.defaultFontPixelWidth / 2
        }

        MouseArea {
            anchors.fill: parent
            onClicked: largeProgressBar._userHide = true
        }
    }

    // Progress bar
    Connections {
        target: planMasterController.missionController

        function onProgressPctChanged(progressPct) {
            if (progressPct === 1) {
                if (_root.visible) {
                    resetProgressTimer.start()
                } else {
                    progressBar.visible = false
                }
            } else if (progressPct > 0) {
                progressBar.visible = true
            }
        }
    }

    Timer {
        id: resetProgressTimer
        interval: 3000
        onTriggered: progressBar.visible = false
    }
}
