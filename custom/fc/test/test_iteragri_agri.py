#!/usr/bin/env python3
"""
Off-board test of fc/scripts/iteragri_agri.lua with a mock of the ArduPilot scripting API.

    pip install lupa
    python3 fc/test/test_iteragri_agri.py

It runs the real script (and the real ArduPilot MAVLink Lua modules for COMMAND_LONG /
COMMAND_ACK) against a small simulated copter:
  1. AGR_DUMMY = 1 (demo): every AG_STATE 0..9 appears, values move, RESUME is acknowledged.
  2. AGR_DUMMY = 2 (SITL dummy): spray legs, tank empty -> RTL with breakpoint, landing,
     refill, RESUME -> arm / take off / go to breakpoint / AUTO from the breakpoint, done.
  3. Command answers (ACCEPTED / DENIED / TEMPORARILY_REJECTED) for all four actions.
  4. AGR_DUMMY = 0 with a fuel-flow battery monitor and a float switch.
  4d. v1.9: float sensor on an analog pin, forward radar as proximity, counted volume, pump test.
This checks the script logic and its use of the API; it does not replace a SITL / bench test.
"""
import os
import sys

from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from apmock import MOCK, Sim, SCRIPTS, ALL_SIMS  # noqa: E402  (shared mock)


ACCEPTED, TEMP_REJECTED, DENIED = 0, 1, 2
failures = []


def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        failures.append(msg)


# ------------------------------------------------------------------------------ 1. demo
print("1. AGR_DUMMY = 1 (demo tampilan)")
s = Sim({"AGR_DUMMY": 1})
check(s.g.BLOCKED[31010] is True, "mavlink:block_command(31010)")
check(list(s.g.MAV_INIT.values()) == [1, 10], "mavlink:init(1, 10)")
seen, tank_min, tank_max, area_max, obst_min, flow_max = set(), 99, 0, 0, 99, 0
float_values, resumed = set(), False
gnd_by_state = {}


def demo_hook(sim):
    global tank_min, tank_max, area_max, obst_min, flow_max
    nf = sim.g.NF
    if nf["AG_STATE"] is not None:
        seen.add(int(nf["AG_STATE"]))
        tank_min = min(tank_min, nf["AG_TANK"]); tank_max = max(tank_max, nf["AG_TANK"])
        flow_max = max(flow_max, nf["AG_FLOW"])
        if nf["AG_HA"] is not None:
            area_max = max(area_max, nf["AG_HA"])
        if nf["AG_OBST"] is not None and nf["AG_OBST"] >= 0:
            obst_min = min(obst_min, nf["AG_OBST"])
        if nf["AG_FLT"] is not None:
            float_values.add(int(nf["AG_FLT"]))
        if nf["AG_GND"] is not None:
            gnd_by_state.setdefault(int(nf["AG_STATE"]), []).append(nf["AG_GND"])


s.run(85, demo_hook)                        # up to READY
check(s.state() == 6, "reaches Siap lanjut (6) after ~85 s, state=%s" % s.state())
check(s.nf("AG_BKWP") >= 3, "breakpoint WP sent while waiting (%s)" % s.nf("AG_BKWP"))
check(s.command(1) == ACCEPTED, "RESUME at Siap lanjut -> ACCEPTED")
check(s.state() == 7, "state Menuju titik henti (7) after RESUME")
s.run(60, demo_hook)
check(seen == set(range(10)), "all AG_STATE 0..9 seen: %s" % sorted(seen))
check(tank_max >= 19.9 and tank_min <= 0.5, "tank drains and refills (%.1f .. %.1f L)" % (tank_min, tank_max))
check(0.5 < area_max < 3, "area grows (max %.2f ha)" % area_max)
check(all(2.5 < v < 3.5 for v in gnd_by_state.get(1, [0])), "demo radar bawah ~3 m while spraying")
check(all(0 < v < 0.3 for v in gnd_by_state.get(5, [9])), "demo radar bawah ~0.15 m when landed")
check(obst_min < 6, "obstacle approaches (min %.1f m)" % obst_min)
check(2 < flow_max < 4, "flow near AGR_FLOW_LPM (max %.2f L/min)" % flow_max)
check(float_values == {0, 1}, "float switch both 1 and 0")
check(s.nf("AG_TCAP") == 20, "AG_TCAP = AGR_TANK_L")
check(any("DATA DUMMY" in t for t in s.texts()), "dummy reminder text")
check(len(s.g.V.modes) == 0, "demo never changes the flight mode")
# PAUSE / REFILL / CLEAR in demo
s2 = Sim({"AGR_DUMMY": 1})
s2.run(10)
check(s2.state() == 1, "demo spraying after 6 s")
check(s2.command(2) == ACCEPTED and s2.state() == 2, "PAUSE -> Berhenti")
s2.run(10)
check(s2.state() == 2, "stays paused until RESUME")
check(s2.command(1) == ACCEPTED and s2.state() == 1, "RESUME from Berhenti -> Menyemprot")
check(s2.command(3) == ACCEPTED and s2.state() == 4, "RETURN_REFILL -> Kembali refill")
s2.run(1.1)
check(s2.nf("AG_BKWP") >= 3, "breakpoint saved on refill")
check(s2.command(4) == ACCEPTED, "CLEAR_BREAKPOINT -> ACCEPTED")
s2.run(1.1)
check(s2.nf("AG_BKWP") == -1, "breakpoint cleared")
check(s2.command(1) == TEMP_REJECTED, "RESUME while returning -> TEMPORARILY_REJECTED")
check(s2.command(9) == DENIED, "unknown action -> DENIED")

# ------------------------------------------------------------------------------ 2. SITL dummy
print("2. AGR_DUMMY = 2 (SITL dummy, refill + resume flight logic)")
s = Sim({"AGR_DUMMY": 2, "AGR_TANK_L": 1.5, "AGR_FLOW_LPM": 3, "AGR_REFILL_S": 5, "AGR_RES_ALT": 10})
g = s.g
# 0 home, 1 takeoff, 2 DO_SPRAYER 0, 3 WP start, 4 DO_SPRAYER 1, 5 WP end, 6 DO_SPRAYER 0,
# 7 WP start, 8 DO_SPRAYER 1, 9 WP end, 10 DO_SPRAYER 0, 11 RTL
items = [(22, 0), (216, 0), (16, 0), (216, 1), (16, 0), (216, 0), (16, 0), (216, 1), (16, 0), (216, 0), (20, 0)]
for i, (cmd, p1) in enumerate(items, start=1):
    t = s.L.table(); t["cmd"] = cmd; t["p1"] = p1
    g.M["items"][i] = t
