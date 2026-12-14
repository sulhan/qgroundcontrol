import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.PlanView

import Iteragri.UI

/// "Penyemprotan" menu of the Plan view. Replaces the always-open right panel of QGC:
/// it slides in from the right when opened from the toolbar (or when an item is selected / a new
/// plan is started) and holds
///   - the Misi / Pagar / Rally switch (moved here from the toolbar),
///   - a summary of the spray patterns in the plan (area, lanes, liquid, refills, time),
///   - the QGC plan tree (plan info, templates, defaults, mission items, fence, rally) unchanged.
Item {
    id: root

    required property var editorMap
    required property var planMasterController

    property int  editingLayer:  PlanEditLayers.layerMission
    property bool open:          false

    signal editingLayerChangeRequested(int layer)

    property var  _missionController: planMasterController.missionController
    property real _pad:               ScreenTools.defaultFontPixelWidth

    // Spray patterns in the plan (SprayComplexItem exposes litersRequired)
    property var _sprayItems: {
        const items = []
        const vis = _missionController.visualItems
        if (vis) {
            for (let i = 0; i < vis.count; i++) {
                const item = vis.get(i)
                if (item && typeof item.litersRequired === "number") {
                    items.push(item)
                }
            }
        }
        return items
    }

    function _sum(prop) {
        let total = 0
        for (let i = 0; i < _sprayItems.length; i++) {
            const v = _sprayItems[i][prop]
            if (typeof v === "number" && !isNaN(v)) {
                total += v
            }
        }
        return total
    }

    function _num(v, decimals) {
        return v.toLocaleString(Qt.locale(), "f", decimals)
    }

    function _time(sec) {
        const s = Math.round(sec)
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        return h > 0 ? qsTr("%1 j %2 mnt").arg(h).arg(m) : qsTr("%1 mnt").arg(Math.max(m, s > 0 ? 1 : 0))
    }

    function selectNextNotReady() {
        for (var i = 0; i < _missionController.visualItems.count; i++) {
            var vmi = _missionController.visualItems.get(i)
            if (vmi.readyForSaveState === VisualMissionItem.NotReadyForSaveData) {
                _missionController.setCurrentPlanViewSeqNum(vmi.sequenceNumber, true)
                break
            }
        }
    }

    function selectLayer(nodeType) {
        root.open = true
        planTreeView.selectLayer(nodeType)
    }

    function toggle() {
        root.open = !root.open
    }

    // Slide in / out (PlanView uses width + anchors.rightMargin for the free map area)
    anchors.rightMargin: open ? 0 : -width
    Behavior on anchors.rightMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    visible: anchors.rightMargin > -width

    Rectangle {
        id:             panelBackground
        anchors.fill:   parent
        color:          IteragriTheme.pageBackground
        opacity:        0.97

        Rectangle {
            anchors.left:   parent.left
            anchors.top:    parent.top
            anchors.bottom: parent.bottom
            width:          1
            color:          IteragriTheme.border
        }
    }

    // Block clicks to the map under the menu
    DeadMouseArea {
        anchors.fill: parent
    }

    ColumnLayout {
        anchors.fill:       parent
        anchors.margins:    root._pad
        spacing:            root._pad

        // ---- header ----
        RowLayout {
            Layout.fillWidth:   true
            spacing:            root._pad

            Rectangle {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2.4
                Layout.preferredHeight: Layout.preferredWidth
                radius:                 width * 0.3
                color:                  IteragriTheme.primary

                QGCColoredImage {
                    anchors.centerIn:   parent
                    width:              parent.width * 0.6
                    height:             width
                    source:             "/iteragri/icons/spray-menu.svg"
                    color:              "white"
                }
            }

            ColumnLayout {
                Layout.fillWidth:   true
                spacing:            0

                QGCLabel {
                    text:           qsTr("Penyemprotan")
                    font.pointSize: ScreenTools.largeFontPointSize
                    font.bold:      true
                    color:          IteragriTheme.navy
                }
                QGCLabel {
                    Layout.fillWidth:   true
                    text:               root.planMasterController.currentPlanFileName !== "" ? root.planMasterController.currentPlanFileName
                                                                                         : qsTr("Rencana baru (belum disimpan)")
                    elide:              Text.ElideMiddle
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              IteragriTheme.textMuted
                }
            }

            Rectangle {
                Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 2
                Layout.preferredHeight: Layout.preferredWidth
                radius:                 width / 2
                color:                  closeMouse.pressed ? IteragriTheme.border : IteragriTheme.card

                QGCColoredImage {
                    anchors.centerIn:   parent
                    width:              parent.width * 0.5
                    height:             width
                    source:             "/iteragri/icons/close.svg"
                    color:              IteragriTheme.navy
                }
                QGCMouseArea {
                    id:             closeMouse
                    anchors.fill:   parent
                    onClicked:      root.open = false
                }
            }
        }

        // ---- Misi / Pagar / Rally ----
        LayerSegmented {
            Layout.fillWidth:   true
            model:              PlanEditLayers.layerInfos
            editingLayer:       root.editingLayer
            onLayerChosen:      (nodeType) => root.selectLayer(nodeType)
        }

        // ---- spray summary ----
        Rectangle {
            Layout.fillWidth:       true
            Layout.preferredHeight: summaryGrid.implicitHeight + root._pad * 1.6
            radius:                 ScreenTools.defaultFontPixelHeight * 0.5
            color:                  IteragriTheme.card
            border.width:           1
            border.color:           IteragriTheme.border
            visible:                root.editingLayer === PlanEditLayers.layerMission

            GridLayout {
                id:                 summaryGrid
                anchors.left:       parent.left
                anchors.right:      parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins:    root._pad * 0.8
                columns:            3
                rowSpacing:         ScreenTools.defaultFontPixelHeight * 0.4
                columnSpacing:      root._pad

                QGCLabel {
                    Layout.columnSpan:  3
                    Layout.fillWidth:   true
                    text:               root._sprayItems.length === 0
                                            ? qsTr("Belum ada pola semprot. Pilih template \"Penyemprotan\" atau tombol Pola di kiri, lalu gambar batas lahan di peta.")
                                            : qsTr("%1 pola semprot di rencana ini").arg(root._sprayItems.length)
                    wrapMode:           Text.WordWrap
                    font.pointSize:     ScreenTools.smallFontPointSize
                    color:              IteragriTheme.textMuted
                }

                Repeater {
                    model: root._sprayItems.length === 0 ? [] : [
                        { icon: "area",        label: qsTr("Luas lahan"), value: root._num(root._sum("fieldAreaHa"), 2),     unit: qsTr("ha") },
                        { icon: "pattern",     label: qsTr("Jalur"),      value: root._num(root._sum("laneCount"), 0),       unit: "" },
                        { icon: "tank",        label: qsTr("Cairan"),     value: root._num(root._sum("litersRequired"), 1),  unit: "L" },
                        { icon: "refill",      label: qsTr("Isi ulang"),  value: root._num(root._sum("refillsRequired"), 0), unit: qsTr("kali") },
                        { icon: "route",       label: qsTr("Jarak"),      value: root._num((root._sum("sprayLengthM") + root._sum("transitLengthM")) / 1000, 2), unit: "km" },
                        { icon: "flight-time", label: qsTr("Waktu"),      value: root._time(root._sum("totalTimeSec")),       unit: "" }
                    ]

                    RowLayout {
                        required property var modelData
                        Layout.fillWidth:   true
                        spacing:            ScreenTools.defaultFontPixelWidth * 0.6

                        Rectangle {
                            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 1.8
                            Layout.preferredHeight: Layout.preferredWidth
                            radius:                 width * 0.3
                            color:                  "#e3f3fb"

                            QGCColoredImage {
                                anchors.centerIn:   parent
                                width:              parent.width * 0.6
                                height:             width
                                source:             "/iteragri/icons/" + modelData.icon + ".svg"
                                color:              IteragriTheme.primary
                            }
                        }

                        ColumnLayout {
                            spacing: 0
                            QGCLabel {
                                text:           modelData.label.toUpperCase()
                                font.pointSize: ScreenTools.smallFontPointSize
                                font.bold:      true
                                color:          IteragriTheme.textMuted
                            }
                            QGCLabel {
                                text:           modelData.value + (modelData.unit !== "" ? " " + modelData.unit : "")
                                font.bold:      true
                                color:          IteragriTheme.navy
                            }
                        }
                    }
                }
            }
        }

        // ---- QGC plan tree (plan info, templates, defaults, items, fence, rally) ----
        Rectangle {
            Layout.fillWidth:   true
            Layout.fillHeight:  true
            radius:             ScreenTools.defaultFontPixelHeight * 0.5
            color:              IteragriTheme.card
            border.width:       1
            border.color:       IteragriTheme.border
            clip:               true

            PlanTreeView {
                id:                     planTreeView
                objectName:             "planView_planTree"
                anchors.fill:           parent
                anchors.margins:        2
                editorMap:              root.editorMap
                planMasterController:   root.planMasterController
                onEditingLayerChangeRequested: (layer) => root.editingLayerChangeRequested(layer)
            }
        }
    }
}
