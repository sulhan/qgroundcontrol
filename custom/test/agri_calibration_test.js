// node test/agri_calibration_test.js  -  tests src/FlyView/AgriCalibration.js (QML .pragma library)
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const src = fs.readFileSync(path.join(__dirname, "..", "src", "FlyView", "AgriCalibration.js"), "utf8")
const ctx = {}
vm.createContext(ctx)
vm.runInContext(src.replace(".pragma library", ""), ctx)
const C = ctx

let failed = 0, passed = 0
function check(cond, msg) {
    if (cond) { passed++ } else { failed++; console.log("FAIL " + msg) }
}
const near = (a, b, e) => Math.abs(a - b) <= (e === undefined ? 1e-9 : e)

// stats
let s = C.stats([1, 2, 3, NaN, -1, "x", Infinity], true)
check(s.n === 3 && near(s.mean, 2) && near(s.std, Math.sqrt(2 / 3)) && s.min === 1 && s.max === 3, "stats skips invalid and negative (-1 = no reading)")
s = C.stats([-0.5, 0.5], false)
check(s.n === 2 && near(s.mean, 0), "stats keeps negatives when asked")
s = C.stats([], true)
check(s.n === 0 && isNaN(s.mean), "stats of nothing")

// ground clearance
let g = C.groundClearance(0.32, false)
check(g.ok && g.value === 32 && !g.clamped, "GNDCLEAR 0.32 m -> 32 cm")
g = C.groundClearance(0.32, true)
check(g.ok && near(g.value, 0.32), "GNDCLR 0.32 m (4.7)")
g = C.groundClearance(0.02, false)
check(g.ok && g.value === 5 && g.clamped, "below 5 cm clamped to 5")
g = C.groundClearance(1.5, false)
check(g.value === 127 && g.clamped, "above 127 cm clamped")
check(!C.groundClearance(NaN, false).ok && !C.groundClearance(0, false).ok, "no height -> not ok")

// distance check
let d = C.distanceCheck(2.04, 2.0, 0.10, 0.03)
check(d.ok && near(d.error, 0.04) && near(d.errorPct, 2) && near(d.tol, 0.10), "2.04 vs 2.00 m within 0.10 m")
d = C.distanceCheck(5.4, 5.0, 0.30, 0.05)
check(!d.ok && near(d.tol, 0.30), "5.4 vs 5.0 m outside 0.30 m")
d = C.distanceCheck(21.0, 20.0, 0.30, 0.05)
check(d.ok && near(d.tol, 1.0), "relative tolerance at 20 m = 1 m")
check(!C.distanceCheck(NaN, 2, 0.1, 0.03).ok, "no reading -> not ok")

// false alarms
let f = C.falseAlarms([-1, -1, 12, 4.5, 30, 5.9], 6)
check(f.count === 2 && near(f.nearest, 4.5), "two readings under 6 m, nearest 4.5")
f = C.falseAlarms([-1, -1], 6)
check(f.count === 0 && isNaN(f.nearest), "nothing seen")

// flow scale
let q = C.flowScale(0.170, 0.950, 1000)
check(q.ok && near(q.factor, 1000 / 950) && near(q.mlPerPulse, 0.170 * 1000 / 950) && near(q.pulsesPerL, 1000 / (0.170 * 1000 / 950)) && near(q.errorPct, -5), "950 mL counted, 1000 mL in jug -> factor 1.0526")
check(!q.large, "5 % is not a large change")
q = C.flowScale(0.170, 0.010, 1000)
check(!q.ok && q.reason === "noPulses", "under 20 mL counted -> no pulses")
q = C.flowScale(0, 1, 1000)
check(!q.ok && q.reason === "mlPerPulse", "AMP_PERVLT 0 -> set the datasheet value first")
q = C.flowScale(0.17, 1, 20)
check(!q.ok && q.reason === "jug", "jug volume too small")
q = C.flowScale(1.0, 0.4, 1000)
check(q.ok && q.large && near(q.factor, 2.5), "factor 2.5: accepted but flagged large")
q = C.flowScale(1.0, 0.1, 1000)
check(!q.ok && q.reason === "range", "factor 10 refused")
check(near(C.mlPerPulseFromK(5880), 0.170068, 1e-6) && isNaN(C.mlPerPulseFromK(0)), "datasheet K 5880 -> 0.170 mL/pulse")
check(near(C.flowLpm(1000, 30), 2.0) && isNaN(C.flowLpm(1000, 0)), "1 L in 30 s = 2 L/min")

// float
let fl = C.floatCalibration(0.04, 2.48, true)
check(fl.ok && near(fl.threshold, 1.26) && !fl.invert, "analog dry 0.04 / wet 2.48 -> threshold 1.26, normal")
fl = C.floatCalibration(2.5, 0.05, true)
check(fl.ok && fl.invert && near(fl.threshold, 1.275), "analog reversed sensor -> invert")
fl = C.floatCalibration(1.20, 1.35, true)
check(!fl.ok && fl.reason === "same", "readings too close -> not ok")
fl = C.floatCalibration(1, 0, false)
check(fl.ok && fl.invert && fl.threshold === 0.5, "GPIO high when dry -> invert")
check(!C.floatCalibration(NaN, 1, false).ok, "missing step")
check(C.floatWet(2.4, 1.26, false, true) && !C.floatWet(0.1, 1.26, false, true) && C.floatWet(0.1, 1.26, true, true), "floatWet follows the FC rule")
check(C.floatWet(1, 0.5, false, false) && !C.floatWet(1, 0.5, true, false), "floatWet on GPIO levels")
check(C.fmt(1.256, 2) === "1,26" && C.fmt(NaN, 1) === "-", "decimal comma")

console.log(failed ? `${failed} FAILED, ${passed} passed` : `ALL PASSED (${passed})`)
process.exit(failed ? 1 : 0)