V, M = g.V, g.M
V.armed, V.flying, V.alt, V.mode, M.state = True, True, 10, 3, 1
leg_time = {"t": 0}


def auto_hook(sim):
    # simple AUTO: 20 s per leg, 5 m/s, mission complete after item 11
    if V.mode == 3 and M.state == 1:
        V.gs = 5
        leg_time["t"] += 0.1
        if leg_time["t"] >= 20:
            leg_time["t"] = 0
            nxt = M.nav + 1
            while nxt <= 11 and items[nxt - 1][0] == 216:
                nxt += 1
            if nxt > 11:
                M.state = 2
            else:
                M.nav = nxt
        V.lng = 110.0 + M.nav * 0.001 + leg_time["t"] * 5 / 111320
    elif V.mode == 6:
        V.gs = 5


M.nav = 3                                   # flying to lane start (transit, no spray)
s.run(5, auto_hook)
check(s.nf("AG_FLOW") == 0, "no flow on a transit leg")
M.nav, leg_time["t"] = 5, 0                 # spray leg (DO_SPRAYER 1 before WP 5)
s.run(5, auto_hook)
check(s.state() == 1, "Menyemprot on the spray leg")
check(2.5 < s.nf("AG_FLOW") < 3.5, "dummy flow %.2f L/min" % s.nf("AG_FLOW"))
s.run(50, auto_hook)                        # 1.5 L at 3 L/min: leg 5 (20 s) + transit leg 7 + ~10 s of leg 9
check(6 in list(V.modes.values()), "tank empty -> set_mode(RTL)")
check(s.state() in (3, 4), "Tangki habis / Kembali refill (state %s)" % s.state())
bk = s.nf("AG_BKWP")
check(bk == 9, "breakpoint = WP of the spray leg in progress (%s)" % bk)
check(any(c["cmd"] == 216 and c["p1"] == 0 for c in g.CMDS.values()), "sprayer OFF on return")
s.run(3, auto_hook)
check(s.state() == 4, "Kembali refill")
check(s.command(1) == TEMP_REJECTED, "RESUME while returning -> TEMPORARILY_REJECTED")
V.armed, V.flying, V.alt, V.gs = False, False, 0, 0  # landed, auto disarm
s.run(1, auto_hook)
check(s.state() == 5, "Menunggu refill after landing")
check(s.command(1) == DENIED, "RESUME before refill -> DENIED (tank empty)")
s.run(6, auto_hook)
check(s.state() == 6, "Siap lanjut after AGR_REFILL_S")
check(abs(s.nf("AG_TANK") - 1.5) < 1e-6, "tank full again")
BATT = g.BATT
BATT.pct = 20
check(s.command(1) == DENIED, "RESUME with low battery -> DENIED")
BATT.pct = 80
V.prearm_fail = True
check(s.command(1) == DENIED, "RESUME with pre-arm failure -> DENIED")
V.prearm_fail = False
check(s.command(1) == ACCEPTED, "RESUME -> ACCEPTED")
check(V.mode == 4 and V.armed and V.takeoff == 10, "GUIDED, armed, start_takeoff(AGR_RES_ALT)")
check(s.state() == 7, "Menuju titik henti")
V.flying, V.alt = True, 9.5                 # climbed
s.run(0.3, auto_hook)
check(V.target is not None, "set_target_location(breakpoint) after the climb")
V.lat, V.lng = V.target["la"], V.target["lo"]   # arrived
s.run(0.3, auto_hook)
check(V.mode == 3, "AUTO after reaching the breakpoint")
check(len(M.set_current) >= 1 and M.set_current[len(M.set_current)] == bk, "mission:set_current_cmd(breakpoint WP)")
check(any(c["cmd"] == 216 and c["p1"] == 1 for c in g.CMDS.values()), "sprayer ON again (mid spray leg)")
check(s.state() == 1, "Menyemprot after resume")
s.run(1.1, auto_hook)
check(s.nf("AG_BKWP") == -1, "AG_BKWP = -1 after resume")
# PAUSE in air, RESUME from pause, mission end
check(s.command(2) == ACCEPTED and V.mode == 17 and s.state() == 2, "PAUSE -> BRAKE, Berhenti")
check(s.command(1) == ACCEPTED and V.mode == 3 and s.state() == 1, "RESUME from Berhenti -> AUTO")
M.state = 2
s.run(0.3, auto_hook)
check(s.state() == 8, "Selesai when the mission completes")
area = s.nf("AG_HA")
s.run(1.1)
check(0.01 < s.nf("AG_HA") < 0.2, "area from speed x swath (%.3f ha)" % s.nf("AG_HA"))

# ------------------------------------------------------------------------------ 2b. new plan
print("2b. New plan on the drone: breakpoint and refill state of the old plan go away")


def sitl_to_ready():
    """Fresh SITL FC flown until Siap lanjut (state 6) with a breakpoint (globals V, M for auto_hook)."""
    global V, M
    sim = Sim({"AGR_DUMMY": 2, "AGR_TANK_L": 1.5, "AGR_FLOW_LPM": 3, "AGR_REFILL_S": 5, "AGR_RES_ALT": 10})
    for i, (cmd, p1) in enumerate(items, start=1):
        t = sim.L.table(); t["cmd"] = cmd; t["p1"] = p1; t["x"] = 1000 * i; t["y"] = 500 * i
        sim.g.M["items"][i] = t
    V, M = sim.g.V, sim.g.M
    V.armed, V.flying, V.alt, V.mode, M.state = True, True, 10, 3, 1
    M.nav, leg_time["t"] = 5, 0
    sim.run(60, auto_hook)
    V.armed, V.flying, V.alt, V.gs = False, False, 0, 0
    sim.run(7, auto_hook)
    return sim


