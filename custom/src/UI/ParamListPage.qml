import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

/// List of autopilot parameters edited with the normal QGC fact controls.
/// params: [ { name: "SPRAY_ENABLE", label: "Aktifkan penyemprot" }, ... ]
/// Parameters QGC does not have yet are listed as missing, with a button that reloads the
/// parameter list from the FC (parameters added by a Lua script after QGC downloaded the list
/// appear this way).
ColumnLayout {
    id:      control
    spacing: ScreenTools.defaultFontPixelHeight * 0.4

    property string title
    property string note
    property var    params: []

    property var  _vehicle:     QGroundControl.multiVehicleManager.activeVehicle
    property real _editorWidth: ScreenTools.defaultFontPixelWidth * 16

    // FactPanelController binds to the drone that is active when it is created,
    // so a new one is made for every drone.
    property var  controller:   null
    property int  _revision:    0
    property bool _requesting:  false

    readonly property var missingNames: {
        const rev = _revision
        const list = []
        if (controller && _vehicle) {
            for (let i = 0; i < params.length; i++) {
                if (!controller.parameterExists(-1, params[i].name)) {
                    list.push(params[i].name)
                }
            }
        }
        return list
    }

    function _recreateController() {
        if (controller) {
            controller.destroy()
            controller = null
        }
        if (_vehicle) {
            controller = controllerComponent.createObject(control)
        }
        _revision++
    }

    /// Reload the whole parameter list from the FC (same as Parameters > Refresh; no error
    /// pop-ups for names the FC really does not have)
    function requestMissing() {
        if (!_vehicle) {
            return
        }
        _vehicle.parameterManager.refreshAllParameters()
        _requesting = true
        requestTimer.ticks = 0
        requestTimer.start()
    }

    on_VehicleChanged:      _recreateController()
    Component.onCompleted:  _recreateController()

    Component {
        id: controllerComponent

        FactPanelController { }
    }

    // re-check while the list reloads (some names may not exist at all)
    Timer {
        id:             requestTimer
        interval:       1000
        repeat:         true
        property int ticks: 0
        onTriggered: {
            control._revision++
            const loading = control._vehicle && control._vehicle.parameterManager.loadProgress > 0 && control._vehicle.parameterManager.loadProgress < 1
            if (++ticks >= 60 || (!loading && ticks >= 3) || control.missingNames.length === 0) {
                stop()
                control._requesting = false
            }
        }
    }

    Connections {
        target:                         control._vehicle ? control._vehicle.parameterManager : null
        function onParametersReadyChanged() { control._revision++ }
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    QGCLabel {
        text:           control.title
        font.bold:      true
        font.pointSize: ScreenTools.mediumFontPointSize
        visible:        text !== ""
    }

    QGCLabel {
        Layout.fillWidth: true
        text:             control.note
        wrapMode:         Text.WordWrap
        font.pointSize:   ScreenTools.smallFontPointSize
        opacity:          0.85
        visible:          text !== ""
    }

    QGCLabel {
        Layout.fillWidth: true
        text:             qsTr("Hubungkan drone untuk mengubah parameter.")
        visible:          !control._vehicle
        wrapMode:         Text.WordWrap
    }

    RowLayout {
        Layout.fillWidth:   true
        spacing:            ScreenTools.defaultFontPixelWidth
        visible:            !!control._vehicle && control.missingNames.length > 0

        QGCLabel {
            Layout.fillWidth:   true
            text:               control._requesting ? qsTr("Memuat ulang parameter dari FC...")
                                                    : qsTr("%1 parameter belum ada di daftar QGC.").arg(control.missingNames.length)
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
        }
        QGCButton {
            text:       qsTr("Muat ulang dari FC")
            enabled:    !control._requesting
            onClicked:  control.requestMissing()
        }
    }

    Rectangle {
        Layout.fillWidth:       true
        Layout.preferredHeight: paramColumn.implicitHeight + 2
        radius:                 ScreenTools.defaultBorderRadius * 2
        color:                  qgcPal.button
        border.color:           qgcPal.windowShadeDark
        border.width:           1
        visible:                !!control._vehicle && !!control.controller

        Column {
            id:     paramColumn
            x:      1
            y:      1
            width:  parent.width - 2

            Repeater {
                model: (control._vehicle && control.controller) ? control.params : []

                Item {
                    id:     row
                    width:  paramColumn.width
                    height: rowLayout.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.6

                    required property var modelData
                    required property int index

                    property bool _exists: { control._revision; return control.controller ? control.controller.parameterExists(-1, modelData.name) : false }
                    property var  _fact:   _exists ? control.controller.getParameterFact(-1, modelData.name, false) : null

                    Rectangle {
                        anchors.left:   parent.left
                        anchors.right:  parent.right
                        anchors.top:    parent.top
                        height:         1
                        color:          qgcPal.windowShade
                        visible:        row.index > 0
                    }

                    RowLayout {
                        id:                     rowLayout
                        anchors.left:           parent.left
                        anchors.right:          parent.right
                        anchors.leftMargin:     ScreenTools.defaultFontPixelWidth
                        anchors.rightMargin:    ScreenTools.defaultFontPixelWidth
                        anchors.verticalCenter: parent.verticalCenter
                        spacing:                ScreenTools.defaultFontPixelWidth

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing:          0

                            QGCLabel {
                                Layout.fillWidth: true
                                text:             row.modelData.label
                                font.bold:        true
                                elide:            Text.ElideRight
                            }
                            QGCLabel {
                                text:           row._exists ? row.modelData.name : qsTr("%1 · belum ada di FC").arg(row.modelData.name)
                                font.pointSize: ScreenTools.smallFontPointSize
                                font.family:    "monospace"
                                opacity:        0.75
                            }
                        }

                        Loader {
                            Layout.preferredWidth: control._editorWidth
                            active:                row._fact !== null
                            sourceComponent:       (row._fact && row._fact.enumStrings.length > 0) ? comboEditor : textEditor

                            property var _fact: row._fact

                            Component {
                                id: textEditor
                                FactTextField {
                                    fact: parent ? parent._fact : null
                                }
                            }
                            Component {
                                id: comboEditor
                                FactComboBox {
                                    fact: parent ? parent._fact : null
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
