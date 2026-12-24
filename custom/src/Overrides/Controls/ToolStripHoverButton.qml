// ITERAGRI override of QGroundControl src/QmlControls/ToolStripHoverButton.qml (base: Stable_V5.1 8229b89).
// Same behaviour (actions, drop panels, checked state); new look (DJI-like): dark semi-transparent
// round button with a white icon and a small dark label pill underneath. Changes are marked "ITERAGRI:".

import QtQuick
import QtQuick.Controls

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI   // ITERAGRI

Button {
    id:             control
    objectName:     toolStripAction ? toolStripAction.objectName : ""
    implicitWidth:  _diameter                                                       // ITERAGRI
    implicitHeight: _diameter + (_showLabel ? labelBack.height + _labelGap : 0)       // ITERAGRI
    hoverEnabled:   !ScreenTools.isMobile
    enabled:        toolStripAction ? toolStripAction.enabled : true
    visible:        toolStripAction ? toolStripAction.visible : true
    imageSource:    (toolStripAction && modelData) ? (toolStripAction.showAlternateIcon ? modelData.alternateIconSource : modelData.iconSource) : ""
    text:           toolStripAction ? toolStripAction.text : ""
    checked:        toolStripAction ? toolStripAction.checked : false
    checkable:      toolStripAction ? (toolStripAction.dropPanelComponent || (modelData && modelData.checkable)) : false
    padding:        0
    opacity:        enabled ? 1.0 : 0.45   // ITERAGRI

    property var    toolStripAction:    undefined
    property var    dropPanel:          undefined
    property real   radius:             0                   // ITERAGRI: kept for API compatibility (unused)
    property alias  fontPointSize:      innerText.font.pointSize
    property alias  imageSource:        innerImage.source
    property alias  contentWidth:       innerText.contentWidth

    property bool forceImageScale11: false
    property real imageScale:        forceImageScale11 && (text == "") ? 0.62 : 0.5
    property real contentMargins:    0

    // ITERAGRI: round button geometry
    property real _diameter:  Math.max(ScreenTools.minTouchPixels, ScreenTools.defaultFontPixelHeight * 2.8)
    property real _labelGap:  ScreenTools.defaultFontPixelHeight * 0.2
    property bool _active:    checked || pressed
    property bool _showLabel: text !== "" && (innerImage.visible || innerImageColorful.visible)

    // ITERAGRI: white content on the dark button
    property color _currentContentColor:          IteragriTheme.mapButtonText
    property color _currentContentColorSecondary: _active ? IteragriTheme.navy : IteragriTheme.brand

    signal dropped(int index)

    onCheckedChanged: { if (toolStripAction) toolStripAction.checked = checked }

    onClicked: {
        if (mainWindow.allowViewSwitch()) {
            dropPanel.hide()
            if (!toolStripAction.dropPanelComponent) {
                toolStripAction.triggered(this)
            } else if (checked) {
                var panelEdgeTopPoint = mapToItem(_root, width, 0)
                dropPanel.show(panelEdgeTopPoint, toolStripAction.dropPanelComponent, this)
                checked = true
                control.dropped(index)
            }
        } else if (checkable) {
            checked = !checked
        }
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: control.enabled }

    // ITERAGRI: content = circle with icon + label pill underneath
    contentItem: Item {
        id:             contentLayoutItem
        implicitWidth:  control._diameter
        implicitHeight: control.implicitHeight

        Rectangle {
            id:                       circle
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top:              parent.top
            width:                    control._diameter
            height:                   width
            radius:                   width / 2
            // ITERAGRI: dark semi-transparent (DJI style); checked = brand blue
            color:                    control.checked ? IteragriTheme.mapButtonChecked
                                                      : ((control.pressed || (control.enabled && control.hovered)) ? IteragriTheme.mapButtonPressed
                                                                                                                  : IteragriTheme.mapButton)
            border.color:             control.checked ? IteragriTheme.brand : IteragriTheme.mapButtonBorder
            border.width:             1

            Image {
                id:                         innerImageColorful
                anchors.centerIn:           parent
                height:                     parent.height * control.imageScale
                width:                      height
                smooth:                     true
                mipmap:                     true
                fillMode:                   Image.PreserveAspectFit
                antialiasing:               true
                sourceSize.height:          height
                sourceSize.width:           width
                source:                     control.imageSource
                visible:                    source != "" && !!modelData && modelData.fullColorIcon
            }

            QGCColoredImage {
                id:                         innerImage
                anchors.centerIn:           parent
                height:                     parent.height * control.imageScale
                width:                      height
                smooth:                     true
                mipmap:                     true
                color:                      control._currentContentColor
                fillMode:                   Image.PreserveAspectFit
                antialiasing:               true
                sourceSize.height:          height
                sourceSize.width:           width
                visible:                    source != "" && !(modelData && modelData.fullColorIcon)

                QGCColoredImage {
                    id:                         innerImageSecondColor
                    source:                     modelData ? modelData.alternateIconSource : ""
                    anchors.fill:               parent
                    smooth:                     true
                    mipmap:                     true
                    color:                      control._currentContentColorSecondary
                    fillMode:                   Image.PreserveAspectFit
                    antialiasing:               true
                    sourceSize.height:          height
                    sourceSize.width:           width
                    visible:                    source != "" && !!modelData && modelData.biColorIcon
                }
            }

            // Text-only actions (no icon) show the text inside the circle
            QGCLabel {
                anchors.centerIn:       parent
                width:                  parent.width - 4
                text:                   control.text
                horizontalAlignment:    Text.AlignHCenter
                font.bold:              true
                font.pointSize:         ScreenTools.smallFontPointSize
                color:                  control._currentContentColor
                elide:                  Text.ElideRight
                visible:                !innerImage.visible && !innerImageColorful.visible
            }
        }

        Rectangle {
            id:                       labelBack
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top:              circle.bottom
            anchors.topMargin:        control._labelGap
            width:                    Math.min(parent.width, innerText.implicitWidth + ScreenTools.defaultFontPixelWidth)
            height:                   innerText.height + 2
            radius:                   ScreenTools.defaultBorderRadius
            color:                    IteragriTheme.mapButton      // ITERAGRI: dark pill
            visible:                  control._showLabel

            QGCLabel {
                id:                     innerText
                anchors.centerIn:       parent
                width:                  Math.min(implicitWidth, contentLayoutItem.width - ScreenTools.defaultFontPixelWidth * 0.5)
                text:                   control.text
                color:                  IteragriTheme.mapButtonText   // ITERAGRI
                font.pointSize:         ScreenTools.smallFontPointSize
                horizontalAlignment:    Text.AlignHCenter
                wrapMode:               Text.WordWrap
                maximumLineCount:       2
                elide:                  Text.ElideRight
                lineHeight:             0.9
            }
        }
    }

    background: Item { }   // ITERAGRI: the circle above is the background
}