s = sitl_to_ready()
check(s.state() == 6 and s.nf("AG_BKWP") >= 1 and s.g.P["AGR_BK_IDX"] >= 1, "setup: Siap lanjut with a saved breakpoint")
n_set = len(M.set_current)
check(s.command(4) == ACCEPTED, "CLEAR_BREAKPOINT (sent after a new plan upload) -> ACCEPTED")
s.run(1.1)
check(s.state() == 0, "back to Siaga (state %s)" % s.state())
check(s.nf("AG_BKWP") == -1 and s.g.P["AGR_BK_IDX"] == -1, "breakpoint gone, also the saved AGR_BK_IDX")
check(len(M.set_current) == n_set + 1 and M.set_current[len(M.set_current)] == 0, "mission:set_current_cmd(0): next AUTO starts at the first item")
check(s.command(1) != ACCEPTED, "RESUME refused: nothing to resume")

s = sitl_to_ready()
s.run(5)
check(s.state() == 6, "same mission on the drone: still Siap lanjut after 5 s (no false alarm)")
M["items"][3]["x"] = 123456                 # another plan uploaded (from any GCS)
s.run(3.5)   # check every 2 s + AG_BKWP sent at 1 Hz
check(s.state() == 0 and s.nf("AG_BKWP") == -1 and s.g.P["AGR_BK_IDX"] == -1, "new mission detected on the ground -> Siaga, breakpoint gone")
check(M.set_current[len(M.set_current)] == 0, "new mission starts from the first item")
check(any("rencana baru" in t for t in s.texts()), "FC text says why")

s = sitl_to_ready()
V.armed, V.flying, V.alt = True, True, 5    # (in the air: the check waits for the ground)
t = s.L.table(); t["cmd"] = 16; t["p1"] = 0; t["x"] = 1; t["y"] = 2
M["items"][12] = t                          # one more item: other plan
s.run(5)
check(s.nf("AG_BKWP") >= 1, "no change while armed")
V.armed, V.flying, V.alt = False, False, 0
s.run(3.5)   # check every 2 s + AG_BKWP sent at 1 Hz
check(s.state() == 0 and s.nf("AG_BKWP") == -1, "after landing: new mission -> Siaga")

# finished plan, then a new plan
s = sitl_to_ready()
s.command(1)
V.flying, V.alt = True, 9.5
s.run(0.3, auto_hook)
V.lat, V.lng = V.target["la"], V.target["lo"]
s.run(0.3, auto_hook)
M.state = 2
s.run(0.3, auto_hook)
check(s.state() == 8, "setup: Selesai")
V.armed, V.flying, V.alt = False, False, 0
s.run(3)
check(s.state() == 8, "Selesai stays while the mission is the same")
M["items"][1]["x"] = 42
s.run(3.5)   # check every 2 s + AG_BKWP sent at 1 Hz
check(s.state() == 0, "new plan after Selesai -> Siaga (%s)" % s.state())

# ------------------------------------------------------------------------------ 2c. no-fly zones
print("2c. No-fly zones (fence polygons): return and resume keep out of them")


def sitl_zones(oa_type, present, enabled, reject_srtl=False, guid_options=0):
    """Like sitl_to_ready, with fence polygons on the FC and OA_TYPE as at boot."""
    global V, M
    sim = Sim({"AGR_DUMMY": 2, "AGR_TANK_L": 1.5, "AGR_FLOW_LPM": 3, "AGR_REFILL_S": 5, "AGR_RES_ALT": 10,
               "OA_TYPE": oa_type, "GUID_OPTIONS": guid_options})
    sim.g.FENCE.present, sim.g.FENCE.enabled = present, enabled
    if reject_srtl:
        sim.g.V.reject_modes[21] = True
    for i, (cmd, p1) in enumerate(items, start=1):
        t = sim.L.table(); t["cmd"] = cmd; t["p1"] = p1; t["x"] = 1000 * i; t["y"] = 500 * i
        sim.g.M["items"][i] = t
    V, M = sim.g.V, sim.g.M
    V.armed, V.flying, V.alt, V.mode, M.state = True, True, 10, 3, 1
    M.nav, leg_time["t"] = 5, 0
    sim.run(60, auto_hook)
    return sim


s = sitl_zones(oa_type=0, present=4, enabled=4)
modes = list(V.modes.values())
check(21 in modes and 6 not in modes, "zones, no path planner: tank empty -> SmartRTL, not straight RTL (%s)" % modes)
check(s.state() == 4, "Kembali refill under SmartRTL (state %s)" % s.state())
V.armed, V.flying, V.alt, V.gs = False, False, 0, 0
s.run(7, auto_hook)
check(s.state() == 6, "Siap lanjut")
check(s.command(1) == DENIED, "RESUME refused: GUIDED leg would ignore the zones")
check(any("OA_TYPE" in t for t in s.texts()), "FC text names OA_TYPE / restart")

s = sitl_zones(oa_type=0, present=4, enabled=4, reject_srtl=True)
modes = list(V.modes.values())
check(6 in modes, "SmartRTL refused -> RTL anyway (%s)" % modes)
check(any("SmartRTL ditolak" in t for t in s.texts()), "FC warns that RTL flies straight")

s = sitl_zones(oa_type=2, present=4, enabled=4, guid_options=8)
modes = list(V.modes.values())
check(6 in modes and 21 not in modes, "zones + Dijkstra: RTL (routes around the zones) (%s)" % modes)
V.armed, V.flying, V.alt, V.gs = False, False, 0, 0
s.run(7, auto_hook)
check(s.command(1) == ACCEPTED, "RESUME accepted with Dijkstra active")
check(int(s.g.P["GUID_OPTIONS"]) == 8 | 64, "GUID_OPTIONS bit 6 added, other bits kept (%s)" % s.g.P["GUID_OPTIONS"])
check(V.mode == 4, "GUIDED to the breakpoint")

s = sitl_zones(oa_type=2, present=4, enabled=0)
V.armed, V.flying, V.alt, V.gs = False, False, 0, 0
s.run(7, auto_hook)
check(s.command(1) == DENIED, "RESUME refused while the fence is disabled")
check(any("belum aktif" in t for t in s.texts()), "FC text: zones not active")

s = sitl_zones(oa_type=0, present=0, enabled=0)
modes = list(V.modes.values())
check(6 in modes and 21 not in modes, "no zones: plain RTL as before")

# ------------------------------------------------------------------------------ 2d. tree by tree
print("2d. Spraying tree by tree: pump runs while hovering over a tree")
tree_items = [(16, 0), (216, 1), (19, 8), (216, 0), (16, 0), (216, 1), (19, 8), (216, 0)]


