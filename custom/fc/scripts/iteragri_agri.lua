--[[
  iteragri_agri.lua - agri spraying script for ArduPilot (ArduCopter 4.3 .. 4.7 / master), Iteragri GCS

  Contract with the GCS: docs/PROTOKOL_FC.md (same names and numbers as src/Agri/AgriProtocol.h).

    FC -> GCS  NAMED_VALUE_FLOAT : AG_STATE AG_TANK AG_TCAP AG_FLOW AG_FLT AG_BKWP AG_OBST AG_GND AG_HA
                                   AG_ROFF AG_FLTV AG_VOL AG_PUMP
    GCS -> FC  COMMAND_LONG MAV_CMD_USER_1 (31010), param1: 1 RESUME, 2 PAUSE, 3 RETURN_REFILL,
               4 CLEAR_BREAKPOINT, 5 PUMP_TEST (param2 seconds, 0 = stop; param3 output %);
               answered with COMMAND_ACK.
    Mission    DO_SEND_SCRIPT_MESSAGE (217) param1 = 7300: radar guard, param2 = minimum height above
               crop / ground for the downward radar [m] (0 = off). While the radar reads less in AUTO,
               the route is lifted (position controller offset, ArduPilot 4.6+) until it reads the
               minimum again; the lift goes back to 0 once there is room.

  Data source (parameter AGR_DUMMY):
    0 = real sensors   flow/tank from a fuel-flow battery monitor (AGR_FLOW_IDX), float sensor on an
                       analog input (AGR_FLT_ADC, e.g. CUAV X7 ADC 6V6 = 18) or a GPIO (AGR_FLT_PIN),
                       obstacle from the forward rangefinder or the proximity radar (e.g. MR72),
                       height above ground from the downward radar (rangefinder PITCH_270). Without
                       a sensor the value is estimated (see below). The refill / resume logic flies
                       the drone.
    1 = DEMO           display test only. Every sensor gets dummy data that cycles through all states
                       (spraying, obstacle, tank empty, return, refill, ready, resume, done, fault).
                       The drone is NOT moved. Works on the bench, in SITL, armed or not.
    2 = SITL           dummy sensors that follow the real flight (spray legs of the AUTO mission,
                       ground speed). Same refill / resume logic as 0: RTL when the tank is empty,
                       refill after landing, RESUME = arm, take off, fly to the breakpoint, AUTO.

  Files on the SD card (or in the SITL working folder):
    scripts/iteragri_agri.lua
    scripts/modules/MAVLink/mavlink_msgs.lua            (ArduPilot master version: reads both the
    scripts/modules/MAVLink/mavlink_msg_COMMAND_LONG.lua  4.6 message layout and the MAVLink 2.1
    scripts/modules/MAVLink/mavlink_msg_COMMAND_ACK.lua   layout of 4.7 / master with 32 bit sysid)
  Then SCR_ENABLE = 1 (SCR_HEAP_SIZE >= 100000 recommended), reboot, set the AGR_* parameters.
  Without the MAVLink modules the telemetry still works, only the GCS buttons are not answered.
]]

-- luacheck: globals param Parameter gcs mavlink millis vehicle arming mission ahrs battery gpio rangefinder
-- luacheck: globals analog proximity SRV_Channels
-- luacheck: globals poscontrol Vector3f mission_receive

local SCRIPT_NAME     = "AGR"
local LOOP_MS         = 100           -- command polling period
local TLM_FAST_MS     = 250           -- AG_STATE / AG_TANK / AG_FLOW / AG_OBST / AG_GND
local TLM_SLOW_MS     = 1000          -- AG_FLT / AG_BKWP / AG_HA
local TLM_CAP_MS      = 5000          -- AG_TCAP
local DUMMY_NOTE_MS   = 30000         -- reminder that the data is dummy

-- MAVLink / ArduPilot numbers
local MAV_CMD_USER_1                  = 31010
local MAV_CMD_DO_SPRAYER              = 216
local MAV_CMD_NAV_LOITER_TIME         = 19
local MAV_RESULT_ACCEPTED             = 0
local MAV_RESULT_TEMPORARILY_REJECTED = 1
local MAV_RESULT_DENIED               = 2
local MAV_SEVERITY_WARNING            = 4
local MAV_SEVERITY_INFO               = 6
local NAV_CMD_LAST                    = 95   -- MAV_CMD_NAV_* are 16..95

-- ArduCopter flight modes
local MODE_AUTO      = 3
local MODE_GUIDED    = 4
local MODE_LOITER    = 5
local MODE_RTL       = 6
local MODE_LAND      = 9
local MODE_POSHOLD   = 16
local MODE_BRAKE     = 17
local MODE_SMART_RTL = 21

-- AG_STATE (AgriProtocol::State)
local ST_IDLE        = 0
local ST_SPRAYING    = 1
local ST_PAUSED      = 2
local ST_TANK_EMPTY  = 3
local ST_RETURNING   = 4
local ST_LANDED_WAIT = 5
local ST_READY       = 6
local ST_RESUMING    = 7
local ST_DONE        = 8
local ST_FAULT       = 9

local STATE_TEXT = {
  [ST_IDLE] = "Siaga", [ST_SPRAYING] = "Menyemprot", [ST_PAUSED] = "Berhenti",
  [ST_TANK_EMPTY] = "Tangki habis", [ST_RETURNING] = "Kembali refill",
  [ST_LANDED_WAIT] = "Menunggu refill", [ST_READY] = "Siap lanjut",
  [ST_RESUMING] = "Menuju titik henti", [ST_DONE] = "Selesai", [ST_FAULT] = "Gangguan sensor",
}

-- Commands (AgriProtocol::Action)
local ACT_RESUME       = 1
local ACT_PAUSE        = 2
local ACT_REFILL       = 3
local ACT_CLEAR_BP     = 4
local ACT_PUMP_TEST    = 5

---------------------------------------------------------------------------------------------------
-- Parameters
---------------------------------------------------------------------------------------------------
local PARAM_TABLE_KEY    = 117
local PARAM_TABLE_PREFIX = "AGR_"
assert(param:add_table(PARAM_TABLE_KEY, PARAM_TABLE_PREFIX, 24), "AGR: param table")

local function bind_param(name, index, default)
  assert(param:add_param(PARAM_TABLE_KEY, index, name, default), "AGR: param " .. name)
  -- Parameter() + init() works on ArduPilot 4.3 .. 4.7 (Parameter(name) only on 4.5+)
  local p = Parameter()
  assert(p:init(PARAM_TABLE_PREFIX .. name), "AGR: init " .. name)
  return p
end

