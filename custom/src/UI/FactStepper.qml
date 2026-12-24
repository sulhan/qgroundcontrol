import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

/// Label + [ − ] value [ + ] for a numeric Fact. The value is a normal QGC FactTextField
/// (typing, validation and units work as everywhere in QGC); the buttons step by the
/// fact increment and stay within min/max.
RowLayout {
    id:      control
    spacing: ScreenTools.defaultFontPixelWidth

    property var    fact:       null
    property string label:      fact ? fact.shortDescription : ""
    property real   fieldWidth: ScreenTools.defaultFontPixelWidth * 16.5     // value + unit, not cut

    property real _btnSize: Math.max(ScreenTools.defaultFontPixelHeight * 2, ScreenTools.minTouchPixels * 0.85)
    property real _step: {
        if (!fact) {
            return 1
        }
        var inc = Number(fact.increment)
        if (isFinite(inc) && inc > 0) {
            return inc
        }
        return Math.pow(10, -Math.max(0, fact.decimalPlaces))
    }

    QGCPalette { id: qgcPal; colorGroupEnabled: control.enabled }

    function _stepBy(direction) {
        if (!fact) {
            return
        }
        var current = Number(fact.value)
        if (!isFinite(current)) {
            current = 0
        }
        // Snap to the step grid so 4.97 + 0.5 becomes 5.5, not 5.47
        var next = Math.round((current + direction * _step) / _step) * _step
        var minV = Number(fact.min)
        var maxV = Number(fact.max)
        if (isFinite(minV)) {
            next = Math.max(minV, next)
        }
        if (isFinite(maxV)) {
            next = Math.min(maxV, next)
        }
        var places = Math.max(0, fact.decimalPlaces)
        fact.value = Number(next.toFixed(places))
    }

    QGCLabel {
        Layout.fillWidth: true
        text:             control.label
        elide:            Text.ElideRight
    }

    Rectangle {
        Layout.preferredHeight: control._btnSize
        Layout.preferredWidth:  stepRow.implicitWidth + 2
        radius:                 ScreenTools.defaultBorderRadius * 2
        color:                  qgcPal.button
        border.color:           qgcPal.windowShadeDark
        border.width:           1

        Row {
            id:               stepRow
            anchors.centerIn: parent

            Rectangle {
                width:  control._btnSize
                height: control._btnSize - 2
                radius: ScreenTools.defaultBorderRadius * 2
                color:  minusArea.pressed ? qgcPal.buttonHighlight : qgcPal.windowShade

                QGCColoredImage {
                    anchors.centerIn: parent
                    width:            parent.height * 0.45
                    height:           width
                    source:           "/iteragri/icons/minus.svg"
                    color:            minusArea.pressed ? qgcPal.buttonHighlightText : qgcPal.text
                }
                QGCMouseArea {
                    id:           minusArea
                    anchors.fill: parent
                    onClicked:    control._stepBy(-1)
                    onPressAndHold: repeatTimer.startRepeat(-1)
                    onReleased:   repeatTimer.stop()
                    onCanceled:   repeatTimer.stop()
                }
            }

            FactTextField {
                width:          control.fieldWidth
                height:         control._btnSize - 2
                fact:           control.fact
                showUnits:      true
                horizontalAlignment: TextInput.AlignHCenter
                font.bold:      true
            }

            Rectangle {
                width:  control._btnSize
                height: control._btnSize - 2
                radius: ScreenTools.defaultBorderRadius * 2
                color:  plusArea.pressed ? qgcPal.buttonHighlight : qgcPal.windowShade

                QGCColoredImage {
                    anchors.centerIn: parent
                    width:            parent.height * 0.45
                    height:           width
                    source:           "/iteragri/icons/plus.svg"
                    color:            plusArea.pressed ? qgcPal.buttonHighlightText : qgcPal.text
                }
                QGCMouseArea {
                    id:           plusArea
                    anchors.fill: parent
                    onClicked:    control._stepBy(1)
                    onPressAndHold: repeatTimer.startRepeat(1)
                    onReleased:   repeatTimer.stop()
                    onCanceled:   repeatTimer.stop()
                }
            }
        }
    }

    Timer {
        id:       repeatTimer
        interval: 120
        repeat:   true
        property int direction: 1
        function startRepeat(dir) {
            direction = dir
            start()
        }
        onTriggered: control._stepBy(direction)
    }
}
