import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Number entry of a calibration step (accepts a decimal comma): label, field, unit.
RowLayout {
    id:      entry
    spacing: ScreenTools.defaultFontPixelWidth

    property string label
    property string unit
    property real   value:      NaN
    property int    decimals:   2
    property real   fieldWidth: ScreenTools.defaultFontPixelWidth * 10
    /// true: value is bound outside (a parameter); an edit only emits edited()
    property bool   follow:     false

    signal edited(real value)

    onValueChanged:         field.text = _text(value)
    Component.onCompleted:  field.text = _text(value)

    function _text(v) {
        return isFinite(v) ? v.toFixed(decimals).replace(".", ",") : ""
    }

    QGCLabel {
        Layout.fillWidth:   true
        text:               entry.label
        color:              IteragriTheme.navy
        wrapMode:           Text.WordWrap
    }
    QGCTextField {
        id:                     field
        Layout.preferredWidth:  entry.fieldWidth
        inputMethodHints:       Qt.ImhFormattedNumbersOnly
        onEditingFinished: {
            const v = Number(String(text).replace(",", "."))
            if (text !== "" && isFinite(v)) {
                if (!entry.follow) {
                    entry.value = v
                }
                entry.edited(v)
            }
            text = entry._text(entry.value)
        }
    }
    QGCLabel {
        Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 6
        text:                   entry.unit
        color:                  IteragriTheme.textMuted
    }
}
