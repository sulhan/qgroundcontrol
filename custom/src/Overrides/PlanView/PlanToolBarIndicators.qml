// ITERAGRI override of QGroundControl src/PlanView/PlanToolBarIndicators.qml (base: Stable_V5.1 8229b89).
// Changes marked "ITERAGRI:": Indonesian labels; plans restored per drone by PlanStore (a stored copy
// opened with loadFromFile) count as "same as the drone" and are never saved over; Kosongkan clears
// only the editor (the plan stays on the drone, as on the Penyemprotan menu).
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

// Toolbar for Plan View
RowLayout {
    required property var planMasterController
    property bool showRallyPointsHelp: false

    signal toolbarButtonClicked()

    id: root
    spacing: ScreenTools.defaultFontPixelWidth

    property var _planMasterController: planMasterController
    property var _missionController: _planMasterController.missionController
    property var _geoFenceController: _planMasterController.geoFenceController
    property var _rallyPointController: _planMasterController.rallyPointController
    property bool _controllerOffline: _planMasterController.offline
    property var _saveDirty: _planMasterController.dirtyForSave
    // ITERAGRI: a stored plan the drone holds, opened from PlanStore, needs no upload
    readonly property var _planStore: QGroundControl.corePlugin.planStore
    property bool _planMatchesDrone: {
        const pmc = _planMasterController
        void(pmc.dirtyForUpload + pmc.dirtyForSave + pmc.currentPlanFile + pmc.containsItems + pmc.offline + pmc.syncInProgress)
        void(pmc.managerVehicle)
        return _planStore ? _planStore.editorMatchesVehicle(pmc) : !pmc.dirtyForUpload
    }
    property bool _inStoreFile: _planStore ? _planStore.isStoreFile(_planMasterController.currentPlanFile) : false
    property var _uploadDirty: _planMasterController.dirtyForUpload && !_planMatchesDrone
    property var _syncInProgress: _planMasterController.syncInProgress
    property var _visualItems: _missionController.visualItems
    property bool _hasPlanItems: _planMasterController.containsItems

    readonly property real _margins: ScreenTools.defaultFontPixelWidth

    function _uploadClicked() {
        _planMasterController.upload()
    }

    function _downloadClicked() {
        if (_saveDirty) {
            QGroundControl.showMessageDialog(root, qsTr("Tampilkan rencana di drone"),
                                         qsTr("Ada perubahan yang belum disimpan. Menampilkan rencana yang ada di drone akan membuang perubahan itu. Lanjutkan?"),
                                         Dialog.Yes | Dialog.Cancel,
                                         function() { _planMasterController.showPlanOnDrone() })
        } else {
            _planMasterController.showPlanOnDrone()
        }
    }

    function _openButtonClicked() {
        // Unsent changes don't matter when offline or when the plan is safely saved to a file
        let planSafeOnDisk = !_saveDirty && _planMasterController.currentPlanFile !== "" && !_inStoreFile
        let unsentChanges = _uploadDirty && !_controllerOffline && !planSafeOnDisk
        if (_saveDirty || unsentChanges) {
            let msg
            if (_saveDirty && unsentChanges) {
                msg = qsTr("Ada perubahan yang belum disimpan dan belum di-upload. Membuka rencana lain akan membuang perubahan itu. Lanjutkan?")
            } else if (_saveDirty) {
                msg = qsTr("Ada perubahan yang belum disimpan. Membuka rencana lain akan membuang perubahan itu. Lanjutkan?")
            } else {
                msg = qsTr("Ada perubahan yang belum di-upload. Membuka rencana lain akan membuang perubahan itu. Lanjutkan?")
            }
            QGroundControl.showMessageDialog(root, qsTr("Buka rencana"),
                                        msg,
                                        Dialog.Yes | Dialog.Cancel,
                                        function() { _planMasterController.loadFromSelectedFile() } )
        } else {
            _planMasterController.loadFromSelectedFile()
        }
    }

    function _saveButtonClicked() {
        // ITERAGRI: a copy kept by PlanStore is not the user's file: ask for a file name
        if (_planMasterController.currentPlanFile === "" || _inStoreFile) {
            _planMasterController.saveToSelectedFile()
        } else {
            _planMasterController.saveToCurrent()
        }
    }

    function _saveAsKMLClicked() {
        // Don't save if we only have Mission Settings item
        if (_visualItems.count > 1) {
            _planMasterController.saveKmlToSelectedFile()
        }
    }

    function _storageClearButtonClicked() {
        QGroundControl.showMessageDialog(root, qsTr("Kosongkan editor"),
                                     qsTr("Kosongkan peta untuk membuat rencana baru? Rencana di drone tidak terhapus dan bisa ditampilkan lagi dari menu ☰."),
                                     Dialog.Yes | Dialog.Cancel,
                                     function() { _planMasterController.clearEditor(); })
    }

    function _vehicleClearButtonClicked() {
        QGroundControl.showMessageDialog(root, qsTr("Clear"),
                                     qsTr("Are you sure you want to remove the plan from the vehicle and the plan editor?"),
                                     Dialog.Yes | Dialog.Cancel,
                                     function() {
                                        _planMasterController.removeAllFromVehicle()
                                     })
    }

    // ITERAGRI: editor only; the plan on the drone stays (a finished or paused mission is kept there)
    function _clearClicked() {
        _storageClearButtonClicked();
    }

    QGCPalette { id: qgcPal }

    QGCButton {
        objectName: "planToolbar_openButton"
        text: qsTr("Buka")
        iconSource: "/qmlimages/Plan.svg"
        enabled: !_planMasterController.syncInProgress
        onClicked: { toolbarButtonClicked(); _openButtonClicked() }
    }

    QGCButton {
        objectName: "planToolbar_saveButton"
        text: qsTr("Simpan")
        iconSource: "/res/SaveToDisk.svg"
        enabled: !_syncInProgress && _hasPlanItems
        primary: _saveDirty || (_hasPlanItems && !_planMatchesDrone && (_planMasterController.currentPlanFile === "" || _inStoreFile))
        onClicked: { toolbarButtonClicked(); _saveButtonClicked() }
    }

    QGCButton {
        id: uploadButton
        objectName: "planToolbar_uploadButton"
        text: qsTr("Upload")
        iconSource: "/res/UploadToVehicle.svg"
        enabled: !_syncInProgress && _hasPlanItems && !_controllerOffline
        visible: !_syncInProgress
        primary: _uploadDirty && !_controllerOffline
        onClicked: { toolbarButtonClicked(); _uploadClicked() }
    }

    QGCButton {
        objectName: "planToolbar_clearButton"
        text: qsTr("Kosongkan")
        iconSource: "/res/TrashCan.svg"
        enabled: !_syncInProgress
        onClicked: { toolbarButtonClicked(); _clearClicked() }
    }

    QGCButton {
        objectName: "planToolbar_hamburgerButton"
        iconSource: "qrc:/qmlimages/Hamburger.svg"

        onClicked: {
            let position = Qt.point(width, height / 2)
            // For some strange reason using mainWindow in mapToItem doesn't work, so we use globals.parent instead which also gets us mainWindow
            position = mapToItem(globals.parent, position)
            var dropPanel = hamburgerDropPanelComponent.createObject(mainWindow, { clickRect: Qt.rect(position.x, position.y, 0, 0) })
            dropPanel.open()
        }
    }

    QGCLabel {
        text:    qsTr("Ketuk peta untuk menambah titik rally")
        visible: root.showRallyPointsHelp
        Layout.alignment: Qt.AlignVCenter
    }

    Component {
        id: hamburgerDropPanelComponent

        DropPanel {
            id: dropPanel

            sourceComponent: Component {
                ColumnLayout {
                    spacing: ScreenTools.defaultFontPixelHeight / 2

                    QGCButton {
                        objectName: "planToolbar_saveAsButton"
                        Layout.fillWidth: true
                        text: qsTr("Simpan sebagai…")
                        enabled: !_syncInProgress && _hasPlanItems

                        onClicked: {
                            dropPanel.close()
                            _planMasterController.saveToSelectedFile()
                        }
                    }

                    QGCButton {
                        Layout.fillWidth: true
                        text: qsTr("Simpan sebagai KML")
                        enabled: !_syncInProgress && _hasPlanItems

                        onClicked: {
                            dropPanel.close()
                            _saveAsKMLClicked()
                        }
                    }

                    QGCButton {
                        Layout.fillWidth: true
                        text: qsTr("Tampilkan rencana di drone")
                        enabled: !_syncInProgress && !_controllerOffline
                        visible: !_syncInProgress

                        onClicked: {
                            dropPanel.close()
                            _downloadClicked()
                        }
                    }
                }
            }
        }
    }
}