local AGR_ENABLE   = bind_param("ENABLE",    1,  1)    -- 0 = script off (no telemetry)
local AGR_DUMMY    = bind_param("DUMMY",     2,  0)    -- 0 real, 1 demo, 2 SITL
local AGR_TANK_L   = bind_param("TANK_L",    3,  20)   -- tank capacity [L]
local AGR_EMPTY_L  = bind_param("EMPTY_L",   4,  0.5)  -- "empty" threshold [L]
local AGR_SWATH_M  = bind_param("SWATH_M",   5,  5)    -- spray width for the area [m]
local AGR_FLOW_LPM = bind_param("FLOW_LPM",  6,  3)    -- nominal flow (dummy / estimate) [L/min]
local AGR_FLOW_IDX = bind_param("FLOW_IDX",  7,  0)    -- fuel-flow monitor BATTn (1..9), 0 = none
local AGR_FLT_PIN  = bind_param("FLT_PIN",   8,  -1)   -- float switch GPIO, -1 = none (high = liquid, see FLT_INV)
local AGR_OBST_M   = bind_param("OBST_M",    9,  6)    -- obstacle distance for "berhenti" [m]
local AGR_OBST_ACT = bind_param("OBST_ACT",  10, 0)    -- 0 = report only, 1 = BRAKE in AUTO
local AGR_RES_ALT  = bind_param("RES_ALT",   11, 10)   -- take-off height for RESUME [m]
local AGR_BATT_MIN = bind_param("BATT_MIN",  12, 30)   -- min battery for RESUME [%]
local AGR_REFILL_S = bind_param("REFILL_S",  13, 15)   -- refill time without float switch / dummy [s]
-- breakpoint saved to the parameter storage, so it survives a reboot (battery swap power-cycles
-- the FC); written by the script, -1 = none
local AGR_BK_IDX   = bind_param("BK_IDX",    14, -1)   -- breakpoint mission index
local AGR_BK_N     = bind_param("BK_N",      15, 0)    -- breakpoint north of home [m]
local AGR_BK_E     = bind_param("BK_E",      16, 0)    -- breakpoint east of home [m]
-- v1.9: float sensor on an analog input, forward radar as a proximity sensor (Iteragri calibration)
local AGR_FLT_ADC  = bind_param("FLT_ADC",   17, -1)   -- float sensor analog pin (X7 ADC 6V6 = 18), -1 = none
local AGR_FLT_THR  = bind_param("FLT_THR",   18, 1.25) -- float: voltage read above this = liquid [V]
local AGR_FLT_INV  = bind_param("FLT_INV",   19, 0)    -- 1 = reverse (low / below FLT_THR = liquid)
local AGR_OBST_FOV = bind_param("OBST_FOV",  20, 30)   -- proximity radar: objects within +-this ahead [deg]

---------------------------------------------------------------------------------------------------
-- MAVLink command channel (optional: needs scripts/modules/MAVLink)
---------------------------------------------------------------------------------------------------
local mavlink_msgs = nil
local COMMAND_LONG_ID = nil
do
  -- needs scripts/modules/MAVLink and the mavlink bindings (ArduPilot 4.5+);
  -- without them only the telemetry runs
  local ok, mod = pcall(require, "MAVLink/mavlink_msgs")
  if not ok or not mod then
    gcs:send_text(MAV_SEVERITY_WARNING, "AGR: modul MAVLink tidak ada, tombol GCS nonaktif")
  elseif mavlink == nil or mavlink.block_command == nil then
    gcs:send_text(MAV_SEVERITY_WARNING, "AGR: firmware tanpa mavlink, tombol GCS nonaktif")
  else
    local ok2, err = pcall(function()
      COMMAND_LONG_ID = mod.get_msgid("COMMAND_LONG")
      mavlink:init(1, 10)                     -- (num_rx_msgid, msg_queue_length) on 4.6
      mavlink:register_rx_msgid(COMMAND_LONG_ID)
      mavlink:block_command(MAV_CMD_USER_1)   -- ArduPilot itself no longer answers UNSUPPORTED
    end)
    if ok2 then
      mavlink_msgs = mod
    else
      gcs:send_text(MAV_SEVERITY_WARNING, "AGR: mavlink gagal: " .. tostring(err):sub(1, 28))
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------
local function now_ms()
  return millis():tofloat()
end

local function clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

local function noise(frac)
  return 1 + (math.random() * 2 - 1) * frac
end

local function info(text)
  gcs:send_text(MAV_SEVERITY_INFO, SCRIPT_NAME .. ": " .. text)
end

local function warn(text)
  gcs:send_text(MAV_SEVERITY_WARNING, SCRIPT_NAME .. ": " .. text)
end

---------------------------------------------------------------------------------------------------
-- No-fly zones (zona larangan)
-- Iteragri uploads them with every plan as fence exclusion polygons and switches on FENCE_ENABLE,
-- the polygon bit of FENCE_TYPE, AVOID_ENABLE bit 0, Dijkstra path planning (OA_TYPE 2) and
-- GUID_OPTIONS bit 6. AUTO, RTL, SmartRTL and GUIDED then route around the zones, LOITER / POSHOLD
-- stop at their edge and any breach runs FENCE_ACTION. ArduPilot starts the path planner at boot
-- only, so OA_TYPE is read once here: a later change takes effect after an FC restart.
---------------------------------------------------------------------------------------------------
local FENCE_POLYGON    = 4
local GUID_OPT_WPNAV   = 64     -- GUID_OPTIONS bit 6: GUIDED position targets use waypoint navigation (and path planning)
local OA_TYPE_AT_BOOT  = math.floor(param:get("OA_TYPE") or 0)

local function zones_present()
  return fence ~= nil and (math.floor(fence:present()) & FENCE_POLYGON) ~= 0
end

local function zones_planner_active()
  return OA_TYPE_AT_BOOT == 2 or OA_TYPE_AT_BOOT == 3
end

-- Return to launch (refill, GCS command). With zones on the FC but no path planner running,
-- SmartRTL comes first: it flies back along the path just flown, which kept out of the zones.
local function return_home()
  if zones_present() and not zones_planner_active() then
    if vehicle:set_mode(MODE_SMART_RTL) then
      return
    end
    warn("SmartRTL ditolak, RTL lurus")
  end
  vehicle:set_mode(MODE_RTL)
end

-- The GUIDED leg to the breakpoint must keep out of the zones too, or the resume is refused
local function guided_zone_check()
  if not zones_present() then
    return true, nil
  end
  if (math.floor(fence:get_enabled_fences()) & FENCE_POLYGON) == 0 then
    return false, "fence zona belum aktif"
  end
  if not zones_planner_active() then
    return false, "OA_TYPE blm aktif, restart FC"
  end
  local opt = math.floor(param:get("GUID_OPTIONS") or 0)
  if (opt & GUID_OPT_WPNAV) == 0 then
    param:set("GUID_OPTIONS", opt | GUID_OPT_WPNAV)
    info("GUID_OPTIONS+64: GUIDED hindari zona")
  end
  return true, nil
end

local function ground_speed()
  local v = ahrs:groundspeed_vector()
  return v and v:length() or 0
end

local function height_above_home()
  local d = ahrs:get_relative_position_D_home()
  return d and -d or 0
end

local function battery_pct()
  return battery:capacity_remaining_pct(0) or 100
end

local function sprayer(on)
  -- gcs:run_command_int exists on ArduPilot 4.5+; older firmware keeps the mission's DO_SPRAYER state
  if gcs.run_command_int then
    gcs:run_command_int(MAV_CMD_DO_SPRAYER, { p1 = on and 1 or 0 })
  end
end

---------------------------------------------------------------------------------------------------
-- Pump test (Iteragri calibration: flow sensor, hover flow). On the ground and disarmed only, the
-- pump output (SERVOx_FUNCTION 22) is overridden for a few seconds at a given output %, mapped
-- between SERVOx_MIN and SERVOx_MAX like AC_Sprayer does. Stops by itself at the end of the time,
-- on arming, on a stop command and when the script stops refreshing the override. With
-- AGR_DUMMY = 2 (SITL) the test also runs without a pump output: only the dummy flow then.
---------------------------------------------------------------------------------------------------
local PUMP_FN        = 22      -- SRV_Channel::k_sprayer_pump
local PUMP_MAX_S     = 120
local PUMP_HOLD_MS   = 300     -- override timeout, refreshed every loop
local pump = { on = false, chan = nil, pwm = 0, off_pwm = 0, pct = 0, until_ms = 0 }

local function pump_active()
  return pump.on
end

local function pump_left_s()
  if not pump.on then
    return 0
  end
  return math.max(0, (pump.until_ms - now_ms()) / 1000)
end

local function pump_stop(why)
  if not pump.on then
    return
  end
  if pump.chan then
    SRV_Channels:set_output_pwm_chan_timeout(pump.chan, pump.off_pwm, 100)
  end
  pump.on, pump.chan = false, nil
  info("uji pompa selesai" .. (why and (" (" .. why .. ")") or ""))
