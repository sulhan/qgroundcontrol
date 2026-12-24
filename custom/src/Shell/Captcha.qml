import QtQuick

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Simple image captcha (random code drawn with rotated letters and noise lines).
/// Validation is skipped for now (no login backend yet); `code` is there for the backend later.
Rectangle {
    id:             control
    implicitWidth:  ScreenTools.defaultFontPixelWidth * 15
    implicitHeight: ScreenTools.defaultFontPixelHeight * 2.6
    radius:         height * 0.2
    color:          "#e3f3fb"
    border.width:   1
    border.color:   IteragriTheme.border
    clip:           true

    property string code: ""

    function regenerate() {
        const chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   // no 0/O, 1/I
        let c = ""
        for (let i = 0; i < 5; i++) {
            c += chars.charAt(Math.floor(Math.random() * chars.length))
        }
        code = c
        canvas.requestPaint()
    }

    Component.onCompleted: regenerate()

    Canvas {
        id:             canvas
        anchors.fill:   parent

        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const w = width, h = height
            // noise lines
            for (let i = 0; i < 6; i++) {
                ctx.strokeStyle = Qt.rgba(0.08 + Math.random() * 0.3, 0.3 + Math.random() * 0.3, 0.5 + Math.random() * 0.3, 0.45)
                ctx.lineWidth = 1 + Math.random()
                ctx.beginPath()
                ctx.moveTo(Math.random() * w, Math.random() * h)
                ctx.lineTo(Math.random() * w, Math.random() * h)
                ctx.stroke()
            }
            // letters
            const n = control.code.length
            const step = w / (n + 1)
            ctx.font = "bold " + Math.round(h * 0.55) + "px sans-serif"
            ctx.textAlign = "center"
            ctx.textBaseline = "middle"
            for (let i = 0; i < n; i++) {
                ctx.save()
                ctx.translate(step * (i + 1), h / 2 + (Math.random() - 0.5) * h * 0.2)
                ctx.rotate((Math.random() - 0.5) * 0.6)
                ctx.fillStyle = (i % 2 === 0) ? "#0d3b53" : "#1679a8"
                ctx.fillText(control.code.charAt(i), 0, 0)
                ctx.restore()
            }
        }
    }
}
