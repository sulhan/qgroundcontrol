import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// "Ukur N detik" button with a progress bar for an AgriCalSampler.
RowLayout {
    id:      measure
    spacing: ScreenTools.defaultFontPixelWidth

    property var    sampler
    property string text:       qsTr("Ukur %1 detik").arg(Math.round(sampler ? sampler.durationMs / 1000 : 0))
    property bool   allowed:    true

    QGCButton {
        text:       measure.sampler && measure.sampler.running ? qsTr("Batal") : measure.text
        primary:    true
        enabled:    measure.allowed || (measure.sampler && measure.sampler.running)
        onClicked:  measure.sampler.running ? measure.sampler.cancel() : measure.sampler.start()
    }
    Rectangle {
        Layout.fillWidth:       true
        Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 0.5
        radius:                 height / 2
        color:                  IteragriTheme.border
        visible:                measure.sampler && (measure.sampler.running || measure.sampler.progress > 0)

        Rectangle {
            width:  parent.width * (measure.sampler ? measure.sampler.progress : 0)
            height: parent.height
            radius: height / 2
            color:  IteragriTheme.primary
        }
    }
}
