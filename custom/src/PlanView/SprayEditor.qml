import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

/// Editor panel for SprayComplexItem (right-hand mission item list in Plan view).
Rectangle {
    id:     _root
    height: visible ? (editorColumn.height + (_margin * 2)) : 0
    width:  availableWidth
    color:  qgcPal.windowShadeDark
    radius: _radius

    required property var  missionItem
    required property real availableWidth

    property real _margin:       ScreenTools.defaultFontPixelWidth / 2
    property real _radius:       ScreenTools.defaultFontPixelWidth / 2
    property real _fieldWidth:   ScreenTools.defaultFontPixelWidth * 10
    property bool _fieldValid:   missionItem.fieldPolygon.isValid
    property bool _hasError:     missionItem.planError !== ""
    property int  _selObstacle:  missionItem.selectedObstacle

    // Callbacks used by QGCMapPolygonVisuals capture mode (kept for API completeness)
    function polygonCaptureStarted()                            { missionItem.clearPolygon() }
    function polygonCaptureFinished(coordinates) {
        for (let i = 0; i < coordinates.length; i++) {
            missionItem.addPolygonCoordinate(coordinates[i])
        }
    }
    function polygonAdjustVertex(vertexIndex, vertexCoordinate) { missionItem.adjustPolygonCoordinate(vertexIndex, vertexCoordinate) }
    function polygonAdjustStarted()  {}
    function polygonAdjustFinished() {}

    function _formatTime(seconds) {
        if (!isFinite(seconds) || seconds <= 0) {
            return "-"
        }
        var s = Math.round(seconds)
        var h = Math.floor(s / 3600)
        var m = Math.floor((s % 3600) / 60)
        var sec = s % 60
        var mm = (m < 10 ? "0" : "") + m
        var ss = (sec < 10 ? "0" : "") + sec
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss)
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    ColumnLayout {
        id:      editorColumn
        spacing: _margin
        anchors {
            top:     parent.top
            left:    parent.left
            right:   parent.right
            margins: _margin
        }

        // ------------------------------------------------------------- field
        QGCLabel {
            Layout.fillWidth:    true
            wrapMode:            Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            visible:             !_fieldValid
            text:                qsTr("Gambar batas lahan di peta dengan Polygon Tools (Basic, Trace, atau muat KML/SHP).")
        }

        QGCLabel {
            Layout.fillWidth: true
            visible:          _fieldValid
            text:             qsTr("Luas lahan: %1 ha").arg(missionItem.fieldAreaHa.toFixed(2))
            font.bold:        true
        }

        // ------------------------------------------------------------- spray settings
        SectionHeader {
            id:               settingsHeader
            Layout.fillWidth: true
            text:             qsTr("Parameter semprot")
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing:          _margin
            visible:          settingsHeader.checked

            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.swathWidth;   textFieldPreferredWidth: _fieldWidth }
            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.sprayHeight;  textFieldPreferredWidth: _fieldWidth }
            LabelledFactComboBox  {
                Layout.fillWidth: true
                label:            qsTr("Acuan ketinggian")
                fact:             missionItem.altitudeMode
                indexModel:       false
            }
            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.spraySpeed;   textFieldPreferredWidth: _fieldWidth }
            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.doseRate;     textFieldPreferredWidth: _fieldWidth }
            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.tankCapacity; textFieldPreferredWidth: _fieldWidth }

            RowLayout {
                Layout.fillWidth: true
                spacing:          _margin

                LabelledFactTextField {
                    Layout.fillWidth:        true
                    fact:                    missionItem.laneAngle
                    textFieldPreferredWidth: _fieldWidth
                }
                QGCButton {
                    text:      qsTr("Auto")
                    enabled:   _fieldValid
                    onClicked: missionItem.autoLaneAngle()
                }
            }

            QGCLabel {
                Layout.fillWidth: true
                wrapMode:         Text.WordWrap
                font.pointSize:   ScreenTools.smallFontPointSize
                text:             qsTr("Auto = sudut dengan jumlah lajur paling sedikit (belokan paling sedikit).")
            }
        }

        SectionHeader {
            id:               advancedHeader
            Layout.fillWidth: true
            text:             qsTr("Margin & lanjutan")
            checked:          false
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing:          _margin
            visible:          advancedHeader.checked

            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.edgeMargin;     textFieldPreferredWidth: _fieldWidth }
            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.obstacleMargin; textFieldPreferredWidth: _fieldWidth }
            LabelledFactTextField { Layout.fillWidth: true; fact: missionItem.minSegment;     textFieldPreferredWidth: _fieldWidth }
        }

        // ------------------------------------------------------------- obstacles
        SectionHeader {
            id:               obstacleHeader
            Layout.fillWidth: true
            text:             qsTr("Zona larangan (%1)").arg(missionItem.obstacles.count)
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing:          _margin
            visible:          obstacleHeader.checked

            QGCLabel {
                Layout.fillWidth: true
                wrapMode:         Text.WordWrap
                font.pointSize:   ScreenTools.smallFontPointSize
                text:             qsTr("Pohon, tiang, rumah, kabel: drone tidak menyemprot dan tidak melintas dalam jarak margin dari zona ini.")
            }

            Repeater {
                model: missionItem.obstacles

                RowLayout {
                    Layout.fillWidth: true
                    spacing:          _margin

                    QGCLabel {
                        Layout.fillWidth: true
                        text:             qsTr("Zona %1").arg(index + 1)
                        font.bold:        index === _selObstacle
                    }
                    QGCButton {
                        text:      index === _selObstacle ? qsTr("Selesai") : qsTr("Edit")
                        onClicked: missionItem.selectedObstacle = (index === _selObstacle) ? -1 : index
                    }
                    QGCButton {
                        text:      qsTr("Hapus")
                        onClicked: missionItem.removeObstacle(index)
                    }
                }
            }

            QGCButton {
                Layout.fillWidth: true
                text:             qsTr("Tambah zona larangan")
                enabled:          _fieldValid
                onClicked:        missionItem.addObstacle(missionItem.fieldPolygon.center, 10)
            }

            QGCLabel {
                Layout.fillWidth: true
                wrapMode:         Text.WordWrap
                visible:          _selObstacle >= 0
                color:            qgcPal.warningText
                text:             qsTr("Mengedit zona %1: seret titik sudut atau tengahnya di peta. Tekan Selesai untuk kembali mengedit batas lahan.").arg(_selObstacle + 1)
            }
        }

        // ------------------------------------------------------------- summary
        SectionHeader {
            id:               summaryHeader
            Layout.fillWidth: true
            text:             qsTr("Ringkasan rencana")
            visible:          _fieldValid
        }

        QGCLabel {
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            visible:          _fieldValid && _hasError
            color:            qgcPal.warningText
            text:             missionItem.planError
        }

        QGCLabel {
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            visible:          _fieldValid && missionItem.routingWarning
            color:            qgcPal.warningText
            text:             qsTr("Peringatan: sebagian jalur transit tidak bisa dibelokkan menghindari zona larangan (zona saling tumpang tindih). Periksa rute di peta.")
        }

        GridLayout {
            Layout.fillWidth: true
            columns:          2
            columnSpacing:    _margin * 2
            rowSpacing:       _margin / 2
            visible:          _fieldValid && summaryHeader.checked && !_hasError

            QGCLabel { text: qsTr("Area tersemprot") }
            QGCLabel { text: qsTr("%1 ha").arg(missionItem.coveredAreaHa.toFixed(2)); Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Kebutuhan cairan") }
            QGCLabel { text: qsTr("%1 L").arg(missionItem.litersRequired.toFixed(1)); Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Isi ulang tangki") }
            QGCLabel { text: qsTr("%1 kali").arg(missionItem.refillsRequired); Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Debit pompa") }
            QGCLabel { text: qsTr("%1 L/menit").arg(missionItem.flowLPerMin.toFixed(2)); Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Waktu semprot") }
            QGCLabel { text: _formatTime(missionItem.sprayTimeSec); Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Waktu total pola") }
            QGCLabel { text: _formatTime(missionItem.totalTimeSec); Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Lajur / segmen") }
            QGCLabel { text: missionItem.laneCount + " / " + missionItem.segmentCount; Layout.alignment: Qt.AlignRight }

            QGCLabel { text: qsTr("Jarak semprot / transit") }
            QGCLabel {
                text:             missionItem.sprayLengthM.toFixed(0) + " / " + missionItem.transitLengthM.toFixed(0) + " m"
                Layout.alignment: Qt.AlignRight
            }

            QGCLabel { text: qsTr("Item misi") }
            QGCLabel { text: missionItem.missionItemCount; Layout.alignment: Qt.AlignRight }
        }

        QGCLabel {
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            visible:          _fieldValid && !_hasError && summaryHeader.checked
            font.pointSize:   ScreenTools.smallFontPointSize
            text:             qsTr("Titik R1, R2, ... di peta = perkiraan posisi tangki habis. Waktu belum termasuk takeoff, perjalanan ke lahan, dan isi ulang.")
        }
    }
}
