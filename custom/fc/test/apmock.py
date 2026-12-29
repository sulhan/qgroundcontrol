#!/usr/bin/env python3
"""
Shared mock of the ArduPilot scripting API for the off-board tests of
fc/scripts/iteragri_agri.lua (test_iteragri_agri.py, test_flight_sim.py).

Sim(params) loads the real script (and the real ArduPilot MAVLink Lua modules) into Lua 5.4
(lupa) on top of this mock; Sim.run(seconds) calls the script's update function on its own
schedule, like AP_Scripting does.
"""
import os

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
SAVED = {}       -- parameters written with set_and_save (survive a "reboot" in the tests)
function Pmt:set_and_save(v) P[self.name] = v; SAVED[self.name] = v; return true end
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
function make_command_long(action, layout, p2, p3)
  local mm = require("MAVLink/mavlink_msgs")
  local def = require("MAVLink/mavlink_msg_COMMAND_LONG")
  local id, payload = mm.encode("COMMAND_LONG", {
    param1 = action, param2 = p2 or 0, param3 = p3 or 0, param4 = 0, param5 = 0, param6 = 0, param7 = 0,
    command = 31010, target_system = 1, target_component = 1, confirmation = 0 })
  return make_message(id, payload, def.crc_extra, layout)
end
function push_command(action, p2, p3) RXQ[#RXQ + 1] = make_command_long(action, nil, p2, p3) end

-- ---------------------------------------------------------------- vehicle model
V = { mode = 0, armed = false, flying = false, alt = 0, gs = 0, lat = -7.0, lng = 110.0,
      modes = {}, takeoff = nil, target = nil }
vehicle = {}
function vehicle:get_mode() return V.mode end
V.reject_modes = {}   -- modes set_mode refuses, e.g. V.reject_modes[21] = true (SmartRTL without a path)
function vehicle:set_mode(m) if V.reject_modes[m] then return false end V.mode = m; V.modes[#V.modes + 1] = m; return true end
function vehicle:get_likely_flying() return V.flying end
function vehicle:start_takeoff(alt) if not V.armed or V.mode ~= 4 then return false end V.takeoff = alt; V.target = nil; return true end
function vehicle:set_target_location(loc) V.target = loc; return true end
-- fence: FENCE.present / FENCE.enabled are AC_Fence type bitmasks (4 = inclusion/exclusion polygons)
FENCE = { present = 0, enabled = 0 }
fence = {}
function fence:present() return FENCE.present end
function fence:get_enabled_fences() return FENCE.enabled end
arming = {}
function arming:is_armed() return V.armed end
function arming:arm() if V.prearm_fail then return false end V.armed = true; return true end
function arming:disarm() V.armed = false; return true end

local LOC = {}
LOC.__index = LOC
function Location() return setmetatable({ la = 0, lo = 0, al = 0 }, LOC) end
function LOC:copy() return setmetatable({ la = self.la, lo = self.lo, al = self.al }, LOC) end
function LOC:get_distance(o) return math.sqrt(((self.la - o.la) * 111320) ^ 2 + ((self.lo - o.lo) * 111320) ^ 2) end
function LOC:offset(n, e) self.la = self.la + n / 111320; self.lo = self.lo + e / 111320 end
function LOC:alt(cm) if cm == nil then return math.floor(self.al * 100) end self.al = cm / 100 end  -- al: m above home
local V2 = {}
V2.__index = V2
function V2:length() return self.l end
ahrs = {}
function ahrs:groundspeed_vector() return setmetatable({ l = V.gs }, V2) end
function ahrs:get_relative_position_D_home() return -V.alt end
function ahrs:get_position() return setmetatable({ la = V.lat, lo = V.lng, al = V.alt }, LOC) end
HOME = { set = true, la = -7.0, lo = 110.0 }
function ahrs:home_is_set() return HOME.set end
function ahrs:get_home() return setmetatable({ la = HOME.la, lo = HOME.lo, al = 0 }, LOC) end
local V3 = {}
V3.__index = V3
function V3:x() return self.vx end
function V3:y() return self.vy end
function V3:z() return self.vz end
function ahrs:get_relative_position_NED_home()
  return setmetatable({ vx = (V.lat - HOME.la) * 111320, vy = (V.lng - HOME.lo) * 111320, vz = -V.alt }, V3)
end

-- mission: items { cmd, p1 }
M = { items = {}, state = 0, nav = 0, set_current = {} }
local ITEM = {}
ITEM.__index = ITEM
-- get_item returns a fresh userdata-like proxy (the stored table may have x / y data fields,
-- which would hide the x() / y() methods)
function ITEM:command() return self.raw.cmd end
function ITEM:param1() return self.raw.p1 end
function ITEM:param2() return self.raw.p2 or 0 end
function ITEM:frame() return self.raw.frame or 3 end
function ITEM:z() return self.raw.alt or 0 end
function ITEM:x() return self.raw.x or 0 end
function ITEM:y() return self.raw.y or 0 end
mission = { MISSION_STOPPED = 0, MISSION_RUNNING = 1, MISSION_COMPLETE = 2 }
function mission:num_commands() return #M.items + 1 end
function mission:get_item(i) local it = M.items[i]; return it and setmetatable({ raw = it }, ITEM) or nil end
function mission:get_current_nav_index() return M.nav end
function mission:set_current_cmd(i) M.nav = i; M.set_current[#M.set_current + 1] = i; return true end
function mission:state() return M.state end

BATT = { pct = 80, amps = {}, mah = {}, reset = {} }
battery = {}
function battery:capacity_remaining_pct(i) return BATT.pct end
function battery:current_amps(i) return BATT.amps[i] end
function battery:consumed_mah(i) return BATT.mah[i] end
function battery:reset_remaining(i, pct) BATT.reset[#BATT.reset + 1] = i; BATT.mah[i] = 0; if i == 0 then BATT.pct = pct end; return true end

GPIO = { pins = {}, modes = {} }
gpio = {}
function gpio:pinMode(p, m) GPIO.modes[p] = m end
function gpio:read(p) return GPIO.pins[p] == true end

RF = { has = false, cm = 0, max = 4000 }           -- forward (orientation 0)
RFD = { has = false, cm = 0, max = 3000 }          -- downward radar (orientation 25)
rangefinder = {}
function rangefinder:has_data_orient(o) if o == 25 then return RFD.has end return RF.has end
function rangefinder:distance_cm_orient(o) if o == 25 then return RFD.cm end return RF.cm end
function rangefinder:max_distance_cm_orient(o) if o == 25 then return RFD.max end return RF.max end

-- position controller offsets (ArduPilot 4.6+): POS.z = last vertical offset given (NED, up < 0)
local VEC = {}
VEC.__index = VEC
function Vector3f() return setmetatable({ vx = 0, vy = 0, vz = 0 }, VEC) end
function VEC:x(v) if v ~= nil then self.vx = v end return self.vx end
function VEC:y(v) if v ~= nil then self.vy = v end return self.vy end
function VEC:z(v) if v ~= nil then self.vz = v end return self.vz end
POS = { z = 0, calls = 0 }
poscontrol = {}
function poscontrol:set_posvelaccel_offset(p, v, a) POS.z = p:z(); POS.calls = POS.calls + 1; return true end
MRX = {}                                            -- mission_receive queue: { t, id, p2, p3, p4 }
function mission_receive()
  local m = table.remove(MRX, 1)
  if m then return m[1], m[2], m[3], m[4], m[5] end
  return nil
end

TERR = { on = false, ok = true, hagl = nil, diff = nil } -- FC terrain database (SITL: tiles from the GCS)
terrain = { TerrainStatusDisabled = 0, TerrainStatusUnhealthy = 1, TerrainStatusOK = 2 }
function terrain:enabled() return TERR.on end
function terrain:status() if not TERR.on then return 0 end return TERR.ok and 2 or 1 end
function terrain:height_above_terrain(extrapolate) return TERR.hagl end
function terrain:height_terrain_difference_home(extrapolate) return TERR.diff end

-- analog inputs: ADC[pin] = voltage read
ADC = {}
ADC_CH = 0
local ASRC = {}
ASRC.__index = ASRC
function ASRC:set_pin(p) self.pin = p; return true end
function ASRC:voltage_average() return ADC[self.pin] or 0 end
function ASRC:voltage_latest() return ADC[self.pin] or 0 end
analog = {}
function analog:channel() ADC_CH = ADC_CH + 1; return setmetatable({ pin = -1 }, ASRC) end

-- proximity (MR72): PRX.status 2 = good, PRX.obj = { {angle_deg, dist_m}, ... }
PRX = { status = 0, obj = {} }
proximity = {}
function proximity:get_status() return PRX.status end
function proximity:get_object_count() return #PRX.obj end
function proximity:get_object_angle_and_distance(i)
  local o = PRX.obj[i + 1]
  if o then return o[1], o[2] end
  return nil
end

-- servo outputs: SRV.fn[function] = 0-based channel; SRV.ovr[chan] = { pwm, until_ms }
SRV = { fn = {}, ovr = {}, calls = 0 }
SRV_Channels = {}
function SRV_Channels:find_channel(f) return SRV.fn[f] end
function SRV_Channels:set_output_pwm_chan_timeout(c, pwm, ms) SRV.ovr[c] = { pwm = pwm, until_ms = T.now + ms }; SRV.calls = SRV.calls + 1 end
function SRV_out(c)   -- override in force now, or nil
  local o = SRV.ovr[c]
  if o and T.now < o.until_ms then return o.pwm end
  return nil
end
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

    def command(self, action, p2=0, p3=0):
        n = len(self.g.ACKS)
        self.g.push_command(action, p2, p3)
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