def sitl_trees(speed_min):
    sim = Sim({"AGR_DUMMY": 2, "AGR_TANK_L": 10, "AGR_FLOW_LPM": 3, "SPRAY_SPEED_MIN": speed_min})
    for i, (cmd, p1) in enumerate(tree_items, start=1):
        t = sim.L.table(); t["cmd"] = cmd; t["p1"] = p1; t["x"] = 1000 * i; t["y"] = 500 * i
        sim.g.M["items"][i] = t
    sim.g.V.armed, sim.g.V.flying, sim.g.V.alt, sim.g.V.mode, sim.g.M.state = True, True, 11, 3, 1
    return sim


s = sitl_trees(100)
s.g.M.nav, s.g.V.gs = 1, 4          # flying to tree 1
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 100, "flying to a tree: SPRAY_SPEED_MIN unchanged")
s.g.M.nav, s.g.V.gs = 3, 0          # hovering over tree 1, sprayer on
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 0, "hover over a tree: SPRAY_SPEED_MIN 0 (pump keeps running)")
check(s.nf("AG_FLOW") > 0 and s.state() == 1, "SITL flow while hovering over the tree (%s L/min)" % s.nf("AG_FLOW"))
tank_before = s.nf("AG_TANK")
s.run(3)
check(s.nf("AG_TANK") < tank_before, "tank drains during the tree hover")
s.g.M.nav, s.g.V.gs = 5, 4          # on the way to tree 2
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 100, "after the hover: SPRAY_SPEED_MIN back to 100")
s.g.M.nav, s.g.V.gs = 7, 0          # hover over tree 2, then the pilot takes over
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 0, "tree 2 hover: 0 again")
s.g.V.mode = 5                      # LOITER
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 100, "mode change during the hover: restored")
s = sitl_trees(0)
s.g.M.nav, s.g.V.gs = 3, 0
s.run(1)
s.g.M.nav = 5
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 0 and not any("SPRAY_SPEED_MIN" in t for t in s.texts()), "SPRAY_SPEED_MIN already 0: left alone")
s = sitl_trees(100)
s.g.M.nav, s.g.V.gs = 7, 0
s.g.M["items"][6]["p1"] = 0         # hover with the sprayer off (tree without dose): not a spray hover
s.run(1)
check(int(s.g.P["SPRAY_SPEED_MIN"]) == 100, "hover without DO_SPRAYER 1 before it: unchanged")


# ------------------------------------------------------------------------------ 2e. radar guard
print("2e. Radar guard (Ikuti track): route lifted while the radar reads less than the minimum")


def sitl_guard(rmin, marker=True):
    sim = Sim({"AGR_DUMMY": 0})
    items = [(178, 1, 0), (217, 7300, rmin), (216, 0, 0), (16, 0, 0), (216, 1, 0), (16, 0, 0), (216, 0, 0)]
    if not marker:
        items = [it for it in items if it[0] != 217]
    for i, (cmd, p1, p2) in enumerate(items, start=1):
        t = sim.L.table(); t["cmd"] = cmd; t["p1"] = p1; t["p2"] = p2; t["x"] = 1000 * i; t["y"] = 500 * i
        sim.g.M["items"][i] = t
    sim.run(2.5)                                    # on the ground: reads the marker
    sim.g.V.armed, sim.g.V.flying, sim.g.V.alt, sim.g.V.mode, sim.g.M.state, sim.g.M.nav = True, True, 10, 3, 1, 6
    sim.g.V.gs = 5
    sim.g.RFD.has, sim.g.RFD.cm = True, 400         # 4 m above the crop
    return sim


s = sitl_guard(2.0)
check(any("radar jaga min 2.0" in t for t in s.texts()), "marker read from the mission: minimum 2.0 m")
s.run(1)
check(s.g.POS.z == 0 and s.nf("AG_ROFF") == 0, "4 m above the crop: route not lifted")
s.g.RFD.cm = 120                                    # crop rises: 1.2 m
s.run(1)
lift1 = -s.g.POS.z
check(lift1 > 0.4 and s.nf("AG_ROFF") > 0.4, "1.2 m < 2.0 m: route lifted (%.2f m, AG_ROFF %.2f)" % (lift1, s.nf("AG_ROFF")))
check(any("radar 1.2 m < 2.0 m" in t for t in s.texts()), "FC text: radar below the minimum")
s.run(1)
check(-s.g.POS.z > lift1, "still too low: lift grows (%.2f m)" % -s.g.POS.z)
s.g.RFD.cm = 250                                    # 2.5 m: between minimum and minimum + 1 m
held = -s.g.POS.z
s.run(2)
check(abs(-s.g.POS.z - held) < 1e-9, "inside the margin: lift held (%.2f m)" % -s.g.POS.z)
s.g.RFD.has = False                                 # radar reading lost
s.run(2)
check(abs(-s.g.POS.z - held) < 1e-9, "no radar reading: lift held, never lowered blindly")
s.g.RFD.has, s.g.RFD.cm = True, 600                 # room again
s.run(1)
check(0 < -s.g.POS.z < held, "6 m above the crop: lift goes down slowly (%.2f m)" % -s.g.POS.z)
s.run(14)
check(s.g.POS.z == 0 and s.nf("AG_ROFF") == 0, "back on the planned route")
s.g.RFD.cm = 30
s.run(15)
check(abs(-s.g.POS.z - 10) < 1e-6, "lift capped at 10 m (%.2f m)" % -s.g.POS.z)
s.g.V.mode = 6                                      # RTL: guard off, offset cleared
s.run(0.5)
check(s.g.POS.z == 0 and s.nf("AG_ROFF") == 0, "leaving AUTO clears the lift")
s.g.V.mode = 3
s.g.RFD.cm = 1000
s.run(0.5)

s = sitl_guard(0.0)                                 # plan with the guard switched off
s.g.RFD.cm = 50
s.run(2)
check(s.g.POS.calls == 0 and s.nf("AG_ROFF") == 0, "marker 0 m: guard off")
s = sitl_guard(2.0, marker=False)                   # plan without marker (not Ikuti track)
s.g.RFD.cm = 50
s.run(2)
check(s.g.POS.calls == 0, "no marker: guard off")
s = sitl_guard(2.0)
s.L.execute("poscontrol = nil")                     # firmware before 4.6
s.g.RFD.cm = 50
s.run(2)
check(s.nf("AG_ROFF") == 0 and any("perlu ArduPilot 4.6" in t for t in s.texts()), "old firmware: told once, no lift")
s = sitl_guard(0.0)                                 # marker arrives while the mission runs
s.L.execute("MRX[#MRX + 1] = { 1000, 7300, 3.0, 0, 0 }")
s.g.RFD.cm = 200
s.run(1)
check(-s.g.POS.z > 0.2, "marker from mission_receive in flight: minimum 3 m, lifted at 2 m (%.2f m)" % -s.g.POS.z)


