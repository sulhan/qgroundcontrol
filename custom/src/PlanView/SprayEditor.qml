import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import Iteragri.UI

/// Editor panel for SprayComplexItem (right-hand mission item list in Plan view).
Rectangle {
    id:     _root
    // implicit size: a Loader in a layout (Penyemprotan menu) sizes its item from it; a fixed
    // height here was overridden by the Loader (0) and the page could not scroll to the editor
    implicitHeight: visible ? (editorColumn.implicitHeight + (_margin * 2)) : 0
    implicitWidth:  availableWidth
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

    /// Section title that cannot be collapsed (SectionHeader is a CheckBox: one accidental
    /// tap hides the whole section, which looked like the spray fields had disappeared).
    component Heading: ColumnLayout {
        id: heading
        property string text
        spacing: 2

        QGCPalette { id: headingPal; colorGroupEnabled: true }

        Item { Layout.preferredHeight: ScreenTools.defaultFontPixelWidth / 2; width: 1 }
        QGCLabel { Layout.fillWidth: true; font.bold: true; text: heading.text }
        Rectangle { Layout.fillWidth: true; height: 1; color: headingPal.text }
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

        // ------------------------------------------------------------- field
        QGCLabel {
            Layout.fillWidth:    true
            wrapMode:            Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            visible:             !_fieldValid
            text:                qsTr("Atur batas lahan dengan tombol di atas peta: Polygon (ketuk tiap sudut), Square (0,3 ha), atau Track (tandai sudut dari posisi drone).")
        }

        QGCLabel {
            Layout.fillWidth: true
            visible:          _fieldValid
            text:             qsTr("Luas lahan: %1 ha").arg(missionItem.fieldAreaHa.toFixed(2))
            font.bold:        true
        }

        // ------------------------------------------------------------- spray settings
        Heading {
            Layout.fillWidth: true
            text:             qsTr("Parameter semprot")
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing:          _margin

            FactStepper { Layout.fillWidth: true; fact: missionItem.swathWidth }
            FactStepper { Layout.fillWidth: true; fact: missionItem.sprayHeight }
            FactSegmented {
                Layout.fillWidth: true
                label:            qsTr("Acuan ketinggian")
                fact:             missionItem.altitudeMode
                setsFact:         false
                // Ikuti track: spray height 0 (route = drone heights when saved); others: 3 m
                onSelected:       (index) => missionItem.selectAltitudeMode(missionItem.altitudeMode.enumValues[index])
            }
            // "Ikuti track": heights recorded with the Track tool (sloped fields)
            Rectangle {
                id:                     trackCard
                Layout.fillWidth:       true
                Layout.preferredHeight: trackColumn.implicitHeight + _margin * 2
                visible:                missionItem.followTrack || _recording
                radius:                 _radius
                color:                  "transparent"
                border.width:           1
                border.color:           qgcPal.text

                property var    _vehicle:  QGroundControl.multiVehicleManager.activeVehicle
                property bool   _recording: missionItem.pendingElevationCount >= 0
                property string _mismatch: (_vehicle && missionItem.elevationCount >= 0) ? missionItem.homeMismatch(_vehicle.homePosition) : ""

                ColumnLayout {
                    id:                 trackColumn
                    anchors.left:       parent.left
                    anchors.right:      parent.right
                    anchors.top:        parent.top
                    anchors.margins:    _margin
                    spacing:            _margin / 2

                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            trackCard._recording
                        color:              qgcPal.colorGreen
                        font.bold:          true
                        text:               qsTr("Sedang merekam: %1 titik ketinggian. Tersimpan setelah Selesai di toolbar peta.").arg(missionItem.pendingElevationCount)
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            missionItem.elevationCount === 0 && !trackCard._recording
                        text:               qsTr("Belum ada titik ketinggian. Di toolbar peta pilih Track, terbangkan drone ke tiap sudut lahan pada tinggi terbang yang diinginkan lalu Tambah titik, kemudian Selesai. Tiap lajur terbang lurus dari ujung ke ujung, tingginya mengikuti titik-titik itu.")
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            missionItem.elevationCount > 0
                        font.bold:          true
                        text:               qsTr("%1 titik ketinggian, kemiringan %2°, tinggi terbang di titik %3 s/d %4 m dari home")
                                                .arg(missionItem.elevationCount)
                                                .arg(missionItem.surfaceSlopeDeg.toLocaleString(Qt.locale(), "f", 1))
                                                .arg(missionItem.flightAltMin.toLocaleString(Qt.locale(), "f", 1))
                                                .arg(missionItem.flightAltMax.toLocaleString(Qt.locale(), "f", 1))
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            missionItem.elevationCount > 0
                        font.pointSize:     ScreenTools.smallFontPointSize
                        text:               qsTr("Tinggi terbang di tiap titik = tinggi drone saat titik disimpan + tinggi semprot (0 = persis sama; label coklat di peta). Di antara titik tinggi berubah lurus. Titik yang tidak satu bidang: lahan dibagi segitiga, lajur mendapat waypoint di garis batasnya (selisih maks %1 m). Lepas landas dari home yang sama dengan saat Track.")
                                                .arg(missionItem.surfaceTol.toLocaleString(Qt.locale(), "f", 2))
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            missionItem.groundPointCount > 0
                        color:              qgcPal.warningText
                        font.pointSize:     ScreenTools.smallFontPointSize
                        text:               qsTr("%1 titik disimpan saat drone di darat: di titik itu jalur 3 m di atas tanah (+ tinggi semprot).").arg(missionItem.groundPointCount)
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            missionItem.elevationCount > 0 && missionItem.surfaceTol > 0.26
                        color:              qgcPal.warningText
                        font.pointSize:     ScreenTools.smallFontPointSize
                        text:               qsTr("Banyak waypoint lereng: selisih dinaikkan ke %1 m agar jumlah waypoint tetap wajar.").arg(missionItem.surfaceTol.toLocaleString(Qt.locale(), "f", 2))
                    }
                    QGCCheckBox {
                        Layout.fillWidth:   true
                        visible:            missionItem.followTrack
                        text:               qsTr("Pakai radar bawah (jaga tinggi minimal)")
                        checked:            missionItem.radarGuard
                        onClicked:          missionItem.radarGuard = checked
                    }
                    FactStepper {
                        Layout.fillWidth:   true
                        visible:            missionItem.followTrack && missionItem.radarGuard
                        fact:               missionItem.radarMin
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            missionItem.followTrack && missionItem.radarGuard
                        font.pointSize:     ScreenTools.smallFontPointSize
                        text:               qsTr("Bila radar membaca kurang dari batas ini di lajur (bukan saat lepas landas / mendarat), drone naik sampai batas itu lalu kembali ke jalur setelah aman (script FC v1.8 atau lebih baru, ArduPilot 4.6+).")
                    }
                    QGCLabel {
                        Layout.fillWidth:   true
                        wrapMode:           Text.WordWrap
                        visible:            trackCard._mismatch !== ""
                        color:              qgcPal.warningText
                        font.bold:          true
                        text:               trackCard._mismatch
                    }
                    QGCButton {
                        text:               qsTr("Hapus titik ketinggian")
                        visible:            missionItem.elevationCount > 0
                        onClicked:          missionItem.clearElevation()
                    }
                }
            }
            FactStepper { Layout.fillWidth: true; fact: missionItem.spraySpeed }
            FactStepper { Layout.fillWidth: true; fact: missionItem.doseRate }
            FactStepper { Layout.fillWidth: true; fact: missionItem.tankCapacity }

            RowLayout {
                Layout.fillWidth: true
                spacing:          _margin

                FactStepper {
                    Layout.fillWidth: true
                    fact:             missionItem.laneAngle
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
            text:             advancedHeader.checked ? qsTr("Margin & lanjutan (ketuk untuk tutup)") : qsTr("Margin & lanjutan (ketuk untuk buka)")
            checked:          false
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing:          _margin
            visible:          advancedHeader.checked

            FactStepper { Layout.fillWidth: true; fact: missionItem.edgeMargin }
            FactStepper { Layout.fillWidth: true; fact: missionItem.obstacleMargin }
            FactStepper { Layout.fillWidth: true; fact: missionItem.minSegment }
        }

        // ------------------------------------------------------------- obstacles
        Heading {
            Layout.fillWidth: true
            text:             qsTr("Zona larangan (%1)").arg(missionItem.obstacles.count)
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing:          _margin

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
        Heading {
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
            visible:          _fieldValid && !_hasError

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
            visible:          _fieldValid && !_hasError
            font.pointSize:   ScreenTools.smallFontPointSize
            text:             qsTr("Titik R1, R2, ... di peta = perkiraan posisi tangki habis. Waktu belum termasuk takeoff, perjalanan ke lahan, dan isi ulang.")
        }
    }
}
