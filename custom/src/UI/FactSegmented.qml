import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

/// Segmented buttons for an enum Fact (e.g. altitude reference, delivery method).
ColumnLayout {
    id:      control
    spacing: ScreenTools.defaultFontPixelHeight * 0.2

    property var    fact:  null
    property string label: fact ? fact.shortDescription : ""
    /// false: a click only emits selected(index); the owner changes the Fact (e.g. with side effects)
    property bool   setsFact: true

    signal selected(int index)

    property real _btnHeight: Math.max(ScreenTools.defaultFontPixelHeight * 2, ScreenTools.minTouchPixels * 0.85)

    QGCPalette { id: qgcPal; colorGroupEnabled: control.enabled }

    QGCLabel {
        text:    control.label
        visible: text !== ""
        opacity: 0.85
    }

    Rectangle {
        Layout.fillWidth:       true
        Layout.preferredHeight: control._btnHeight + 4
        radius:                 ScreenTools.defaultBorderRadius * 2
        color:                  qgcPal.windowShade

        Row {
            id:               segRow
            anchors.fill:     parent
            anchors.margins:  2
            spacing:          2

            Repeater {
                model: control.fact ? control.fact.enumStrings : []

                Rectangle {
                    required property var modelData
                    required property int index

                    width:  (segRow.width - segRow.spacing * (Math.max(1, control.fact.enumStrings.length) - 1)) / Math.max(1, control.fact.enumStrings.length)
                    height: segRow.height
                    radius: ScreenTools.defaultBorderRadius * 1.6
                    color:  _selected ? qgcPal.button : "transparent"
                    border.color: _selected ? IteragriTheme.primary : "transparent"
                    border.width: _selected ? 1 : 0

                    property bool _selected: control.fact && control.fact.enumIndex === index

                    QGCLabel {
                        anchors.fill:        parent
                        anchors.margins:     2
                        text:                modelData
                        wrapMode:            Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment:   Text.AlignVCenter
                        font.bold:           parent._selected
                        font.pointSize:      ScreenTools.smallFontPointSize
                        maximumLineCount:    2
                        elide:               Text.ElideRight
                    }

                    QGCMouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (control.setsFact) {
                                control.fact.enumIndex = index
                            }
                            control.selected(index)
                        }
                    }
                }
            }
        }
    }
}