def fly(sim, seconds, plan_alt, terrain, rate_up=2.5, rate_dn=1.5):
    """drone follows the asked lift like the position controller; radar = height above terrain"""
    real, peak = 0.0, 0.0
    for k in range(int(seconds * 10)):
        pa = plan_alt(k / 10) if callable(plan_alt) else plan_alt
        te = terrain(k / 10) if callable(terrain) else terrain
        cmd = -sim.g.POS.z
        real += max(-rate_dn * 0.1, min(rate_up * 0.1, cmd - real))
        alt = pa + real
        sim.g.RFD.cm = max(5, (alt - te) * 100)
        sim.run(0.1)
        peak = max(peak, alt)
    return real, peak


# takeoff in AUTO: radar near the ground reads less than the minimum, the guard must stay out
s = sitl_guard(2.0)
s.g.M.nav = 8                                       # NAV_TAKEOFF item
t = s.L.table(); t["cmd"] = 22; t["p1"] = 0; t["p2"] = 0; t["x"] = 0; t["y"] = 0
s.g.M["items"][8] = t
real, peak = fly(s, 4, lambda t: min(3.0, 1.5 * t), 0.0)
check(s.g.POS.calls == 0 and peak <= 3.0 + 1e-9, "takeoff: no lift (peak %.1f m, planned 3 m)" % peak)

# terrain under the lane 2 m higher than planned: lift settles near what is needed, no pile-up
s = sitl_guard(2.0)
real, peak = fly(s, 3, 3.0, 0.0)                    # 3 m above flat ground: nothing
check(s.g.POS.calls == 0, "3 m above the ground: no lift")
real, peak = fly(s, 8, 3.0, 2.0)                    # ground rises 2 m: radar 1 m < 2 m -> needs 1 m
check(1.0 - 1e-6 <= real <= 1.6, "ground 2 m higher: lift %.2f m (needed 1.0, drone climbs 2.5 m/s)" % real)
check(peak <= 3.0 + 1.6 + 1e-9, "no overshoot past 4.6 m (peak %.2f m)" % peak)
real, peak = fly(s, 8, 3.0, 2.0, rate_up=1.0)       # slower climb than the guard assumes
check(real <= 2.05, "drone climbs slower than WPNAV_SPEED_UP: lift bounded, at most 1 m extra (%.2f m)" % real)
real, _ = fly(s, 15, 3.0, 0.0)                      # ground back down: lift returns to 0
check(real < 0.05 and s.nf("AG_ROFF") < 0.05, "ground back down: lift back to 0 (%.2f m)" % real)

# ------------------------------------------------------------------------------ 3. obstacle action
print("3. Obstacle (rangefinder) with AGR_OBST_ACT = 1")
s = Sim({"AGR_DUMMY": 2, "AGR_OBST_ACT": 1, "AGR_OBST_M": 6})
g = s.g
for i, (cmd, p1) in enumerate(items, start=1):
    t = s.L.table(); t["cmd"] = cmd; t["p1"] = p1
    g.M["items"][i] = t
g.V.armed, g.V.flying, g.V.alt, g.V.mode, g.M.state, g.M.nav, g.V.gs = True, True, 10, 3, 1, 5, 5
s.run(2)
check(s.state() == 1, "spraying")
g.RF.has, g.RF.cm = True, 900
s.run(0.5)
check(abs(s.nf("AG_OBST") - 9) < 1e-6 and s.state() == 1, "obstacle 9 m reported, still spraying")
g.RF.cm = 450
s.run(0.5)
check(g.V.mode == 17 and s.state() == 2, "obstacle 4.5 m -> BRAKE, Berhenti")
g.RF.cm = 4000
s.run(0.5)
check(s.nf("AG_OBST") == -1, "max range -> no obstacle (-1)")
check(abs(s.nf("AG_GND") - 10) < 1.0, "no downward radar in SITL dummy: AG_GND ~ height above home (%s)" % s.nf("AG_GND"))
g.TERR.on, g.TERR.diff, g.TERR.hagl = True, 3.5, -40   # terrain 3.5 m above home; absolute hagl off (home alt mismatch)
s.run(0.5)
check(abs(s.nf("AG_GND") - 6.5) < 0.5, "SITL dummy with terrain data: height above home - terrain rise (%s)" % s.nf("AG_GND"))
g.TERR.ok = False
s.run(0.5)
check(abs(s.nf("AG_GND") - 10) < 1.0, "terrain data unhealthy: back to height above home (%s)" % s.nf("AG_GND"))
g.TERR.ok, g.TERR.diff = True, None
s.run(0.5)
check(abs(s.nf("AG_GND") - 10) < 1.0, "no terrain value at this spot: height above home (%s)" % s.nf("AG_GND"))
g.TERR.on = False
g.RFD.has, g.RFD.cm = True, 320
s.run(0.5)
check(abs(s.nf("AG_GND") - 3.2) < 1e-6, "downward radar 3.2 m -> AG_GND (forward radar separate)")
check(s.nf("AG_OBST") == -1, "forward value not mixed with the downward radar")
g.RFD.cm = 3000
s.run(0.5)
check(s.nf("AG_GND") == -1, "downward radar at max range -> -1")

# ------------------------------------------------------------------------------ 4. real sensors
print("4. AGR_DUMMY = 0 with fuel-flow monitor (BATT2) and float switch")
s = Sim({"AGR_DUMMY": 0, "AGR_FLOW_IDX": 2, "AGR_FLT_PIN": 54, "AGR_TANK_L": 10})
g = s.g
for i, (cmd, p1) in enumerate(items, start=1):
    t = s.L.table(); t["cmd"] = cmd; t["p1"] = p1
    g.M["items"][i] = t