end

local function pump_start(seconds, pct, mode)
  if arming:is_armed() then
    return false, "drone armed"
  end
  local chan = nil
  if SRV_Channels and SRV_Channels.find_channel then
    chan = SRV_Channels:find_channel(PUMP_FN)
  end
  if not chan and mode ~= 2 then
    return false, "tak ada SERVOx_FUNCTION 22"
  end
  local secs = clamp(seconds, 1, PUMP_MAX_S)
  pump.pct      = clamp(pct, 5, 100)
  pump.until_ms = now_ms() + secs * 1000
  pump.chan     = chan
  pump.on       = true
  if chan then
    local n   = chan + 1
    local lo  = param:get("SERVO" .. n .. "_MIN") or 1100
    local hi  = param:get("SERVO" .. n .. "_MAX") or 1900
    local rev = (param:get("SERVO" .. n .. "_REVERSED") or 0) >= 1
    local f   = pump.pct / 100
    pump.pwm     = math.floor(rev and (hi - f * (hi - lo)) or (lo + f * (hi - lo)))
    pump.off_pwm = math.floor(rev and hi or lo)
    info(string.format("uji pompa %d%% %d s, SERVO%d %d us", math.floor(pump.pct), math.floor(secs), n, pump.pwm))
  else
    info(string.format("uji pompa %d%% %d s (SITL, tanpa output)", math.floor(pump.pct), math.floor(secs)))
  end
  return true
end

local function pump_update()
  if not pump.on then
    return
  end
  if arming:is_armed() then
    pump_stop("armed")
  elseif now_ms() >= pump.until_ms then
    pump_stop("waktu habis")
  elseif pump.chan then
    SRV_Channels:set_output_pwm_chan_timeout(pump.chan, pump.pwm, PUMP_HOLD_MS)
  end
end

local function pump_command(seconds, pct, mode)
  if not seconds or seconds <= 0 then
    pump_stop("perintah GCS")
    return true
  end
  local ok, why = pump_start(seconds, pct or 50, mode)
  if not ok then
    warn("uji pompa ditolak: " .. why)
  end
  return ok
end

---------------------------------------------------------------------------------------------------
-- Shared values (what is sent to the GCS)
---------------------------------------------------------------------------------------------------
local state      = ST_IDLE
local tank       = AGR_TANK_L:get()
local flow       = 0          -- L/min
local float_ok   = 1          -- 1 liquid present, 0 empty
local bk_wp      = -1         -- breakpoint mission index, -1 none
local bk_loc     = nil        -- breakpoint position (Location)
local obstacle   = -1         -- m, -1 none
local obstacle_real = false   -- true: obstacle comes from the rangefinder (not SITL dummy data)
local ground     = -1         -- m above ground from the downward radar, -1 = no radar / out of range
local ground_src = "none"     -- "ok" reading, "far" beyond the range, "none" no radar data
local ROT_DOWN   = 25         -- MAV_SENSOR_ROTATION_PITCH_270 (RNGFNDx_ORIENT = 25)
local area_ha    = 0
local float_raw  = -1         -- AG_FLTV: float input as read (V on an analog pin, 0/1 on a GPIO), -1 none
local vol_total  = 0          -- AG_VOL: liquid counted since the script started [L], never goes down

local state_since = now_ms()

local function set_state(new_state, why)
  if new_state == state then
    return
  end
  state = new_state
  state_since = now_ms()
  local text = STATE_TEXT[new_state] or tostring(new_state)
  if why then
    text = text .. " (" .. why .. ")"
  end
  info(text)
end

local function state_age_s()
  return (now_ms() - state_since) * 0.001
end

---------------------------------------------------------------------------------------------------
-- Mission: is the leg TO a NAV item a spray leg? = the last DO_SPRAYER before it says on.
-- Looked up backwards from that item only (a few items: every lane starts and ends with
-- DO_SPRAYER), never by reading the whole mission: the CPU cost per update stays the same for a
-- 1 ha or a 10 ha mission (ArduPilot stops a script that needs more than SCR_VM_I_COUNT
-- instructions in one run; v1.0-v1.2 read the whole mission every 5 s and reached that limit
-- at ~350 mission items). Results are cached per item until the mission changes.
---------------------------------------------------------------------------------------------------
local LEG_LOOKBACK  = 300     -- most items searched back for the DO_SPRAYER of a leg
local leg_cache     = {}      -- [nav index] = true / false
local leg_cache_n   = -1
local leg_cache_t   = 0

local function spray_leg_to(idx)
  if idx == nil or idx < 1 then
    return false
  end
  local n = mission:num_commands()
  local t = now_ms()
  if n ~= leg_cache_n or (t - leg_cache_t) > 5000 then
    leg_cache, leg_cache_n, leg_cache_t = {}, n, t     -- mission may have been replaced
  end
  local cached = leg_cache[idx]
  if cached ~= nil then
    return cached
  end
  local on = false
  local stop = math.max(1, idx - LEG_LOOKBACK)
  for i = idx - 1, stop, -1 do
    local item = mission:get_item(i)
    if item and item:command() == MAV_CMD_DO_SPRAYER then
      on = item:param1() >= 0.5
      break
    end
  end
  leg_cache[idx] = on
  return on
end

--- true while the drone flies a spray leg of the AUTO mission
local function on_spray_leg()
  if vehicle:get_mode() ~= MODE_AUTO or mission:state() ~= mission.MISSION_RUNNING then
    return false
  end
  return spray_leg_to(mission:get_current_nav_index())
end

---------------------------------------------------------------------------------------------------
-- Spraying tree by tree (Iteragri "Semprot per pohon"): per tree NAV_WAYPOINT, DO_SPRAYER 1,
-- NAV_LOITER_TIME (dose / hover flow s), DO_SPRAYER 0. AC_Sprayer stops the pump below
-- SPRAY_SPEED_MIN, so while such a hover runs SPRAY_SPEED_MIN is 0 (param:set, not saved) and the
-- pump runs at SPRAY_PUMP_MIN; the old value comes back when the hover ends (also on a mode change).
---------------------------------------------------------------------------------------------------
local tree_speed_min = nil    -- SPRAY_SPEED_MIN saved while a tree hover runs

local function tree_hover_active()
  if vehicle:get_mode() ~= MODE_AUTO or mission:state() ~= mission.MISSION_RUNNING then
    return false
  end
  local idx = mission:get_current_nav_index()
  local item = mission:get_item(idx)
  return item ~= nil and item:command() == MAV_CMD_NAV_LOITER_TIME and spray_leg_to(idx)
end

--- keeps SPRAY_SPEED_MIN at 0 during a tree hover; true while hovering over a tree with the sprayer on
local function tree_hover_guard()
  local hover = tree_hover_active()
  if hover and tree_speed_min == nil then
    tree_speed_min = param:get("SPRAY_SPEED_MIN") or 0
    if tree_speed_min > 0 then
      param:set("SPRAY_SPEED_MIN", 0)
    end
  elseif not hover and tree_speed_min ~= nil then
    if tree_speed_min > 0 then
      param:set("SPRAY_SPEED_MIN", tree_speed_min)
    end
    tree_speed_min = nil
  end
  return hover
end

---------------------------------------------------------------------------------------------------
--- Terrain here minus terrain at home from the FC terrain database [m], nil without usable data.
--- SITL (SIM_TERRAIN = 1) moves its ground by exactly this difference; the absolute height above
--- terrain is not used, since the SITL home altitude rarely matches the terrain data.
local function sitl_terrain_diff()
  if not terrain or not terrain.enabled or not terrain:enabled() then
    return nil
  end
  if terrain.status and terrain.TerrainStatusOK and terrain:status() ~= terrain.TerrainStatusOK then
    return nil
  end
  if not terrain.height_terrain_difference_home then
    return nil
  end
  return terrain:height_terrain_difference_home(true)
