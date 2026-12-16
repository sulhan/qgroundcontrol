import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import Iteragri.UI

/// Editor panel for CargoComplexItem ("Antar barang") in the Plan view right panel.
Rectangle {
    id:     _root
    height: visible ? (editorColumn.height + (_margin * 2)) : 0
    width:  availableWidth
    color:  qgcPal.windowShadeDark
    radius: _radius

    required property var  missionItem
    required property real availableWidth

    property real _margin: ScreenTools.defaultFontPixelWidth / 2
    property real _radius: ScreenTools.defaultFontPixelWidth / 2
    property int  _method: missionItem.method.rawValue   // 0 land & release, 1 winch, 2 air drop
    property bool _valid:  missionItem.planError === ""

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    component Heading: ColumnLayout {
        id: heading
        property string text
        spacing: 2

        QGCPalette { id: headingPal; colorGroupEnabled: true }

        Item { Layout.preferredHeight: ScreenTools.defaultFontPixelWidth / 2; width: 1 }
        QGCLabel { Layout.fillWidth: true; font.bold: true; text: heading.text }
        Rectangle { Layout.fillWidth: true; height: 1; color: headingPal.text }
    }

    function _formatTime(seconds) {
        if (!isFinite(seconds) || seconds <= 0) {
            return "-"
        }
        var s = Math.round(seconds)
        var m = Math.floor(s / 60)
        var sec = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (sec < 10 ? "0" : "") + sec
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
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            font.pointSize:   ScreenTools.smallFontPointSize
            text: missionItem.coordinate.isValid
                  ? qsTr("Titik antar %1, %2. Seret penanda \"C\" di peta untuk memindahkan.").arg(missionItem.coordinate.latitude.toFixed(6)).arg(missionItem.coordinate.longitude.toFixed(6))
                  : qsTr("Klik peta untuk menaruh titik antar.")
        }

        // ------------------------------------------------------------- method
        Heading {
            Layout.fillWidth: true
            text:             qsTr("Cara antar")
        }

        FactSegmented {
            Layout.fillWidth: true
            fact:             missionItem.method
            label:            ""
        }

        // ------------------------------------------------------------- route
        Heading {
            Layout.fillWidth: true
            text:             qsTr("Perjalanan")
        }

        FactStepper { Layout.fillWidth: true; fact: missionItem.cruiseAlt }
        FactStepper { Layout.fillWidth: true; fact: missionItem.cruiseSpeed }

        FactCheckBox {
            Layout.fillWidth: true
            text:             missionItem.vtolHover.shortDescription
            fact:             missionItem.vtolHover
            visible:          missionItem.isVtol
        }

        // ------------------------------------------------------------- drop
        Heading {
            Layout.fillWidth: true
            text:             _method === 0 ? qsTr("Mendarat & lepas") : (_method === 1 ? qsTr("Winch") : qsTr("Lepas di udara"))
        }

        FactStepper { Layout.fillWidth: true; fact: missionItem.placeMaxDescent; visible: _method === 0 }
        FactStepper { Layout.fillWidth: true; fact: missionItem.hoverAlt;        visible: _method !== 0 }
        FactStepper { Layout.fillWidth: true; fact: missionItem.winchLength;     visible: _method === 1 }
        FactStepper { Layout.fillWidth: true; fact: missionItem.winchRate;       visible: _method === 1 }
        FactStepper { Layout.fillWidth: true; fact: missionItem.releaseWait;     visible: _method !== 0 }

        QGCLabel {
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            font.pointSize:   ScreenTools.smallFontPointSize
            text: _method === 0 ? qsTr("Butuh gripper (GRIP_ENABLE) dan firmware yang mendukung NAV_PAYLOAD_PLACE. Drone turun pelan sampai mendeteksi menyentuh tanah, gripper membuka, lalu naik lagi.")
                : (_method === 1 ? qsTr("Butuh winch (WINCH_TYPE) dan gripper. Drone hover, tali diulur, gripper membuka, tali digulung kembali.")
                                 : qsTr("Butuh gripper. Drone hover di tinggi lepas lalu gripper membuka."))
        }

        // ------------------------------------------------------------- summary
        Heading {
            Layout.fillWidth: true
            text:             qsTr("Ringkasan")
        }

        QGCLabel {
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            visible:          !_valid
            color:            qgcPal.warningText
            text:             missionItem.planError
        }

        QGCLabel {
            Layout.fillWidth: true
            wrapMode:         Text.WordWrap
            visible:          _valid && missionItem.planWarning !== ""
            color:            IteragriTheme.amberDark
            text:             missionItem.planWarning
        }

        GridLayout {
            Layout.fillWidth: true
            columns:          2
            columnSpacing:    _margin * 2
            rowSpacing:       _margin / 2
            visible:          _valid

            QGCLabel { text: qsTr("Urutan") }
            QGCLabel { Layout.fillWidth: true; text: missionItem.summaryText; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignRight }

            QGCLabel { text: qsTr("Waktu hover") }
            QGCLabel { Layout.alignment: Qt.AlignRight; text: _formatTime(missionItem.hoverTimeSec) }

            QGCLabel { text: qsTr("Item misi") }
            QGCLabel { Layout.alignment: Qt.AlignRight; text: missionItem.missionItemCount }
        }
    }
}