g.V.armed, g.V.flying, g.V.alt, g.V.mode, g.M.state, g.M.nav, g.V.gs = True, True, 10, 3, 1, 5, 5
g.GPIO.pins[54] = True
g.BATT.amps[1], g.BATT.mah[1] = 180.0, 2500.0       # 180 L/h = 3 L/min, 2.5 L used
s.run(1)
check(abs(s.nf("AG_FLOW") - 3) < 1e-6, "flow from current_amps/60 (%.2f)" % s.nf("AG_FLOW"))
check(abs(s.nf("AG_TANK") - 7.5) < 1e-6, "tank = cap - consumed mL/1000 (%.2f)" % s.nf("AG_TANK"))
check(s.nf("AG_FLT") == 1 and g.GPIO.modes[54] == 0, "float switch read on GPIO 54 (input)")
g.BATT.amps[1] = 0                                  # pump on, no flow -> fault after 4 s
s.run(5)
check(s.state() == 9, "Gangguan sensor (float = liquid, flow 0)")
g.BATT.amps[1] = 180.0
s.run(0.5)
check(s.state() == 1, "back to Menyemprot when flow returns")
g.GPIO.pins[54] = False                             # float dry for 1.5 s -> empty
s.run(2)
check(6 in list(g.V.modes.values()) and s.state() in (3, 4), "float dry -> RTL")
g.V.armed, g.V.flying = False, False
s.run(2)
check(s.state() == 5, "Menunggu refill")
g.GPIO.pins[54] = True
s.run(3.5)
check(s.state() == 6 and len(g.BATT.reset) == 1 and g.BATT.reset[1] == 1, "float wet 3 s -> Siap lanjut, fuel monitor BATT2 reset")

print("4b. AGR_DUMMY = 0 with fuel-flow monitor only (no float switch)")
s = Sim({"AGR_DUMMY": 0, "AGR_FLOW_IDX": 1, "AGR_TANK_L": 10, "AGR_REFILL_S": 8})
g = s.g
for i, (cmd, p1) in enumerate(items, start=1):
    t = s.L.table(); t["cmd"] = cmd; t["p1"] = p1
    g.M["items"][i] = t
g.V.armed, g.V.flying, g.V.alt, g.V.mode, g.M.state, g.M.nav, g.V.gs = True, True, 10, 3, 1, 5, 5
g.BATT.amps[0], g.BATT.mah[0] = 180.0, 9600.0      # 9.6 of 10 L used -> 0.4 L left (below 0.5)
s.run(1.5)
check(s.state() in (3, 4) and 6 in list(g.V.modes.values()), "tank from monitor below AGR_EMPTY_L -> RTL")
g.V.armed, g.V.flying = False, False
s.run(2)
check(s.state() == 5, "Menunggu refill")
s.run(5)
check(s.state() == 5, "still waiting before AGR_REFILL_S")
s.run(3.5)
check(s.state() == 6 and len(g.BATT.reset) == 1 and g.BATT.reset[1] == 0, "Siap lanjut after AGR_REFILL_S, fuel monitor BATT1 reset")
s.run(1.1)
check(abs(s.nf("AG_TANK") - 10) < 1e-6, "tank full from the reset monitor (%.2f L)" % s.nf("AG_TANK"))

print("4c. Old firmware: no mavlink bindings, no gcs:run_command_int")
s = Sim({"AGR_DUMMY": 1})
L = lua54.LuaRuntime(unpack_returned_tuples=True)
L.execute(f'package.path = "{SCRIPTS}/modules/?.lua;" .. package.path')
L.execute(MOCK)
L.execute('mavlink = nil; gcs.run_command_int = nil; P["AGR_DUMMY"] = 2')
src = open(os.path.join(SCRIPTS, "iteragri_agri.lua"), encoding="utf-8").read()
fn, delay = L.eval("function(s) return assert(load(s, '=iteragri_agri.lua')) end")(src)()
gg = L.globals()
for k, (cmd, p1) in enumerate(items, start=1):
    t = L.table(); t["cmd"] = cmd; t["p1"] = p1
    gg.M["items"][k] = t
gg.V.armed, gg.V.flying, gg.V.alt, gg.V.mode, gg.M.state, gg.M.nav, gg.V.gs = True, True, 10, 3, 1, 5, 5
gg.P["AGR_TANK_L"] = 0.2
for _ in range(300):
    gg.T.now += 100
    fn, delay = fn()
old_texts = [t["txt"] for t in gg.TEXT.values()]
check(any("tanpa mavlink" in t for t in old_texts), "warning: firmware without mavlink bindings")
check(not any("error" in t for t in old_texts), "no Lua error without run_command_int (%s)" % [t for t in old_texts if "error" in t])
check(gg.NF["AG_STATE"] is not None and 6 in list(gg.V.modes.values()), "telemetry and refill logic still run")
check(all(len(t) <= 50 for t in old_texts), "old-firmware texts <= 50 chars")

# ------------------------------------------------------------------------------ 4d. v1.9 sensors
print("4d. v1.9: float on ADC, proximity radar, counted volume, pump test")
s = Sim({"AGR_DUMMY": 0})
g = s.g
check(g.P["AGR_FLT_ADC"] == -1 and g.P["AGR_FLT_THR"] == 1.25 and g.P["AGR_FLT_INV"] == 0 and g.P["AGR_OBST_FOV"] == 30,
      "new parameters with defaults (FLT_ADC -1, FLT_THR 1.25, FLT_INV 0, OBST_FOV 30)")
s.run(1.5)
check(g.NF["AG_FLTV"] is None, "no float input: AG_FLTV not sent")
g.P["AGR_FLT_ADC"] = 18
g.ADC[18] = 2.48                                    # 5 V sensor on the X7 ADC 6V6 input (read at half)
s.run(1)
check(s.nf("AG_FLT") == 1 and abs(s.nf("AG_FLTV") - 2.48) < 1e-6, "ADC 2.48 V > 1.25 -> liquid, AG_FLTV = 2.48")
g.ADC[18] = 0.04
s.run(1.1)
check(s.nf("AG_FLT") == 0 and abs(s.nf("AG_FLTV") - 0.04) < 1e-6, "ADC 0.04 V -> dry")
g.P["AGR_FLT_INV"] = 1
s.run(1.1)
check(s.nf("AG_FLT") == 1, "AGR_FLT_INV = 1: low voltage = liquid")
g.P["AGR_FLT_INV"], g.P["AGR_FLT_THR"] = 0, 0.02
s.run(1.1)
check(s.nf("AG_FLT") == 1, "threshold from the calibration (0.02 V) is used")
check(g.ADC_CH == 1, "one analog channel allocated over many updates (%s)" % g.ADC_CH)
g.P["AGR_FLT_ADC"], g.P["AGR_FLT_PIN"], g.P["AGR_FLT_INV"] = -1, 54, 1
g.GPIO.pins[54] = True
s.run(1.1)
check(s.nf("AG_FLT") == 0 and s.nf("AG_FLTV") == 1, "GPIO float with AGR_FLT_INV = 1: high = dry, AG_FLTV = 1")

