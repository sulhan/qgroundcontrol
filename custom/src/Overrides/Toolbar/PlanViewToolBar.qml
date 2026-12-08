// ITERAGRI override of QGroundControl src/Toolbar/PlanViewToolBar.qml (base: Stable_V5.1 8229b89).
// Changes are marked "ITERAGRI:": logo + Terbang/Rencana tabs, Misi/Pagar/Rally switch in the
// toolbar (was floating next to the right panel), plan buttons right-aligned, "⋯" drawer button.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

import QGroundControl
import QGroundControl.Controls
import QGroundControl.PlanView

// ITERAGRI:
import Iteragri.UI

Rectangle {
    id: _root
    width: parent.width
    height: ScreenTools.toolbarHeight
    color: qgcPal.toolbarBackground

    property var planMasterController
    property bool showRallyPointsHelp: false

    // ITERAGRI: edit layer switch (set by PlanView)
    property int  editingLayer: -1
    property var  layerModel:   []
    signal layerChosen(var nodeType)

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

    // ITERAGRI: logo + view tabs + edit layer switch (replaces the Q button)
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
        LayerSegmented {
            anchors.verticalCenter: parent.verticalCenter
            model: _root.layerModel
            editingLayer: _root.editingLayer
            visible: _root.layerModel.length > 0
            onLayerChosen: (nodeType) => _root.layerChosen(nodeType)
        }
    }

    // ITERAGRI: "⋯" settings drawer
    MenuButton {
        id: menuButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        width: height
    }

    QGCFlickable {
        id: toolsFlickable
        anchors.bottomMargin: 1
        anchors.left: leftRow.right                       // ITERAGRI
        anchors.leftMargin: ScreenTools.defaultFontPixelWidth
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: menuButton.left                    // ITERAGRI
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