end

-- Sensors for AGR_DUMMY = 0 (real) and 2 (SITL dummy)
---------------------------------------------------------------------------------------------------
local float_pin_ready = -1
local float_adc       = nil   -- AnalogSource for AGR_FLT_ADC (allocated once: the HAL has few)
local float_adc_pin   = -1
local last_consumed_l = nil   -- fuel-flow monitor reading of the last update [L]
local low_float_ms    = 0
local dummy_obst_next = 0     -- SITL dummy obstacle: next event (ms of flying time)
local fly_ms          = 0

-- Float sensor input configured? (analog pin or GPIO, real sensors only)
local function has_float_input(mode)
  return mode == 0 and (AGR_FLT_ADC:get() >= 0 or AGR_FLT_PIN:get() >= 0)
end

-- Float sensor: 1 liquid, 0 dry. float_raw = the input as read (AG_FLTV, for the calibration).
local function read_float(mode)
  local inv = AGR_FLT_INV:get() >= 1
  local adc_pin = math.floor(AGR_FLT_ADC:get())
  if mode == 0 and adc_pin >= 0 and analog then
    if float_adc == nil then
      float_adc = analog:channel() or false
    end
    if float_adc and float_adc_pin ~= adc_pin then
      float_adc:set_pin(adc_pin)
      float_adc_pin = adc_pin
    end
    if float_adc then
      float_raw = float_adc:voltage_average()
      local wet = float_raw > AGR_FLT_THR:get()
      if inv then
        wet = not wet
      end
      return wet and 1 or 0
    end
  end
  local pin = math.floor(AGR_FLT_PIN:get())
  if mode == 0 and pin >= 0 then
    if float_pin_ready ~= pin then
      gpio:pinMode(pin, 0)
      float_pin_ready = pin
    end
    float_raw = gpio:read(pin) and 1 or 0
    local wet = float_raw == 1
    if inv then
      wet = not wet
    end
    return wet and 1 or 0
  end
  -- no float sensor (or dummy): from the tank level; the dummy reading looks like a 0/5 V sensor
  -- on the X7 ADC 6V6 input (read at half its voltage)
  local wet = tank > AGR_EMPTY_L:get()
  float_raw = (mode ~= 0) and (wet and 2.5 or 0.05) or -1
  return wet and 1 or 0
end

-- Forward radar as a proximity sensor (e.g. Nanoradar MR72, PRX1_TYPE 17): nearest object within
-- +-AGR_OBST_FOV of straight ahead. nil = no proximity sensor with data, -1 = nothing ahead.
local PRX_GOOD = 2
local function proximity_ahead()
  if not proximity or proximity:get_status() ~= PRX_GOOD then
    return nil
  end
  local fov  = clamp(AGR_OBST_FOV:get(), 5, 90)
  local best = -1
  local n    = math.min(proximity:get_object_count() or 0, 64)
  for i = 0, n - 1 do
    local ang, dist = proximity:get_object_angle_and_distance(i)
    if ang and dist then
      local a = ang % 360
      if a > 180 then
        a = a - 360
      end
      if math.abs(a) <= fov and (best < 0 or dist < best) then
        best = dist
      end
    end
  end
  return best
end

local function read_sensors(mode, dt)
  local spraying = on_spray_leg() and (ground_speed() > 0.5 or tree_hover_guard())
  local cap = AGR_TANK_L:get()
  local gs  = ground_speed()

  -- flow and tank
  local idx = math.floor(AGR_FLOW_IDX:get())
  if mode == 0 and idx >= 1 then
    -- fuel-flow monitor: current = L/h, consumed mAh = mL (AP_BattMonitor_FuelFlow)
    flow = (battery:current_amps(idx - 1) or 0) / 60
    local consumed = (battery:consumed_mah(idx - 1) or 0) / 1000
    tank = math.max(0, cap - consumed)
    -- AG_VOL counts up only: a refill resets the monitor's consumed volume
    if last_consumed_l and consumed > last_consumed_l then
      vol_total = vol_total + (consumed - last_consumed_l)
    end
    last_consumed_l = consumed
  else
    -- dummy (mode 2) or estimate without a flow sensor (mode 0)
    if spraying then
      local scale = (mode == 2) and noise(0.03) or 1
      flow = AGR_FLOW_LPM:get() * clamp(gs / 5, 0.5, 1.3) * scale
    elseif pump_active() then
      -- pump test: nominal flow scaled by the output %
      flow = AGR_FLOW_LPM:get() * pump.pct / 100 * ((mode == 2) and noise(0.03) or 1)
    else
      flow = 0
    end
    tank = math.max(0, tank - flow * dt / 60)
    vol_total = vol_total + flow * dt / 60
  end

  -- float sensor
  float_ok = read_float(mode)

  -- obstacle: forward rangefinder (ROTATION_NONE), else the proximity radar
  obstacle_real = rangefinder:has_data_orient(0)
  local ahead = (not obstacle_real) and proximity_ahead() or nil
  if obstacle_real then
    obstacle = rangefinder:distance_cm_orient(0) / 100
    local max_m = rangefinder:max_distance_cm_orient(0) / 100
    if max_m > 0 and obstacle >= max_m * 0.98 then
      obstacle = -1
    end
  elseif ahead then
    obstacle_real = true
    obstacle = ahead
  elseif mode == 2 then
    -- SITL dummy: an obstacle comes closer every ~60 s of flight
    if vehicle:get_likely_flying() then
      fly_ms = fly_ms + dt * 1000
      if dummy_obst_next == 0 then
        dummy_obst_next = fly_ms + 60000
      end
      if obstacle < 0 and fly_ms >= dummy_obst_next then
        obstacle = 20
      elseif obstacle >= 0 then
        obstacle = obstacle - math.max(gs, 2) * dt
        if obstacle < 3 then
          obstacle = -1
          dummy_obst_next = fly_ms + 60000
        end
      end
    else
      obstacle = -1
    end
  else
    obstacle = -1
  end

  -- downward radar (terrain following, height above crop / ground)
  ground_src = "ok"
  if rangefinder:has_data_orient(ROT_DOWN) then
    ground = rangefinder:distance_cm_orient(ROT_DOWN) / 100
    local max_m = rangefinder:max_distance_cm_orient(ROT_DOWN) / 100
    if max_m > 0 and ground >= max_m * 0.98 then
      ground = -1
      ground_src = "far"
    end
  elseif mode == 2 then
    -- SITL dummy, range 30 m: height above the simulated ground. SITL follows terrain
    -- (SIM_TERRAIN = 1) once the FC has terrain data (TERRAIN_ENABLE = 1, tiles from the GCS);
    -- without it the SITL ground is flat at home height.
    local h = -(ahrs:get_relative_position_D_home() or 0)
    local diff = sitl_terrain_diff()
    if diff then
      h = h - diff
    end
    ground = (h > 30) and -1 or math.max(0.1, h * noise(0.02))
    ground_src = (ground < 0) and "far" or "ok"
  else
    ground = -1
    ground_src = "none"
  end

  -- area
  if spraying then
    area_ha = area_ha + gs * AGR_SWATH_M:get() * dt / 10000
  end

  return spraying
end

