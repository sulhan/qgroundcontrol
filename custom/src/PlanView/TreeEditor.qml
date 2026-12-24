import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import Iteragri.UI

/// Editor panel for TreeSprayComplexItem (spraying tree by tree), shown in the Penyemprotan menu:
/// parameters, the tree list (dose and canopy height per tree) and the plan summary.
Rectangle {
    id:     _root
    implicitHeight: visible ? (editorColumn.implicitHeight + (_margin * 2)) : 0
    implicitWidth:  availableWidth
    color:  qgcPal.windowShadeDark
    radius: _radius

    required property var  missionItem
    required property real availableWidth

    property real _margin:  ScreenTools.defaultFontPixelWidth / 2
    property real _radius:  ScreenTools.defaultFontPixelWidth / 2
    property int  _rev:     missionItem.treesRevision
    property bool _hasError: missionItem.planError !== ""
    property real _rowHeight: ScreenTools.defaultFontPixelHeight * 2.4

    function _num(v, d) {
        return (typeof v === "number" && isFinite(v)) ? v.toLocaleString(Qt.locale(), "f", d) : "-"
    }
    function _parse(text) {
        return Number.fromLocaleString(Qt.locale(), text.trim())
    }
    function _formatTime(seconds) {
        if (!isFinite(seconds) || seconds <= 0) {
            return "-"
        }
        const s = Math.round(seconds)
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        const sec = s % 60
        const mm = (m < 10 ? "0" : "") + m
        const ss = (sec < 10 ? "0" : "") + sec
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }
    readonly property var _sourceText: ({ "peta": qsTr("peta"), "radar": qsTr("radar"), "tinggi": qsTr("track"),
                                          "darat": qsTr("darat"), "manual": qsTr("diubah") })

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    component Heading: ColumnLayout {
        id: heading
        property string text
        spacing: 2
        Item { Layout.preferredHeight: ScreenTools.defaultFontPixelWidth / 2; width: 1 }
        QGCLabel { Layout.fillWidth: true; font.bold: true; text: heading.text }
        Rectangle { Layout.fillWidth: true; height: 1; color: qgcPal.text }
    }

    ColumnLayout {
        id:      editorColumn
        spacing: _margin
        anchors {
            top:     parent.top
            left:    parent.left
            right:   parent.right
            margins: _margin
        }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            missionItem.treeCount === 0
            horizontalAlignment: Text.AlignHCenter
            text:               qsTr("Tambah pohon dengan tombol di atas peta: Ketuk peta (tiap ketukan = 1 pohon), atau Track (bawa drone ke atas tiap pohon lalu Track: tambah pohon; tinggi drone dan radar bawah dipakai untuk tinggi kanopi).")
        }

        // ------------------------------------------------------------- parameters
        Heading { Layout.fillWidth: true; text: qsTr("Parameter semprot pohon") }

        FactStepper { Layout.fillWidth: true; fact: missionItem.sprayHeight }
        FactStepper { Layout.fillWidth: true; fact: missionItem.treeHeight }
        FactStepper { Layout.fillWidth: true; fact: missionItem.defaultDose }
        FactStepper { Layout.fillWidth: true; fact: missionItem.hoverFlow }
        FactStepper { Layout.fillWidth: true; fact: missionItem.transitSpeed }
        FactStepper { Layout.fillWidth: true; fact: missionItem.tankCapacity }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            text:               qsTr("Lama semprot tiap pohon = dosis / debit saat hover, dibulatkan ke detik (ArduPilot). Debit saat hover = SPRAY_PUMP_MIN pompa; script FC v1.5 ke atas membuat pompa tetap jalan saat diam di atas pohon.")
        }

        // ------------------------------------------------------------- trees
        Heading { Layout.fillWidth: true; text: qsTr("Pohon (%1)").arg(missionItem.treeCount) }

        Flow {
            Layout.fillWidth: true
            spacing:          _margin
            QGCButton {
                text:       qsTr("Dosis default ke semua")
                enabled:    missionItem.treeCount > 0
                onClicked:  missionItem.applyDoseToAll(missionItem.defaultDose.rawValue)
            }
            QGCButton {
                text:       qsTr("Urutkan rute")
                enabled:    missionItem.treeCount > 2
                onClicked:  missionItem.optimizeOrder()
            }
            QGCButton {
                text:       qsTr("Hapus semua")
                enabled:    missionItem.treeCount > 0
                onClicked:  QGroundControl.showMessageDialog(_root, qsTr("Hapus semua pohon"),
                                                             qsTr("Semua %1 pohon dihapus dari rencana. Lanjutkan?").arg(missionItem.treeCount),
                                                             Dialog.Yes | Dialog.Cancel, function() { missionItem.clearTrees() })
            }
        }

        // header row
        RowLayout {
            Layout.fillWidth:   true
            visible:            missionItem.treeCount > 0
            spacing:            _margin
            QGCLabel { Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 4; text: "#"; font.bold: true }
            QGCLabel { Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9; text: qsTr("Dosis L"); font.bold: true }
            QGCLabel { Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 9; text: qsTr("Kanopi m"); font.bold: true }
            QGCLabel { Layout.fillWidth: true; text: qsTr("Semprot"); font.bold: true }
        }

        ListView {
            id:                     treeList
            Layout.fillWidth:       true
            Layout.preferredHeight: Math.min(missionItem.treeCount, 8) * _rowHeight
            visible:                missionItem.treeCount > 0
            clip:                   true
            model:                  missionItem.treeCount
            currentIndex:           missionItem.selectedTree
            boundsBehavior:         Flickable.StopAtBounds
            onCurrentIndexChanged:  if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

            delegate: Rectangle {
                id:         row
                required property int index
                property var tree:     { _root._rev; return missionItem.tree(index) }
                property bool selected: index === missionItem.selectedTree
                width:      treeList.width
                height:     _rowHeight
                color:      selected ? Qt.rgba(1, 0.78, 0.27, 0.35) : "transparent"
                radius:     _radius

                MouseArea {
                    anchors.fill:   parent
                    onClicked:      missionItem.selectedTree = row.index
                }

                RowLayout {
                    anchors.fill:       parent
                    anchors.leftMargin: _margin
                    spacing:            _margin

                    QGCLabel {
                        Layout.preferredWidth: ScreenTools.defaultFontPixelWidth * 4
                        text:                  row.index + 1
                        font.bold:             row.selected
                        color:                 row.tree.refill ? "#8e44ad" : qgcPal.text
                    }
                    QGCTextField {
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 9
                        text:                   _num(row.tree.dose, 2)
                        inputMethodHints:       Qt.ImhFormattedNumbersOnly
                        onEditingFinished: {
                            const v = _parse(text)
                            if (isFinite(v) && v >= 0) {
                                missionItem.setTreeDose(row.index, v)
                            } else {
                                text = _num(row.tree.dose, 2)
                            }
                        }
                    }
                    QGCTextField {
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 9
                        text:                   _num(row.tree.canopy, 1)
                        inputMethodHints:       Qt.ImhFormattedNumbersOnly
                        onEditingFinished: {
                            const v = _parse(text)
                            if (isFinite(v)) {
                                missionItem.setTreeCanopy(row.index, v)
                            } else {
                                text = _num(row.tree.canopy, 1)
                            }
                        }
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        elide:              Text.ElideRight
                        font.pointSize:     ScreenTools.smallFontPointSize
                        text:               qsTr("%1 s · %2").arg(row.tree.seconds).arg(_sourceText[row.tree.source] || "-")
                    }
                    QGCButton {
                        text:       qsTr("Hapus")
                        onClicked:  missionItem.removeTree(row.index)
                    }
                }
            }
        }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            missionItem.treeCount > 0
            font.pointSize:     ScreenTools.smallFontPointSize
            text:               qsTr("Kanopi = tinggi pucuk dari home. Drone menyemprot pada kanopi + tinggi di atas kanopi. Asal: radar (Track + radar bawah), track (tanpa radar: tinggi drone - tinggi di atas kanopi), darat (Track di darat + tinggi pohon), peta (tinggi pohon). Pohon dengan nomor ungu: tangki diperkirakan habis di situ.")
        }

        // ------------------------------------------------------------- summary
        Heading { Layout.fillWidth: true; text: qsTr("Ringkasan rencana"); visible: missionItem.treeCount > 0 }

        QGCLabel {
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            visible:            _hasError && missionItem.treeCount > 0
            color:              qgcPal.warningText
            text:               missionItem.planError
        }

        GridLayout {
            Layout.fillWidth:   true
            columns:            2
            columnSpacing:      _margin * 2
            rowSpacing:         _margin / 2
            visible:            missionItem.treeCount > 0 && !_hasError

            QGCLabel { text: qsTr("Kebutuhan cairan") }
            QGCLabel { text: qsTr("%1 L").arg(_num(missionItem.litersRequired, 2)); Layout.alignment: Qt.AlignRight }
            QGCLabel { text: qsTr("Isi ulang tangki") }
            QGCLabel { text: qsTr("%1 kali").arg(missionItem.refillsRequired); Layout.alignment: Qt.AlignRight }
            QGCLabel { text: qsTr("Waktu semprot") }
            QGCLabel { text: _formatTime(missionItem.sprayTimeSec); Layout.alignment: Qt.AlignRight }
            QGCLabel { text: qsTr("Waktu total") }
            QGCLabel { text: _formatTime(missionItem.totalTimeSec); Layout.alignment: Qt.AlignRight }
            QGCLabel { text: qsTr("Jarak terbang") }
            QGCLabel { text: qsTr("%1 m").arg(_num(missionItem.transitLengthM, 0)); Layout.alignment: Qt.AlignRight }
            QGCLabel { text: qsTr("Item misi") }
            QGCLabel { text: missionItem.missionItemCount; Layout.alignment: Qt.AlignRight }
        }
    }
}
