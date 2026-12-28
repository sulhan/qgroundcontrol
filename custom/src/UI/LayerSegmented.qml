import QtQuick

import QGroundControl
import QGroundControl.Controls

/// Plan view edit layer switch (Misi / Geofence / Rally) in the Penyemprotan menu.
/// model: PlanEditLayers.layerInfos ({ layer, nodeType, name, icon }).
Rectangle {
    id:             control
    implicitWidth:  layerRow.implicitWidth + 4
    implicitHeight: _btnHeight + 4
    radius:         ScreenTools.defaultBorderRadius * 2
    color:          Qt.rgba(qgcPal.windowShade.r, qgcPal.windowShade.g, qgcPal.windowShade.b, 0.9)

    property var model:        []
    property int editingLayer: -1

    signal layerChosen(var nodeType)

    property real _btnHeight: Math.max(ScreenTools.defaultFontPixelHeight * 2, ScreenTools.minTouchPixels * 0.8)

    QGCPalette { id: qgcPal; colorGroupEnabled: true }

    function _label(info) {
        // PlanEditLayers names are English; show the Indonesian words used in this app
        switch (info.name) {
        case "Mission":     return qsTr("Misi")
        case "Fence":
        case "GeoFence":
        case "Geo-Fence":   return qsTr("Geofence")
        case "Rally":
        case "Rally Points": return qsTr("Rally")
        }
        return info.name
    }

    Row {
        id:               layerRow
        anchors.centerIn: parent
        spacing:          2

        Repeater {
            model: control.model

            Rectangle {
                required property var modelData

                width:  layerContent.implicitWidth + ScreenTools.defaultFontPixelWidth * 2
                height: control._btnHeight
                radius: ScreenTools.defaultBorderRadius * 1.6
                color:  _selected ? qgcPal.button : "transparent"
                border.color: _selected ? IteragriTheme.primary : "transparent"
                border.width: _selected ? 1 : 0

                property bool _selected: modelData.layer === control.editingLayer

                Row {
                    id:               layerContent
                    anchors.centerIn: parent
                    spacing:          ScreenTools.defaultFontPixelWidth * 0.5

                    QGCColoredImage {
                        anchors.verticalCenter: parent.verticalCenter
                        width:                  ScreenTools.defaultFontPixelHeight
                        height:                 width
                        source:                 modelData.icon
                        color:                  qgcPal.text
                    }
                    QGCLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text:                   control._label(modelData)
                        font.bold:              parent.parent._selected
                    }
                }

                QGCMouseArea {
                    anchors.fill: parent
                    onClicked:    control.layerChosen(modelData.nodeType)
                }
            }
        }
    }
}