---------------------------------------------------------------------------------------------------
-- Radar guard ("Ikuti track" plans): keep the downward radar at least radar_min above the crop /
-- ground. The plan carries DO_SEND_SCRIPT_MESSAGE 7300 (param2 = minimum, 0 = off). In AUTO, on
-- waypoint legs only (not during takeoff / landing), the route is lifted with the position
-- controller offset (poscontrol, ArduPilot 4.6+). The lift asked for = the lift already reached
-- (rg_real, estimated with the climb / descent speed limits) + what the radar still lacks, so it
-- does not pile up while the drone is still climbing. It stays while there is no radar reading,
-- and goes back to 0 slowly once the radar reads RG_HYST more than the minimum.
---------------------------------------------------------------------------------------------------
local MAV_CMD_DO_SEND_SCRIPT_MESSAGE = 217
local RADAR_MSG_ID   = 7300
local RG_SCAN_ITEMS  = 30      -- the marker sits right after DO_CHANGE_SPEED
local RG_MAX_LIFT    = 10      -- most the route is lifted [m]
local RG_HYST        = 1.0     -- room above the minimum before lowering again [m]
local RG_DOWN_MS     = 0.5     -- lowering back to the route [m/s]
local RG_NOTE_MS     = 10000   -- reminder while the guard lifts
local MAV_CMD_NAV_WAYPOINT_ID = 16
local MAV_CMD_NAV_SPLINE_WAYPOINT = 82
local radar_min      = 0       -- from the plan, 0 = guard off
local rg_lift        = 0       -- lift asked for [m]
local rg_real        = 0       -- lift reached by now (estimate) [m]
local rg_up_ms       = 2.5     -- WPNAV_SPEED_UP / _DN, read at start
local rg_dn_ms       = 1.5
local rg_sent        = false   -- an offset was given to the position controller
local rg_note_ms     = -RG_NOTE_MS   -- first note right away
local rg_scan_ms     = 0
local rg_no_api      = false   -- told once: firmware without poscontrol offsets

do
  local up = param:get("WPNAV_SPEED_UP")
  local dn = param:get("WPNAV_SPEED_DN")
  if up and up > 0 then rg_up_ms = up / 100 end
  if dn and dn > 0 then rg_dn_ms = dn / 100 end
end

--- current mission item is a waypoint leg (not takeoff, landing, loiter ...)
local function on_waypoint_leg()
  local it = mission:get_item(mission:get_current_nav_index())
  if not it then
    return false
  end
  local cmd = it:command()
  return cmd == MAV_CMD_NAV_WAYPOINT_ID or cmd == MAV_CMD_NAV_SPLINE_WAYPOINT
end

local function rg_api()
  return poscontrol ~= nil and poscontrol.set_posvelaccel_offset ~= nil and Vector3f ~= nil
end

--- radar minimum from the mission on the FC (first RG_SCAN_ITEMS items)
local function radar_scan()
  local found = 0
  local n = math.min(mission:num_commands() - 1, RG_SCAN_ITEMS)
  for i = 1, n do
    local it = mission:get_item(i)
    if it and it:command() == MAV_CMD_DO_SEND_SCRIPT_MESSAGE and math.floor(it:param1() + 0.5) == RADAR_MSG_ID then
      found = math.max(0, it:param2() or 0)
      break
    end
  end
  if found ~= radar_min then
    radar_min = found
    if radar_min > 0 then
      info(string.format("radar jaga min %.1f m", radar_min))
    end
  end
end

local function rg_set(lift)
  local v = Vector3f()
  v:z(-lift)                              -- NED: up is negative
  poscontrol:set_posvelaccel_offset(v, Vector3f(), Vector3f())
  rg_sent = lift > 0
end

local function radar_guard(dt)
  -- the marker as the mission runs it (plan uploaded in flight); scan on the ground every 2 s
  if mission_receive then
    local t_ms, id, p2 = mission_receive()
    if t_ms and id and math.floor(id + 0.5) == RADAR_MSG_ID then
      radar_min = math.max(0, p2 or 0)
    end
  end
  if not arming:is_armed() then
    rg_scan_ms = rg_scan_ms + dt * 1000
    if rg_scan_ms >= 2000 then
      rg_scan_ms = 0
      radar_scan()
    end
  end

  local active = radar_min > 0 and vehicle:get_mode() == MODE_AUTO and arming:is_armed()
                 and vehicle:get_likely_flying() and mission:state() == mission.MISSION_RUNNING
                 and on_waypoint_leg()
  if active and not rg_api() then
    if not rg_no_api then
      rg_no_api = true
      warn("radar jaga perlu ArduPilot 4.6+")
    end
    active = false
  end
  if not active then
    if rg_sent and rg_api() then
      rg_set(0)
    end
    rg_lift = 0
    rg_real = 0
    return
  end

  -- lift the drone has reached by now: follows the asked lift within the climb / descent limits
  rg_real = rg_real + clamp(rg_lift - rg_real, -rg_dn_ms * dt, rg_up_ms * dt)
  if ground_src == "ok" then
    local short = radar_min - ground
    if short > 0 then
      rg_lift = math.min(RG_MAX_LIFT, math.max(rg_lift, rg_real + short))
      local t = now_ms()
      if t - rg_note_ms >= RG_NOTE_MS then
        rg_note_ms = t
        warn(string.format("radar %.1f m < %.1f m: naik", ground, radar_min))
      end
    elseif ground > radar_min + RG_HYST then
      rg_lift = math.max(0, rg_lift - math.min(RG_DOWN_MS * dt, ground - radar_min - RG_HYST))
    end
  elseif ground_src == "far" then
    rg_lift = math.max(0, rg_lift - RG_DOWN_MS * dt)
  end
  -- "none": no radar reading, the lift stays (never lowered blindly)
  if rg_lift > 0 or rg_sent then
    rg_set(rg_lift)
  end
end

---------------------------------------------------------------------------------------------------
-- Refill / resume logic for AGR_DUMMY = 0 and 2 (flies the drone)
---------------------------------------------------------------------------------------------------
local resume_phase = nil      -- "climb" | "goto"
local was_running  = false
local fault_ms     = 0
local wet_ms       = 0

--- keep the breakpoint in the parameter storage (survives the reboot of a battery swap)
local function persist_breakpoint()
  local ned = ahrs:get_relative_position_NED_home()
  if bk_wp >= 1 and ned then
    AGR_BK_N:set_and_save(ned:x())
    AGR_BK_E:set_and_save(ned:y())
    AGR_BK_IDX:set_and_save(bk_wp)
  end
end

local function forget_breakpoint()
  bk_wp, bk_loc = -1, nil
  if AGR_BK_IDX:get() >= 0 then
    AGR_BK_IDX:set_and_save(-1)
  end
end

--- Fingerprint of the mission on the FC (item count + hash of every item's command and
--- position). It changes when another plan is uploaded, whichever GCS uploads it. Computed
--- FP_ITEMS_PER_UPDATE items per update, so a large mission never costs much CPU in one run.
local FP_ITEMS_PER_UPDATE = 20
local fp_job      = nil   -- fingerprint being computed: { i, n, acc, on_done }
local plan_fp     = nil   -- fingerprint of the plan the breakpoint / finished state belongs to
local fp_check_ms = 0

local function fp_start(on_done)
  fp_job = { i = 1, n = mission:num_commands(), acc = 0, on_done = on_done }
end

local function fp_step()
  local job = fp_job
  if not job then
    return
  end
  local n = mission:num_commands()
  if n ~= job.n then
    job.i, job.n, job.acc = 1, n, 0      -- mission changing (upload in progress): start again
  end
  local last = math.min(job.n - 1, job.i + FP_ITEMS_PER_UPDATE - 1)
  local acc = job.acc
  for i = job.i, last do
    local it = mission:get_item(i)
    if it then
      acc = (acc * 31 + it:command() * 1009 + math.floor(it:x()) + math.floor(it:y()) * 7
             + math.floor(it:z() * 100) * 13) % 1000000007
    end
  end
  job.acc, job.i = acc, last + 1
  if job.i > job.n - 1 then
    fp_job = nil
    job.on_done(tostring(job.n) .. ":" .. tostring(acc))
  end
end

--- remember the plan on the FC now (as the plan of the breakpoint / finished mission)
local function remember_plan()
  plan_fp = nil
  fp_start(function(fp) plan_fp = fp end)