# refill detection with the analog float
s = Sim({"AGR_DUMMY": 0, "AGR_FLT_ADC": 18, "AGR_TANK_L": 10})
g = s.g
for i, (cmd, p1) in enumerate(items, start=1):
    t = s.L.table(); t["cmd"] = cmd; t["p1"] = p1
    g.M["items"][i] = t
g.V.armed, g.V.flying, g.V.alt, g.V.mode, g.M.state, g.M.nav, g.V.gs = True, True, 10, 3, 1, 5, 5
g.ADC[18] = 2.5
s.run(1)
check(s.state() == 1, "spraying with the analog float wet")
g.ADC[18] = 0.05
s.run(2)
check(6 in list(g.V.modes.values()) and s.state() in (3, 4), "analog float dry 1.5 s -> RTL")
g.V.armed, g.V.flying = False, False
s.run(2)
check(s.state() == 5, "Menunggu refill")
g.ADC[18] = 2.5
s.run(3.5)
check(s.state() == 6, "analog float wet 3 s -> Siap lanjut (refill seen by the float, not by AGR_REFILL_S)")

# forward radar as proximity (MR72)
s = Sim({"AGR_DUMMY": 0, "AGR_OBST_ACT": 1, "AGR_OBST_M": 6})
g = s.g
for i, (cmd, p1) in enumerate(items, start=1):
    t = s.L.table(); t["cmd"] = cmd; t["p1"] = p1
    g.M["items"][i] = t
g.V.armed, g.V.flying, g.V.alt, g.V.mode, g.M.state, g.M.nav, g.V.gs = True, True, 10, 3, 1, 5, 5
s.run(1)
check(s.nf("AG_OBST") == -1, "no forward radar: AG_OBST -1")
g.PRX.status = 2
s.L.execute('PRX.obj = { {10, 8.0}, {90, 2.0}, {350, 7.5}, {180, 1.0} }')
s.run(0.5)
check(abs(s.nf("AG_OBST") - 7.5) < 1e-6 and s.state() == 1, "proximity: nearest object within +-30 deg (7.5 m at 350 deg), side/rear ignored")
g.P["AGR_OBST_FOV"] = 95
s.run(0.5)
check(abs(s.nf("AG_OBST") - 2.0) < 1e-6, "AGR_OBST_FOV 95 (max 90): object at 90 deg counts")
g.P["AGR_OBST_FOV"] = 30
s.L.execute('PRX.obj = { {200, 3.0} }')
s.run(0.5)
check(s.nf("AG_OBST") == -1, "proximity good, nothing ahead -> -1")
s.L.execute('PRX.obj = { {0, 4.0} }')
s.run(0.5)
check(g.V.mode == 17 and s.state() == 2, "proximity object 4 m ahead -> BRAKE, Berhenti")
g.RF.has, g.RF.cm = True, 1500
s.run(0.5)
check(abs(s.nf("AG_OBST") - 15) < 1e-6, "forward rangefinder has priority over proximity")
g.RF.has = False
g.PRX.status = 1
s.run(0.5)
check(s.nf("AG_OBST") == -1, "proximity without data -> -1")

# counted volume from the fuel-flow monitor
s = Sim({"AGR_DUMMY": 0, "AGR_FLOW_IDX": 2})
g = s.g
g.BATT.amps[1], g.BATT.mah[1] = 0.0, 1000.0
s.run(1.1)
check(abs(s.nf("AG_VOL")) < 1e-9, "AG_VOL starts at 0 (monitor reading at start is the baseline)")
g.BATT.mah[1] = 1500.0
s.run(1.1)
check(abs(s.nf("AG_VOL") - 0.5) < 1e-6, "monitor +500 mL -> AG_VOL 0.5 L")
g.BATT.mah[1] = 0.0                                 # refill: monitor reset
s.run(1.1)
g.BATT.mah[1] = 300.0
s.run(1.1)
check(abs(s.nf("AG_VOL") - 0.8) < 1e-6, "AG_VOL never goes down across a monitor reset (%.3f)" % s.nf("AG_VOL"))

# pump test on the real pump output
s = Sim({"AGR_DUMMY": 0, "SERVO9_MIN": 1000, "SERVO9_MAX": 2000, "SERVO9_REVERSED": 0})
g = s.g
s.run(1)
check(s.command(5, 10, 60) == DENIED and any("SERVOx_FUNCTION 22" in t for t in s.texts()), "pump test without SERVOx_FUNCTION 22 -> DENIED")
g.SRV.fn[22] = 8                                    # SERVO9 = pump
check(s.command(5, 10, 60) == ACCEPTED, "pump test 10 s at 60 % -> ACCEPTED")
s.run(2)
out = s.L.eval("SRV_out(8)")
check(out == 1600, "pump output overridden to 1600 us (60 %% of 1000..2000) (%s)" % out)
check(7 <= s.nf("AG_PUMP") <= 8.5, "AG_PUMP = seconds left (%.2f)" % s.nf("AG_PUMP"))
s.run(9)
check(s.L.eval("SRV_out(8)") is None and s.nf("AG_PUMP") == 0, "pump test ends by itself after 10 s")
check(any("uji pompa selesai (waktu habis)" in t for t in s.texts()), "end reported")
check(s.command(5, 30, 100) == ACCEPTED, "start again 30 s at 100 %")
s.run(0.5)
check(s.L.eval("SRV_out(8)") == 2000, "100 % -> SERVO9_MAX")
check(s.command(5, 0, 0) == ACCEPTED, "stop command -> ACCEPTED")
s.run(0.3)
check(s.L.eval("SRV_out(8)") is None and s.nf("AG_PUMP") == 0, "stopped by the GCS")
g.P["SERVO9_REVERSED"] = 1
check(s.command(5, 30, 60) == ACCEPTED, "reversed output accepted")
s.run(0.5)
check(s.L.eval("SRV_out(8)") == 1400, "reversed: 60 % -> 1400 us")
g.V.armed = True
s.run(0.5)
check(s.L.eval("SRV_out(8)") is None and any("(armed)" in t for t in s.texts()), "arming stops the pump test")
check(s.command(5, 10, 60) == DENIED, "pump test while armed -> DENIED")
g.V.armed = False
check(s.command(5, 500, 60) == ACCEPTED, "long test accepted")
s.run(0.3)
check(s.nf("AG_PUMP") <= 120, "test time capped at 120 s (%.1f)" % s.nf("AG_PUMP"))
check(all(len(t) <= 50 for t in s.texts()), "pump texts <= 50 chars %s" % [t for t in s.texts() if len(t) > 50])

