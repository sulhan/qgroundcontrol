.pragma library

// Calibration math for Aircraft > Kalibrasi (AgriCalibrationPage.qml). Pure functions, no QML:
// tested with node (test/agri_calibration_test.js).

/// Statistics of the valid samples (finite numbers; with nonNegative also >= 0).
/// Returns { n, mean, std, min, max } (mean etc. NaN when n = 0).
function stats(samples, nonNegative) {
    var xs = []
    for (var i = 0; i < samples.length; i++) {
        var v = samples[i]
        if (typeof v === "number" && isFinite(v) && (!nonNegative || v >= 0)) {
            xs.push(v)
        }
    }
    var n = xs.length
    if (n === 0) {
        return { n: 0, mean: NaN, std: NaN, min: NaN, max: NaN }
    }
    var sum = 0, lo = xs[0], hi = xs[0]
    for (var j = 0; j < n; j++) {
        sum += xs[j]
        lo = Math.min(lo, xs[j])
        hi = Math.max(hi, xs[j])
    }
    var mean = sum / n
    var sq = 0
    for (var k = 0; k < n; k++) {
        sq += (xs[k] - mean) * (xs[k] - mean)
    }
    return { n: n, mean: mean, std: Math.sqrt(sq / n), min: lo, max: hi }
}

/// Downward radar on the ground: value for the ground clearance parameter.
/// metres = true for RNGFNDn_GNDCLR (ArduPilot 4.7, m), false for RNGFNDn_GNDCLEAR (cm, 5..127).
/// Returns { value, clamped, ok }.
function groundClearance(heightM, metres) {
    if (!(isFinite(heightM) && heightM > 0)) {
        return { value: NaN, clamped: false, ok: false }
    }
    var cm = Math.round(heightM * 100)
    var bounded = Math.min(127, Math.max(5, cm))
    return {
        value:   metres ? bounded / 100 : bounded,
        clamped: bounded !== cm,
        ok:      true
    }
}

/// Distance check against a tape-measured target.
/// Tolerance = max(tolAbsM, tolRel x actual). Returns { error, errorPct, tol, ok }.
function distanceCheck(measuredM, actualM, tolAbsM, tolRel) {
    if (!(isFinite(measuredM) && isFinite(actualM) && actualM > 0)) {
        return { error: NaN, errorPct: NaN, tol: NaN, ok: false }
    }
    var tol = Math.max(tolAbsM, tolRel * actualM)
    var err = measuredM - actualM
    return { error: err, errorPct: 100 * err / actualM, tol: tol, ok: Math.abs(err) <= tol }
}

/// Forward radar with nothing in front: readings closer than the stop distance are false alarms.
/// Returns { count, nearest } (nearest NaN when the radar saw nothing at all).
function falseAlarms(samples, stopM) {
    var count = 0, nearest = NaN
    for (var i = 0; i < samples.length; i++) {
        var v = samples[i]
        if (typeof v === "number" && isFinite(v) && v >= 0) {
            if (!(nearest <= v)) {
                nearest = v
            }
            if (v < stopM) {
                count++
            }
        }
    }
    return { count: count, nearest: nearest }
}

/// Flow sensor: new millilitres per pulse (BATTn_AMP_PERVLT) from a pump test into a measuring jug.
/// countedL = volume the FC counted (AG_VOL difference), actualMl = volume in the jug.
/// Returns { ok, reason, factor, mlPerPulse, pulsesPerL, errorPct, large }.
function flowScale(oldMlPerPulse, countedL, actualMl) {
    var r = { ok: false, reason: "", factor: NaN, mlPerPulse: NaN, pulsesPerL: NaN, errorPct: NaN, large: false }
    if (!(isFinite(oldMlPerPulse) && oldMlPerPulse > 0)) {
        r.reason = "mlPerPulse"
        return r
    }
    if (!(isFinite(countedL) && countedL * 1000 >= 20)) {
        r.reason = "noPulses"
        return r
    }
    if (!(isFinite(actualMl) && actualMl >= 50)) {
        r.reason = "jug"
        return r
    }
    var counted = countedL * 1000
    r.factor     = actualMl / counted
    r.errorPct   = 100 * (counted - actualMl) / actualMl
    r.mlPerPulse = oldMlPerPulse * r.factor
    r.pulsesPerL = 1000 / r.mlPerPulse
    r.large      = Math.abs(r.factor - 1) > 0.5
    if (r.factor < 0.2 || r.factor > 5) {
        r.reason = "range"
        return r
    }
    r.ok = true
    return r
}

/// Millilitres per pulse from the datasheet pulses per litre (K factor)
function mlPerPulseFromK(pulsesPerL) {
    return (isFinite(pulsesPerL) && pulsesPerL > 0) ? 1000 / pulsesPerL : NaN
}

/// Flow in L/min from a measured volume over a pump run
function flowLpm(volumeMl, seconds) {
    return (isFinite(volumeMl) && isFinite(seconds) && seconds > 0) ? (volumeMl / 1000) / (seconds / 60) : NaN
}

/// Float sensor from a dry and a wet reading. analog = true: voltages (AGR_FLT_ADC), threshold in
/// the middle; false: GPIO levels 0 / 1, only the direction matters.
/// Returns { ok, reason, threshold, invert, separation }.
function floatCalibration(dryMean, wetMean, analog) {
    var r = { ok: false, reason: "", threshold: NaN, invert: false, separation: NaN }
    if (!(isFinite(dryMean) && isFinite(wetMean))) {
        r.reason = "missing"
        return r
    }
    r.separation = Math.abs(wetMean - dryMean)
    r.invert     = wetMean < dryMean
    if (r.separation < (analog ? 0.3 : 0.5)) {
        r.reason = "same"
        return r
    }
    r.threshold = analog ? (dryMean + wetMean) / 2 : 0.5
    r.ok = true
    return r
}

/// Liquid present for a reading, with the threshold and direction (as the FC script decides)
function floatWet(raw, threshold, invert, analog) {
    var wet = analog ? raw > threshold : raw > 0.5
    return invert ? !wet : wet
}

/// Number formatting with a decimal comma (Indonesian)
function fmt(v, decimals) {
    if (!(typeof v === "number" && isFinite(v))) {
        return "-"
    }
    return v.toFixed(decimals).replace(".", ",")
}