end

local function save_breakpoint()
  if vehicle:get_mode() == MODE_AUTO and mission:state() == mission.MISSION_RUNNING then
    bk_wp = mission:get_current_nav_index()
    local loc = ahrs:get_position()
    bk_loc = loc and loc:copy() or nil
    remember_plan()
    persist_breakpoint()
  end
end

--- After a reboot on the ground: take the saved breakpoint back (position from home, altitude
--- of the mission waypoint when it is relative to home, else AGR_RES_ALT). false = try later.
local restore_pending = AGR_BK_IDX:get() >= 1
local function restore_breakpoint()
  local idx = math.floor(AGR_BK_IDX:get())
  if idx < 1 or idx >= mission:num_commands() then
    restore_pending = false
    forget_breakpoint()
    return true
  end
  if not ahrs:home_is_set() then
    return false
  end
  local loc = ahrs:get_home()
  if not loc then
    return false
  end
  local home_alt_cm = loc:alt()
  loc:offset(AGR_BK_N:get(), AGR_BK_E:get())
  local alt_m = AGR_RES_ALT:get()
  local item = mission:get_item(idx)
  if item and (item:frame() == 3 or item:frame() == 6) then      -- GLOBAL_RELATIVE_ALT(_INT)
    alt_m = item:z()
  end
  loc:alt(home_alt_cm + math.floor(alt_m * 100))
  bk_wp, bk_loc = idx, loc
  restore_pending = false
  remember_plan()
  set_state(ST_LANDED_WAIT, "titik henti WP " .. idx .. " dipulihkan setelah restart")
  return true
end

--- A new plan on the drone (or the pilot drops the old one): no breakpoint, no refill state,
--- the next AUTO start runs the mission from its first item.
local function start_over(why)
  forget_breakpoint()
  restore_pending = false
  plan_fp, fp_job = nil, nil
  area_ha = 0
  if state == ST_RESUMING and vehicle:get_likely_flying() then
    vehicle:set_mode(MODE_BRAKE)          -- was flying to the breakpoint of the old plan
  end
  resume_phase = nil
  if vehicle:get_mode() ~= MODE_AUTO and mission:num_commands() > 1 then
    mission:set_current_cmd(0)            -- 0 = restart: AUTO begins at the first item
  end
  if state ~= ST_SPRAYING and state ~= ST_FAULT then
    set_state(ST_IDLE, why)
  else
    info("titik henti dihapus (" .. why .. ")")
  end
end

local function start_return(why)
  save_breakpoint()
  sprayer(false)
  return_home()
  set_state(ST_TANK_EMPTY, why)
end

local function resume_checks()
  if float_ok ~= 1 or tank <= AGR_EMPTY_L:get() * 2 then
    return false, "tangki belum terisi"
  end
  if battery_pct() < AGR_BATT_MIN:get() then
    return false, "baterai rendah"
  end
  return guided_zone_check()
end

local function start_resume()
  if not vehicle:set_mode(MODE_GUIDED) then
    return false, "mode GUIDED ditolak"
  end
  if not vehicle:get_likely_flying() then
    -- on the ground: arm (if needed) and take off to AGR_RES_ALT
    local armed_here = false
    if not arming:is_armed() then
      if not arming:arm() then
        return false, "arming gagal (cek pre-arm)"
      end
      armed_here = true
    end
    if not vehicle:start_takeoff(AGR_RES_ALT:get()) then
      if armed_here then
        arming:disarm()
      end
      return false, "takeoff ditolak"
    end
    resume_phase = "climb"
  else
    resume_phase = "goto"
    if bk_loc then
      vehicle:set_target_location(bk_loc)
    end
  end
  set_state(ST_RESUMING)
  return true, nil
end

local function enter_auto_at_breakpoint()
  if bk_wp >= 1 then
    mission:set_current_cmd(bk_wp)
    if spray_leg_to(bk_wp) then
      sprayer(true)          -- breakpoint was in the middle of a spray leg
    end
  end
  vehicle:set_mode(MODE_AUTO)
  set_state(ST_SPRAYING, bk_wp >= 1 and ("lanjut dari WP " .. bk_wp) or nil)
  forget_breakpoint()
end

local function run_flight_logic(mode, dt)
  tree_hover_guard()                       -- also restores SPRAY_SPEED_MIN when no spray leg runs
  local spraying = read_sensors(mode, dt)
  radar_guard(dt)
  local fmode    = vehicle:get_mode()
  local armed    = arming:is_armed()
  local running  = mission:state() == mission.MISSION_RUNNING

  -- a new mission start resets the sprayed area
  if running and not was_running and mission:get_current_nav_index() <= 2 then
    area_ha = 0
  end
  was_running = running

  -- on the ground with a breakpoint / finished plan: another plan uploaded -> start over
  fp_step()
  if plan_fp and not armed then
    fp_check_ms = fp_check_ms + dt * 1000
    if fp_check_ms >= 2000 and fp_job == nil then
      fp_check_ms = 0
      fp_start(function(fp)
        if plan_fp and fp ~= plan_fp then
          start_over("rencana baru di drone")
        end
      end)
    end
  else
    fp_check_ms = 0
  end

  if state == ST_IDLE or state == ST_DONE then
    if spraying then
      set_state(ST_SPRAYING)
    end

  elseif state == ST_SPRAYING or state == ST_FAULT then
    if mission:state() == mission.MISSION_COMPLETE then
      forget_breakpoint()
      remember_plan()
      set_state(ST_DONE)
    elseif fmode ~= MODE_AUTO then
      if fmode == MODE_BRAKE or fmode == MODE_LOITER or fmode == MODE_POSHOLD then
        set_state(ST_PAUSED, "mode " .. fmode)
      elseif fmode == MODE_RTL or fmode == MODE_SMART_RTL or fmode == MODE_LAND then
        set_state(ST_RETURNING)
      else
        set_state(ST_IDLE)
      end
    else
      -- tank empty: level below threshold, or float switch dry for 1.5 s on a spray leg
      if spraying and float_ok == 0 then
        low_float_ms = low_float_ms + dt * 1000
      else
        low_float_ms = 0
      end
      if tank <= AGR_EMPTY_L:get() or low_float_ms > 1500 then
        start_return("WP " .. mission:get_current_nav_index())
      elseif AGR_OBST_ACT:get() >= 1 and obstacle_real and obstacle >= 0 and obstacle < AGR_OBST_M:get() then
        -- only a real radar (rangefinder or proximity) stops the drone; the SITL dummy obstacle is
        -- display data
        vehicle:set_mode(MODE_BRAKE)
        set_state(ST_PAUSED, string.format("rintangan %.1f m", obstacle))
      else
        -- fault: liquid present, spray leg, but no flow (only with a real flow sensor)
        local has_flow_sensor = mode == 0 and AGR_FLOW_IDX:get() >= 1
        if has_flow_sensor and spraying and float_ok == 1 and flow < 0.15 then
          fault_ms = fault_ms + dt * 1000
        else
          fault_ms = 0
        end
        if fault_ms > 4000 then
          set_state(ST_FAULT, "pelampung ada, debit 0")
        elseif state == ST_FAULT and fault_ms == 0 then
          set_state(ST_SPRAYING)
        end
      end
    end

  elseif state == ST_PAUSED then
    if fmode == MODE_AUTO then
      set_state(ST_SPRAYING)
    elseif fmode == MODE_RTL or fmode == MODE_SMART_RTL or fmode == MODE_LAND then
      set_state(ST_RETURNING)
    elseif not armed then
      set_state(ST_LANDED_WAIT)
    end

  elseif state == ST_TANK_EMPTY then
    if fmode ~= MODE_RTL and fmode ~= MODE_SMART_RTL then
      return_home()
    end
    if state_age_s() > 1.5 then
      set_state(ST_RETURNING)
    end

  elseif state == ST_RETURNING then
    if not armed then
      set_state(ST_LANDED_WAIT)
    elseif fmode == MODE_AUTO then
      set_state(ST_SPRAYING)
    end

  elseif state == ST_LANDED_WAIT then
    local idx = math.floor(AGR_FLOW_IDX:get())
    local refilled
    if has_float_input(mode) then
      -- float switch wet for 3 s
      wet_ms = (float_ok == 1) and (wet_ms + dt * 1000) or 0
      refilled = wet_ms >= 3000
    else
      -- dummy, or no float switch: refilled after AGR_REFILL_S
      refilled = state_age_s() >= AGR_REFILL_S:get()
    end
    if refilled then
      if mode == 0 and idx >= 1 then
        battery:reset_remaining(idx - 1, 100)   -- fuel-flow monitor: tank full again
      end
      if mode == 2 and battery.reset_remaining then
        -- SITL: nobody swaps the battery, yet ArduPilot counts mAh against BATT_CAPACITY, so
        -- without this RESUME is refused ("baterai rendah") after a few refills
        battery:reset_remaining(0, 100)
        info("SITL: baterai dianggap diganti")
      end
      tank = AGR_TANK_L:get()
      float_ok = 1
      wet_ms = 0
      set_state(ST_READY)
    end

  elseif state == ST_RESUMING then
    if resume_phase == "climb" then
      if height_above_home() >= AGR_RES_ALT:get() * 0.9 then
        if bk_loc then
          vehicle:set_target_location(bk_loc)
          resume_phase = "goto"
        else
          enter_auto_at_breakpoint()
        end
      end
    elseif resume_phase == "goto" then
      local here = ahrs:get_position()
      if not bk_loc then
        enter_auto_at_breakpoint()
      elseif here and here:get_distance(bk_loc) < 1.5 then
        enter_auto_at_breakpoint()
      end
    end
    -- pilot took over
    if state == ST_RESUMING and fmode ~= MODE_GUIDED and fmode ~= MODE_AUTO then
      set_state(armed and ST_PAUSED or ST_READY, "dibatalkan pilot")
      resume_phase = nil
    end
  end