# pump test in SITL (mode 2) without a pump output: dummy flow only
s = Sim({"AGR_DUMMY": 2, "AGR_FLOW_LPM": 3, "AGR_TANK_L": 10})
g = s.g
s.run(1.1)
vol0, tank0 = s.nf("AG_VOL"), s.nf("AG_TANK")
check(s.command(5, 20, 50) == ACCEPTED and any("SITL" in t for t in s.texts()), "SITL pump test without output -> ACCEPTED")
s.run(10)
check(1.3 < s.nf("AG_FLOW") < 1.7, "dummy flow = AGR_FLOW_LPM x 50 %% (%.2f L/min)" % s.nf("AG_FLOW"))
dv = s.nf("AG_VOL") - vol0
check(0.22 < dv < 0.28, "AG_VOL counts the dummy flow (%.3f L in ~10 s)" % dv)
check(abs((tank0 - s.nf("AG_TANK")) - dv) < 0.03, "tank drops by the same volume")
check(s.nf("AG_FLTV") == 2.5, "SITL dummy float reading 2.5 V while the tank has liquid")
s.run(12)
check(s.nf("AG_FLOW") == 0 and s.nf("AG_PUMP") == 0, "flow stops with the pump test")

s = Sim({"AGR_DUMMY": 1})
s.run(2)
check(s.command(5, 10, 60) == DENIED, "demo mode: pump test -> DENIED")

# ------------------------------------------------------------------------------ 5. robustness
print("5. AGR_ENABLE = 0 and missing MAVLink modules")
s = Sim({"AGR_ENABLE": 0})
s.run(3)
check(s.g.NF["AG_STATE"] is None, "AGR_ENABLE = 0: no telemetry")
L = lua54.LuaRuntime(unpack_returned_tuples=True)
L.execute('package.path = "/nonexistent/?.lua"')
L.execute(MOCK)
src = open(os.path.join(SCRIPTS, "iteragri_agri.lua"), encoding="utf-8").read()
fn, delay = L.eval("function(s) return assert(load(s, '=iteragri_agri.lua')) end")(src)()
for _ in range(20):
    L.globals().T.now += 100
    fn, delay = fn()
texts = [t["txt"] for t in L.globals().TEXT.values()]
check(any("modul MAVLink tidak ada" in t for t in texts), "warning when modules are missing")
check(L.globals().NF["AG_STATE"] is not None, "telemetry still sent without the modules")
all_texts = texts + [t for sim in ALL_SIMS for t in sim.texts()]
too_long = [t for t in all_texts if len(t) > 50]
check(not too_long, "all %d status texts <= 50 chars %s" % (len(all_texts), too_long))

# ------------------------------------------------------------------------------ 6. MAVLink layouts
print("6. MAVLink message layout of ArduPilot 4.6 and 4.7 / master")
L = lua54.LuaRuntime(unpack_returned_tuples=True)
L.execute(f'package.path = "{SCRIPTS}/modules/?.lua;" .. package.path')
L.execute(MOCK)
sizes = L.eval('{ #make_command_long(1, "46"), #make_command_long(1, "47") }')
check(list(sizes.values()) == [291, 298], "struct sizes 291 (4.6) and 298 (4.7) (%s)" % list(sizes.values()))
# the reported error: the 4.6.3 module reading a 4.7 struct
FIX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
L.execute(f'OLD = dofile("{FIX}/mavlink_msgs_4.6.3.lua")')
ok, err = L.eval('{ pcall(OLD.decode, make_command_long(1, "47"), { [76] = "COMMAND_LONG" }) }').values()
check(not ok and "attempt to concatenate a nil value" in str(err), "old module + 4.7 struct reproduces the field error (%s)" % err)
ok, m = L.eval('{ pcall(OLD.decode, make_command_long(1, "46"), { [76] = "COMMAND_LONG" }) }').values()
check(ok and m["command"] == 31010, "old module still reads a 4.6 struct")
for layout in ("46", "47"):
    s = Sim({"AGR_DUMMY": 1})
    s.g.LAYOUT = layout
    s.run(10)
    check(s.command(2) == ACCEPTED and s.state() == 2, "layout %s: PAUSE accepted, ACK to sysid 255 / compid 190" % layout)
    check(s.command(1) == ACCEPTED and s.state() == 1, "layout %s: RESUME accepted" % layout)
# unreadable or foreign messages in the queue never stop the script
s = Sim({"AGR_DUMMY": 1})
s.run(10)
g = s.g
s.L.execute('''
  RXQ[#RXQ + 1] = make_message(0, string.rep("\\1", 9), 50, "47")   -- HEARTBEAT id: not ours
  RXQ[#RXQ + 1] = make_message(0, string.rep("\\1", 9), 50, "46")
  RXQ[#RXQ + 1] = "garbage that is not a mavlink_message_t"
  RXQ[#RXQ + 1] = string.rep("\\0", 2) .. string.char(0x55) .. string.rep("\\0", 295)  -- bad magic
''')
s.run(1.0)
texts = s.texts()
check(not any("AGR error" in t for t in texts), "no AGR error from foreign / corrupt messages %s" % [t for t in texts if "error" in t])
check(sum("tak terbaca" in t for t in texts) == 1, "corrupt message reported once")
g.NF["AG_TANK"] = None
s.run(1)
check(g.NF["AG_TANK"] is not None, "telemetry continues after bad messages")
check(s.command(2) == ACCEPTED, "next valid command still answered")
check(any("v1.9 jalan" in t for t in texts), "start message names v1.9")

print()
if failures:
    print("%d FAILED" % len(failures))
    sys.exit(1)
print("ALL PASSED")
