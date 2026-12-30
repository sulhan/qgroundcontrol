import QtQuick

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Row of choices, one selected. model: [{ value, text, icon (optional) }]. Wraps on narrow panels.
Flow {
    id:      control
    spacing: ScreenTools.defaultFontPixelWidth * 0.5

    property var  model:     []
    property var  current:   null
    property int  columns:   Math.max(1, model.length)    ///< choices per line

    signal picked(var value)

    Repeater {
        model: control.model

        Rectangle {
            id:         choice
            required property var modelData
            property bool _sel: modelData.value === control.current
            property bool _on:  modelData.enabled === undefined || modelData.enabled

            width:          (control.width - control.spacing * (control.columns - 1)) / control.columns - 0.01
            height:         Math.max(ScreenTools.minTouchPixels, content.implicitHeight + ScreenTools.defaultFontPixelHeight * 0.7)
            radius:         ScreenTools.defaultFontPixelHeight * 0.4
            color:          _sel ? IteragriTheme.primary : (area.pressed ? IteragriTheme.border : IteragriTheme.card)
            border.width:   1
            border.color:   _sel ? IteragriTheme.primary : IteragriTheme.border
            opacity:        _on ? 1 : 0.5

            Column {
                id:                 content
                anchors.centerIn:   parent
                width:              parent.width - ScreenTools.defaultFontPixelWidth
                spacing:            2

                QGCColoredImage {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width:      ScreenTools.defaultFontPixelHeight * 1.3
                    height:     width
                    visible:    choice.modelData.icon !== undefined
                    source:     visible ? "/iteragri/icons/" + choice.modelData.icon + ".svg" : ""
                    color:      choice._sel ? "white" : IteragriTheme.primary
                }
                QGCLabel {
                    width:                  parent.width
                    horizontalAlignment:    Text.AlignHCenter
                    text:                   choice.modelData.text
                    wrapMode:               Text.WordWrap
                    font.bold:              choice._sel
                    font.pointSize:         ScreenTools.smallFontPointSize
                    color:                  choice._sel ? "white" : IteragriTheme.navy
                }
            }
            QGCMouseArea {
                id:             area
                anchors.fill:   parent
                enabled:        choice._on
                onClicked:      control.picked(choice.modelData.value)
            }
        }
    }
}