end

local function handle_action_flight(action, m, mode)
  local flying = vehicle:get_likely_flying()
  if action == ACT_PUMP_TEST then
    if flying and m.param2 > 0 then
      warn("uji pompa ditolak: drone terbang")
      return MAV_RESULT_DENIED
    end
    return pump_command(m.param2, m.param3, mode) and MAV_RESULT_ACCEPTED or MAV_RESULT_DENIED
  end
  if action == ACT_RESUME then
    if state == ST_READY or state == ST_LANDED_WAIT then
      local ok, why = resume_checks()
      if not ok then
        warn("lanjut ditolak: " .. why)
        return MAV_RESULT_DENIED
      end
      ok, why = start_resume()
      if not ok then
        warn("lanjut gagal: " .. why)
        return MAV_RESULT_DENIED
      end
      return MAV_RESULT_ACCEPTED
    elseif state == ST_PAUSED and flying then
      vehicle:set_mode(MODE_AUTO)
      set_state(ST_SPRAYING)
      return MAV_RESULT_ACCEPTED
    end
    return MAV_RESULT_TEMPORARILY_REJECTED
  elseif action == ACT_PAUSE then
    if flying and (state == ST_SPRAYING or state == ST_RESUMING or state == ST_FAULT) then
      vehicle:set_mode(MODE_BRAKE)
      resume_phase = nil
      set_state(ST_PAUSED, "perintah GCS")
      return MAV_RESULT_ACCEPTED
    end
    return MAV_RESULT_DENIED
  elseif action == ACT_REFILL then
    if flying then
      save_breakpoint()
      sprayer(false)
      return_home()
      set_state(ST_RETURNING, "refill perintah GCS")
      return MAV_RESULT_ACCEPTED
    end
    return MAV_RESULT_DENIED
  elseif action == ACT_CLEAR_BP then
    -- "Hapus titik henti", and sent by Iteragri after a new plan was uploaded
    start_over("perintah GCS")
    return MAV_RESULT_ACCEPTED
  end
  return MAV_RESULT_DENIED
end

---------------------------------------------------------------------------------------------------
-- DEMO (AGR_DUMMY = 1): every state and sensor value, without moving the drone
---------------------------------------------------------------------------------------------------
local demo = {
  spray_s     = 0,      -- seconds spent spraying in this round
  round       = 1,      -- 1 = until tank empty, 2 = after resume until done
  wp          = 3,
  obst_done   = false,
  paused_by   = nil,    -- "obstacle" | "gcs"
}

local function demo_reset()
  tank, flow, float_ok, bk_wp, bk_loc, obstacle, area_ha = AGR_TANK_L:get(), 0, 1, -1, nil, -1, 0
  demo.spray_s, demo.round, demo.wp, demo.obst_done, demo.paused_by = 0, 1, 3, false, nil
end

local DEMO_SPEED_MS = 5      -- simulated ground speed [m/s]
local DEMO_TIME_X   = 10     -- area grows 10x faster than real time

local DEMO_GROUND = { [1] = 3.0, [2] = 3.0, [3] = 3.5, [4] = 8.0, [7] = 6.0 }   -- state -> m above ground

local function run_demo(dt)
  local cap      = AGR_TANK_L:get()
  local nominal  = AGR_FLOW_LPM:get()
  local age      = state_age_s()
  -- the tank drains in ~40 s of demo spraying (much faster than real), area grows with it
  local drain_ls = cap / 40

  if state == ST_IDLE then
    flow, obstacle = 0, -1
    if age > 6 then
      demo_reset()
      set_state(ST_SPRAYING, "demo")
    end

  elseif state == ST_SPRAYING then
    demo.spray_s = demo.spray_s + dt
    flow     = nominal * noise(0.05)
    tank     = math.max(0, tank - drain_ls * dt)
    area_ha  = area_ha + DEMO_SPEED_MS * AGR_SWATH_M:get() * dt * DEMO_TIME_X / 10000
    float_ok = (tank > AGR_EMPTY_L:get()) and 1 or 0
    demo.wp  = 3 + math.floor(demo.spray_s / 5)

    -- obstacle event once per round 1, after 12 s
    if demo.round == 1 and not demo.obst_done and demo.spray_s > 12 then
      if obstacle < 0 then
        obstacle = 25
      end
      obstacle = obstacle - 3 * dt
      if obstacle < AGR_OBST_M:get() then
        demo.paused_by = "obstacle"
        set_state(ST_PAUSED, string.format("rintangan %.1f m", obstacle))
        return
      end
    end

    if demo.round == 1 and tank <= AGR_EMPTY_L:get() then
      bk_wp = demo.wp
      set_state(ST_TANK_EMPTY, "WP " .. bk_wp)
    elseif demo.round == 2 and demo.spray_s > 20 then
      set_state(ST_DONE, "demo")
    end

  elseif state == ST_PAUSED then
    flow = 0
    if demo.paused_by == "obstacle" then
      if age > 4 then
        obstacle, demo.obst_done, demo.paused_by = -1, true, nil
        set_state(ST_SPRAYING, "rintangan aman")
      end
    end
    -- paused by the GCS: waits for RESUME

  elseif state == ST_TANK_EMPTY then
    flow, float_ok, obstacle = 0, 0, -1
    if age > 3 then
      set_state(ST_RETURNING)
    end

  elseif state == ST_RETURNING then
    flow = 0
    if age > 10 then
      set_state(ST_LANDED_WAIT)
    end

  elseif state == ST_LANDED_WAIT then
    flow = 0
    local fill_s = math.max(2, math.min(AGR_REFILL_S:get(), 10))
    if age > 3 then
      tank = math.min(cap, tank + cap / fill_s * dt)
    end
    float_ok = (tank > AGR_EMPTY_L:get()) and 1 or 0
    if tank >= cap then
      set_state(ST_READY)
    end

  elseif state == ST_READY then
    flow = 0
    if age > 30 then
      info("demo: lanjut otomatis")
      set_state(ST_RESUMING)
    end

  elseif state == ST_RESUMING then
    flow = 0
    if age > 8 then
      demo.round, demo.spray_s = 2, 0
      set_state(ST_SPRAYING, bk_wp >= 0 and ("lanjut dari WP " .. bk_wp) or nil)
      bk_wp = -1
    end

  elseif state == ST_DONE then
    flow = 0
    if age > 8 then
      set_state(ST_FAULT, "demo: debit 0")
    end

  elseif state == ST_FAULT then
    flow, float_ok = 0, 1
    if age > 6 then
      set_state(ST_IDLE)
    end
  end
