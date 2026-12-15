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
This checks the script logic and its use of the API; it does not replace a SITL / bench test.
"""
import os
import sys

from lupa import lua54

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPTS = os.path.normpath(os.path.join(HERE, "..", "scripts"))

MOCK = r"""
-- ---------------------------------------------------------------- clock / params
T = { now = 0 }
local u32 = {}
u32.__index = u32
function u32:tofloat() return self.v end
function u32:toint() return math.floor(self.v) end
function millis() return setmetatable({ v = T.now }, u32) end

P = {}                      -- all parameters by name
local tables = {}
param = {}
function param:add_table(key, prefix, n) tables[key] = prefix; return true end
function param:add_param(key, idx, name, default)
  local full = tables[key] .. name
  if P[full] == nil then P[full] = default end
  return true
end
function param:get(name) return P[name] end
function param:set(name, v) P[name] = v; return true end
local Pmt = {}
Pmt.__index = Pmt
function Pmt:get() return P[self.name] end
function Pmt:set(v) P[self.name] = v end
function Pmt:init(name) if P[name] == nil then return false end self.name = name; return true end
function Parameter(name) return setmetatable({ name = name }, Pmt) end

-- ---------------------------------------------------------------- gcs / mavlink
NF = {}          -- last NAMED_VALUE_FLOAT values
NF_LOG = {}      -- AG_STATE history
TEXT = {}
CMDS = {}        -- run_command_int calls
gcs = {}
function gcs:send_named_float(n, v)
  NF[n] = v
  if n == "AG_STATE" then
    local last = NF_LOG[#NF_LOG]
    if last == nil or last.v ~= v then NF_LOG[#NF_LOG + 1] = { t = T.now, v = v } end
  end
end
function gcs:send_text(sev, txt) TEXT[#TEXT + 1] = { t = T.now, sev = sev, txt = txt } end
function gcs:run_command_int(cmd, p) CMDS[#CMDS + 1] = { cmd = cmd, p1 = p.p1 or 0, t = T.now }; return 0 end

RXQ = {}         -- queued raw messages
ACKS = {}
BLOCKED = {}
mavlink = {}
function mavlink:init(n_rx, q) MAV_INIT = { n_rx, q } end
function mavlink:register_rx_msgid(id) RX_ID = id; return true end
function mavlink:block_command(c) BLOCKED[c] = true end
function mavlink:receive_chan()
  local m = table.remove(RXQ, 1)
  if m then return m, 0, millis() end
  return nil
end
function mavlink:send_chan(chan, msgid, payload)
  local mm = require("MAVLink/mavlink_msgs")
  local def = require("MAVLink/mavlink_msg_COMMAND_ACK")
  assert(msgid == def.id, "unexpected msgid " .. tostring(msgid))
  local r = {}
  local off = 1
  for _, f in ipairs(def.fields) do r[f[1]], off = string.unpack(f[2], payload, off) end
  ACKS[#ACKS + 1] = r
  return true
end

-- build the packed C struct mavlink_message_t exactly as ArduPilot passes it to Lua
--   LAYOUT "46": ArduPilot <= 4.6, 1 byte sysid                      -> 291 bytes
--   LAYOUT "47": ArduPilot 4.7 / master, MAVLink 2.1, 4 byte sysid and
--                4 trailing extended-target bytes                    -> 298 bytes
-- (MAVLINK_MAX_PAYLOAD_LEN 255: payload64 = 33 * 8 bytes, ck 2, signature 13)
LAYOUT = "47"
function make_message(msgid, payload, crc_extra, layout, sysid, compid)
  local mm = require("MAVLink/mavlink_msgs")
  sysid, compid, layout = sysid or 255, compid or 190, layout or LAYOUT
  local len = #payload
  local wire = string.pack("<BBBBBB", len, 0, 0, 7, sysid, compid) .. string.pack("<I3", msgid)
  local crc = mm.generateCRC(wire .. payload .. string.char(crc_extra or 0))
  local body = payload .. string.rep("\0", 264 - len) .. string.rep("\0", 2 + 13)
  if layout == "46" then
    return string.pack("<H", crc) .. string.char(0xFD) .. wire .. body                 -- 291
  end
  return string.pack("<H", crc) .. string.char(0xFD) .. string.pack("<BBBB", len, 0, 0, 7)
      .. string.pack("<I4BI3", sysid, compid, msgid) .. body .. string.rep("\0", 4)  -- 298
end
function make_command_long(action, layout)
  local mm = require("MAVLink/mavlink_msgs")
  local def = require("MAVLink/mavlink_msg_COMMAND_LONG")
  local id, payload = mm.encode("COMMAND_LONG", {
    param1 = action, param2 = 0, param3 = 0, param4 = 0, param5 = 0, param6 = 0, param7 = 0,
    command = 31010, target_system = 1, target_component = 1, confirmation = 0 })
  return make_message(id, payload, def.crc_extra, layout)
end
function push_command(action) RXQ[#RXQ + 1] = make_command_long(action) end

-- ---------------------------------------------------------------- vehicle model
V = { mode = 0, armed = false, flying = false, alt = 0, gs = 0, lat = -7.0, lng = 110.0,
      modes = {}, takeoff = nil, target = nil }
vehicle = {}
function vehicle:get_mode() return V.mode end
function vehicle:set_mode(m) V.mode = m; V.modes[#V.modes + 1] = m; return true end
function vehicle:get_likely_flying() return V.flying end
function vehicle:start_takeoff(alt) if not V.armed or V.mode ~= 4 then return false end V.takeoff = alt; return true end
function vehicle:set_target_location(loc) V.target = loc; return true end
arming = {}
function arming:is_armed() return V.armed end
function arming:arm() if V.prearm_fail then return false end V.armed = true; return true end
function arming:disarm() V.armed = false; return true end

local LOC = {}
LOC.__index = LOC
function Location() return setmetatable({ la = 0, lo = 0, al = 0 }, LOC) end
function LOC:copy() return setmetatable({ la = self.la, lo = self.lo, al = self.al }, LOC) end
function LOC:get_distance(o) return math.sqrt(((self.la - o.la) * 111320) ^ 2 + ((self.lo - o.lo) * 111320) ^ 2) end
local V2 = {}
V2.__index = V2
function V2:length() return self.l end
ahrs = {}
function ahrs:groundspeed_vector() return setmetatable({ l = V.gs }, V2) end
function ahrs:get_relative_position_D_home() return -V.alt end
function ahrs:get_position() return setmetatable({ la = V.lat, lo = V.lng, al = V.alt }, LOC) end

-- mission: items { cmd, p1 }
M = { items = {}, state = 0, nav = 0, set_current = {} }
local ITEM = {}
ITEM.__index = ITEM
function ITEM:command() return self.cmd end
function ITEM:param1() return self.p1 end
mission = { MISSION_STOPPED = 0, MISSION_RUNNING = 1, MISSION_COMPLETE = 2 }
function mission:num_commands() return #M.items + 1 end
function mission:get_item(i) local it = M.items[i]; return it and setmetatable(it, ITEM) or nil end
function mission:get_current_nav_index() return M.nav end
function mission:set_current_cmd(i) M.nav = i; M.set_current[#M.set_current + 1] = i; return true end
function mission:state() return M.state end

BATT = { pct = 80, amps = {}, mah = {}, reset = {} }
battery = {}
function battery:capacity_remaining_pct(i) return BATT.pct end
function battery:current_amps(i) return BATT.amps[i] end
function battery:consumed_mah(i) return BATT.mah[i] end
function battery:reset_remaining(i, pct) BATT.reset[#BATT.reset + 1] = i; BATT.mah[i] = 0; return true end

GPIO = { pins = {}, modes = {} }
gpio = {}
function gpio:pinMode(p, m) GPIO.modes[p] = m end
function gpio:read(p) return GPIO.pins[p] == true end

RF = { has = false, cm = 0, max = 4000 }
rangefinder = {}
function rangefinder:has_data_orient(o) return RF.has end
function rangefinder:distance_cm_orient(o) return RF.cm end
function rangefinder:max_distance_cm_orient(o) return RF.max end
"""


ALL_SIMS = []


class Sim:
    def __init__(self, params=None):
        ALL_SIMS.append(self)
        self.L = lua54.LuaRuntime(unpack_returned_tuples=True)
        self.L.execute(f'package.path = "{SCRIPTS}/modules/?.lua;" .. package.path')
        self.L.execute(MOCK)
        g = self.L.globals()
        for k, v in (params or {}).items():
            g.P[k] = v
        src = open(os.path.join(SCRIPTS, "iteragri_agri.lua"), encoding="utf-8").read()
        chunk = self.L.eval("function(s) return assert(load(s, '=iteragri_agri.lua')) end")(src)
        fn, delay = chunk()
        self.fn, self.next_t = fn, delay
        self.g = g

    def run(self, seconds, step_hook=None):
        end_t = self.g.T.now + seconds * 1000
        while self.g.T.now < end_t:
            self.g.T.now = self.next_t if self.next_t > self.g.T.now else self.g.T.now
            if step_hook:
                step_hook(self)
            fn, delay = self.fn()
            self.fn = fn
            self.next_t = self.g.T.now + delay

    def command(self, action):
        n = len(self.g.ACKS)
        self.g.push_command(action)
        self.run(0.25)
        assert len(self.g.ACKS) == n + 1, "no COMMAND_ACK"
        ack = self.g.ACKS[n + 1]
        assert ack["command"] == 31010 and ack["target_system"] == 255 and ack["target_component"] == 190, dict(ack)
        return ack["result"]

    def state(self):
        return int(self.g.NF["AG_STATE"])

    def nf(self, name):
        return self.g.NF[name]

    def texts(self):
        return [t["txt"] for t in self.g.TEXT.values()]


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


s.run(85, demo_hook)                        # up to READY
check(s.state() == 6, "reaches Siap lanjut (6) after ~85 s, state=%s" % s.state())
check(s.nf("AG_BKWP") >= 3, "breakpoint WP sent while waiting (%s)" % s.nf("AG_BKWP"))
check(s.command(1) == ACCEPTED, "RESUME at Siap lanjut -> ACCEPTED")
check(s.state() == 7, "state Menuju titik henti (7) after RESUME")
s.run(60, demo_hook)
check(seen == set(range(10)), "all AG_STATE 0..9 seen: %s" % sorted(seen))
check(tank_max >= 19.9 and tank_min <= 0.5, "tank drains and refills (%.1f .. %.1f L)" % (tank_min, tank_max))
check(0.5 < area_max < 3, "area grows (max %.2f ha)" % area_max)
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
check(any("v1.2 jalan" in t for t in texts), "start message names v1.2")

print()
if failures:
    print("%d FAILED" % len(failures))
    sys.exit(1)
print("ALL PASSED")
