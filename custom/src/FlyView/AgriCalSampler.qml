import QtQuick

import "AgriCalibration.js" as Cal

/// Collects readings for a few seconds (Aircraft > Kalibrasi): read() every periodMs for
/// durationMs, then result = Cal.stats(samples) and done(result).
/// nonNegative: -1 means "no reading" (radar out of range) and is left out of the statistics;
/// samples keeps every value read.
Item {
    id: sampler
    visible: false      // takes no place in the panel's layout

    property var  read:         function() { return NaN }
    property int  durationMs:   5000
    property int  periodMs:     100
    property bool nonNegative:  true

    property bool running:      false
    property real progress:     0
    property var  samples:      []
    property var  result:       null

    signal done(var result)

    property var    _buf:   []
    property double _t0:    0

    function start() {
        _buf = []
        _t0 = Date.now()
        result = null
        samples = []
        progress = 0
        running = true
        timer.start()
    }

    function cancel() {
        timer.stop()
        running = false
        progress = 0
    }

    Timer {
        id:         timer
        interval:   sampler.periodMs
        repeat:     true
        onTriggered: {
            sampler._buf.push(sampler.read())
            const elapsed = Date.now() - sampler._t0
            sampler.progress = Math.min(1, elapsed / sampler.durationMs)
            if (elapsed >= sampler.durationMs) {
                stop()
                sampler.samples = sampler._buf
                sampler.result = Cal.stats(sampler._buf, sampler.nonNegative)
                sampler.running = false
                sampler.done(sampler.result)
            }
        }
    }
}