end

local function handle_action_demo(action)
  if action == ACT_PUMP_TEST then
    warn("uji pompa: tidak di mode demo (AGR_DUMMY=1)")
    return MAV_RESULT_DENIED
  elseif action == ACT_RESUME then
    if state == ST_READY or state == ST_LANDED_WAIT then
      tank, float_ok = AGR_TANK_L:get(), 1
      set_state(ST_RESUMING, "perintah GCS")
      return MAV_RESULT_ACCEPTED
    elseif state == ST_PAUSED then
      demo.paused_by = nil
      obstacle = -1
      set_state(ST_SPRAYING, "perintah GCS")
      return MAV_RESULT_ACCEPTED
    end
    return MAV_RESULT_TEMPORARILY_REJECTED
  elseif action == ACT_PAUSE then
    if state == ST_SPRAYING or state == ST_RESUMING then
      demo.paused_by = "gcs"
      set_state(ST_PAUSED, "perintah GCS")
      return MAV_RESULT_ACCEPTED
    end
    return MAV_RESULT_DENIED
  elseif action == ACT_REFILL then
    if state == ST_SPRAYING or state == ST_PAUSED then
      bk_wp = demo.wp
      set_state(ST_RETURNING, "refill perintah GCS")
      return MAV_RESULT_ACCEPTED
    end
    return MAV_RESULT_DENIED
  elseif action == ACT_CLEAR_BP then
    bk_wp, bk_loc = -1, nil
    return MAV_RESULT_ACCEPTED
  end
  return MAV_RESULT_DENIED
end

---------------------------------------------------------------------------------------------------
-- Commands from the GCS
---------------------------------------------------------------------------------------------------
local bad_msg_reported = false

-- Decode one queued message. Never raises: a message that cannot be read (other firmware layout,
-- another script's message id, corrupt data) is skipped and reported once, so it can never stop
-- the flight logic or the telemetry that run after this in update().
local function decode_command(msg)
  local ok, m = pcall(function()
    local hdr = mavlink_msgs.decode_header(msg)
    if not hdr or hdr.msgid ~= COMMAND_LONG_ID then
      return nil                                  -- not ours; decode() would raise on it
    end
    return mavlink_msgs.decode(msg, { [COMMAND_LONG_ID] = "COMMAND_LONG" })
  end)
  if ok then
    return m
  end
  if not bad_msg_reported then
    bad_msg_reported = true
    gcs:send_text(MAV_SEVERITY_WARNING, "AGR: pesan GCS tak terbaca: " .. tostring(m):sub(-22))
  end
  return nil
end

local function poll_commands(mode)
  if not mavlink_msgs then
    return
  end
  for _ = 1, 5 do
    local msg, chan = mavlink:receive_chan()
    if not msg then
      return
    end
    local m = decode_command(msg)
    if m and m.command == MAV_CMD_USER_1 then
      local action = math.floor(m.param1 + 0.5)
      local result
      if mode == 1 then
        result = handle_action_demo(action)
      else
        result = handle_action_flight(action, m, mode)
      end
      mavlink:send_chan(chan, mavlink_msgs.encode("COMMAND_ACK", {
        command          = MAV_CMD_USER_1,
        result           = result,
        progress         = 0,
        result_param2    = 0,
        target_system    = m.sysid,
        target_component = m.compid,
      }))
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Telemetry
---------------------------------------------------------------------------------------------------
local last_fast, last_slow, last_cap, last_note = 0, 0, 0, 0

local function send_telemetry(mode)
  local t = now_ms()
  if t - last_fast >= TLM_FAST_MS then
    last_fast = t
    gcs:send_named_float("AG_STATE", state)
    gcs:send_named_float("AG_TANK",  tank)
    gcs:send_named_float("AG_FLOW",  flow)
    gcs:send_named_float("AG_OBST",  obstacle)
    gcs:send_named_float("AG_GND",   ground)
    gcs:send_named_float("AG_ROFF",  rg_lift)
    if float_raw >= 0 then
      gcs:send_named_float("AG_FLTV", float_raw)
    end
    if pump_active() then
      gcs:send_named_float("AG_VOL",  vol_total)
      gcs:send_named_float("AG_PUMP", pump_left_s())
    end
  end
  if t - last_slow >= TLM_SLOW_MS then
    last_slow = t
    gcs:send_named_float("AG_FLT",  float_ok)
    gcs:send_named_float("AG_BKWP", bk_wp)
    gcs:send_named_float("AG_HA",   area_ha)
    gcs:send_named_float("AG_VOL",  vol_total)
    if not pump_active() then
      gcs:send_named_float("AG_PUMP", 0)
    end
  end
  if t - last_cap >= TLM_CAP_MS then
    last_cap = t
    gcs:send_named_float("AG_TCAP", AGR_TANK_L:get())
  end
  if mode ~= 0 and t - last_note >= DUMMY_NOTE_MS then
    last_note = t
    warn(mode == 1 and "DATA DUMMY (demo tampilan)" or "DATA DUMMY (SITL)")
  end
end

---------------------------------------------------------------------------------------------------
-- Main loop
---------------------------------------------------------------------------------------------------
local last_ms   = now_ms()
local last_mode = -1

local function update()
  local t  = now_ms()
  local dt = clamp((t - last_ms) * 0.001, 0, 1)
  last_ms  = t

  if AGR_ENABLE:get() < 1 then
    pump_stop("script mati")
    return 1000
  end

  local mode = math.floor(AGR_DUMMY:get())
  if mode < 0 or mode > 2 then
    mode = 0
  end
  if mode ~= last_mode then
    -- data source changed: start clean
    last_mode = mode
    pump_stop("sumber data berubah")
    demo_reset()
    resume_phase = nil
    state = ST_IDLE
    state_since = t
    info(({ [0] = "sensor asli", [1] = "DEMO tampilan, drone tidak digerakkan", [2] = "SITL dummy" })[mode])
  end

  -- breakpoint saved before a reboot (battery swap): restore it once home is known
  if restore_pending and mode ~= 1 and state == ST_IDLE and not arming:is_armed() then
    restore_breakpoint()
  end

  poll_commands(mode)

  if mode == 1 then
    run_demo(dt)
    ground = (DEMO_GROUND[state] or 0.15) * noise(0.04)   -- after the state step: matches the state sent
    vol_total = vol_total + flow * dt / 60
    float_raw = (float_ok == 1) and 2.5 or 0.05
  else
    pump_update()
    run_flight_logic(mode, dt)
  end

  send_telemetry(mode)
  return LOOP_MS
end

-- keep running after a Lua error (reported once per second)
local function protected_update()
  local ok, result = pcall(update)
  if not ok then
    gcs:send_text(0, "AGR error: " .. tostring(result))
    return protected_update, 1000
  end
  return protected_update, result
end

radar_scan()
info("script agri v1.9 jalan, AGR_DUMMY=" .. math.floor(AGR_DUMMY:get()))
return protected_update, 1000
