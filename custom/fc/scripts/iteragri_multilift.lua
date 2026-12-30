--[[
  iteragri_multilift.lua - 2 to 4 ArduCopters carry ONE load on ropes (ArduCopter 4.6+), Iteragri GCS

  How it works
    The drones stand around the load, each with its own rope to it. One drone is the leader. Its script
    moves a virtual centre (the place of the load, seen from above) along the route and sends it to
    the others 10 times a second. The drones have no link of their own: Iteragri passes the packets on
    (MLT_CHAN -1), or a direct drone to drone radio does (MLT_CHAN = its port). Every drone, the leader
    too, flies centre + its own fixed offset (where it stood at the start) in GUIDED with position,
    velocity feed-forward and ArduPilot's own position controller, which carries the pull of the rope
    in its integrators. Every drone sends back its position. The leader stops the centre while a drone
    is missing, too far from its place or too close to another one.

  Link lost (GCS closed, radio gone)
    Everybody brakes the same way and hovers. After MLT_LOST seconds without the link each drone goes on
    by itself: with the load on the ropes all go straight down at the same slow speed, both sides of the
    broken link started counting at the same moment. Load on the ground, ropes slack: release and land.
    Without the load: RTL.

  Phases  0 off  1 arming  2 take off (ropes slack)  3 lifting  4 route  5 lowering  6 releasing
          7 climbing without load  8 way back  9 landing

  GCS -> leader  COMMAND_LONG MAV_CMD_USER_2 (31011), answered with COMMAND_ACK. param1:
      1 START  2 PAUSE  3 CONTINUE  4 SET THE LOAD DOWN HERE  5 BRING THE LOAD BACK TO A
      6 RELEASE NOW (all drones)  0 HELLO: every second to every drone, tells the port to Iteragri
  FC -> GCS  NAMED_VALUE_FLOAT  leader: ML_PH phase, ML_WHY reason of a stop (below), ML_DM smallest
      distance between two drones [m], ML_N drones heard, ML_WP way point; every drone: ML_ER distance
      from its place [m], ML_TH throttle 0..1
  Route  = way points (NAV_WAYPOINT, height above home) in the leader's mission. The last one is B.
           The mission is only read, never flown in AUTO.
  Drone <-> drone  MAVLink TUNNEL (385), payload types 40101 (leader, for all) and 40102 (every drone,
           for the leader)

  Files: scripts/iteragri_multilift.lua, scripts/modules/MAVLink/{mavlink_msgs,mavlink_msg_COMMAND_LONG,
  mavlink_msg_COMMAND_ACK}.lua. SCR_ENABLE 1, same script and same MLT_ parameters on every drone.
]]

-- luacheck: globals param Parameter gcs mavlink millis vehicle arming mission ahrs battery motors Vector3f Location

local mav = require("MAVLink/mavlink_msgs")

local LOOP_MS, SEND_MS, TLM_MS = 50, 100, 500
local TUNNEL, COMMAND_LONG = 385, 76
local T_LEADER, T_MEMBER   = 40101, 40102
local F_LEADER, F_MEMBER   = "<I2BBBBBiiiifffffffI4", "<I2BBBiiffffffI4I2"
local MODE_GUIDED, MODE_RTL, MODE_LAND = 4, 6, 9
local OFF, ARM, TAKEOFF, LIFT, ROUTE, LOWER, RELEASE, CLIMB, BACK, LAND = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9

-- reasons of a stop (ML_WHY)
local W = { NONE = 0, PAUSE = 1, LINK = 2, MODE = 3, FAR = 4, CLOSE = 5 }
local WHY = { "dijeda", "drone tidak terdengar", "keluar dari GUIDED", "jauh dari posisinya", "jarak antar drone terlalu dekat" }

local V_UP, V_DN    = 1.0, 0.7
local V_TENSION     = 0.3     -- while the ropes take or give up the load
local ACC_Z         = 0.4
local SHARE         = 0.15    -- load sharing: height rate [m/s] per throttle difference
local SHARE_FAR     = 1.5
local SETTLE_MS     = 4000    -- wait at B before lowering: lets the load stop swinging

assert(param:add_table(118, "MLT_", 16), "MLT: tabel parameter gagal")
local function P(i, name, default)
  assert(param:add_param(118, i, name, default), "MLT: param " .. name)
  local p = Parameter()
  assert(p:init("MLT_" .. name), "MLT: init " .. name)
  return p
end
local par = {}
par.ENABLE = P(1, "ENABLE", 0)
par.LEAD   = P(2, "LEAD", 1)       -- system id of the leader
par.COUNT  = P(3, "COUNT", 3)      -- drones in the group
par.ROPE   = P(4, "ROPE", 6)       -- rope length, drone to load [m]
par.SPD    = P(5, "SPD", 2)        -- route speed [m/s]
par.ACC    = P(6, "ACC", 0.4)      -- horizontal acceleration [m/s/s]: low = little swing
par.MIN_D  = P(7, "MIN_D", 2.5)    -- closer than this: release (MLT_CRIT) and spread; 1.3 x this: stop
par.ERRM   = P(8, "ERR", 1.5)      -- stop while a drone is further than this from its place [m]
par.GNDB   = P(9, "GNDB", 0)       -- ground at B above the ground at A [m]
par.FINISH = P(10, "END", 0)       -- 0 return to A after the delivery, 1 land around the load at B
par.CHAN   = P(11, "CHAN", -1)     -- -1 Iteragri passes the packets on; >= 0 MAVLink port of a direct drone radio
par.CRIT   = P(12, "CRIT", 1)      -- 1 = drop the load when two drones get closer than MLT_MIN_D

par.BATT   = P(13, "BATT", 25)     -- battery warning [%]
par.LOST   = P(14, "LOST", 60)     -- link gone for this long [s]: set the load down here. 0 = hover on

local my_id = param:get("SYSID_THISMAV") or param:get("MAV_SYSID")

local ld          -- last state from the leader (also filled by the leader itself)
local ofs         -- own offset from the centre {n, e}
local session     -- session the offset belongs to
local released    = false
local took_off    = false
local members     = {}        -- sysid -> last member packet
local L           = { phase = OFF, session = 0 }   -- leader only
local last_send, last_member, last_tlm = 0, 0, 0
local lost_note   = 0
local last_arm    = 0
local auth        = arming:get_aux_auth_id()
local gcs_chan                -- port where Iteragri is heard (HELLO)
local alone                   -- this drone goes on by itself: { down =, slack = }
local part                    -- own share of the load (throttle), average
local my_err      = 0         -- distance from the own place [m]
local climbing    = false
local thr0                    -- own throttle in hover without load
local spread      = 1         -- own copy of ld.spread, changes slowly
local trim        = 0         -- own height correction that shares the load (4 drones) [m]

local function now() return millis():tofloat() end
local function say(sev, text) gcs:send_text(sev, "MLT: " .. text) end
local function is_leader() return par.LEAD:get() == my_id end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

--- a drone (or the leader) not heard for this long counts as missing. Through the GCS packets take two
--- hops and the other drones send only 5 times a second
local function stale_ms() return par.CHAN:get() < 0 and 1000 or 600 end

local function loc(lat, lng)
  local l = Location()
  l:lat(math.floor(lat)); l:lng(math.floor(lng))
  return l
end

local function height()
  local d = ahrs:get_relative_position_D_home()
  return d and -d or 0
end

local function gripper(action)
  gcs:run_command_int(211, { p1 = 1, p2 = action })
end

--------------------------------------------------------------------------------------------------
-- packets

local function tunnel(kind, body)
  local chan = par.CHAN:get() < 0 and gcs_chan or par.CHAN:get()
  if chan < 0 then return end                       -- Iteragri not heard yet
  -- payload_type, target system / component 0 = everyone, length, 128 bytes
  body = body .. string.rep("\0", 128 - #body)
  mavlink:send_chan(math.floor(chan), TUNNEL, string.pack("<I2BBB", kind, 0, 0, 128) .. body)
end

local function send_leader()
  -- also before the start: the others answer to its time stamp, see link delay below
  local s = ld or { session = 0, phase = OFF, count = 0, lat = 0, lng = 0, lat0 = 0, lng0 = 0, h = 0, vn = 0, ve = 0,
                    vh = 0, spread = 1, h0 = 0 }
  tunnel(T_LEADER, string.pack(F_LEADER, s.session, s.phase, s.count, s.release and 1 or 0, 0, 0,
         math.floor(s.lat), math.floor(s.lng), math.floor(s.lat0), math.floor(s.lng0),
         s.h, s.vn, s.ve, s.vh, s.spread, s.h0, s.load or 0, math.floor(now())))
end

local function my_load()
  return thr0 and motors:get_throttle() - thr0 or 0
end

local function self_state()
  local p, v = ahrs:get_location(), ahrs:get_velocity_NED()
  local flags = (arming:is_armed() and 1 or 0) + (vehicle:get_mode() == MODE_GUIDED and 2 or 0)
              + (vehicle:get_likely_flying() and 4 or 0) + (released and 8 or 0) + (took_off and 16 or 0)
              + (ofs and 32 or 0) + (ld and now() - ld.t < stale_ms() and 64 or 0)
  local b = battery:capacity_remaining_pct(0)
  return { session = session or 0, flags = flags, batt = b or 255, lat = p and p:lat() or 0, lng = p and p:lng() or 0,
           h = height(), err = my_err, thr = motors:get_throttle(), load = my_load(),
           vn = v and v:x() or 0, ve = v and v:y() or 0,
           t = now(), ok = p ~= nil }
end

--[[ Link delay. A full telemetry radio does not lose packets, it holds them back for seconds: they keep coming
     but say where the drones were. So their age counts, not when they arrived.
     Leader: a member sends the leader's last time stamp back -> time of the round trip, half of it is the way here.
     Member: the packet that travelled fastest so far gives the difference of the two clocks. ]]
local clock = { stamp = 0, recv = 0 }

local function leader_lag(stamp)
  local d = now() - stamp
  if stamp < clock.stamp - 2000 then clock.least = nil end        -- the leader restarted
  clock.least = math.min(d, clock.least and clock.least + 0.02 or d)
  return d - clock.least
end

local function send_member(m)
  local hold = clock.stamp > 0 and clamp(math.floor(now() - clock.recv), 0, 65535) or 0
  tunnel(T_MEMBER, string.pack(F_MEMBER, m.session, m.flags, m.batt, 0, m.lat, m.lng, m.h, m.err, m.thr, m.load, m.vn, m.ve,
         math.floor(clock.stamp), hold))
end

local command   -- set below

--- The radio to the GCS has to carry the packets above in time. Telemetry that Iteragri does not need for a
--- lift goes out less often or not at all while MLT_ENABLE is 1. { message id, interval [ms], -1 = never }
local THIN = { { 30, 300 }, { 33, 300 }, { 74, 500 }, { 24, 1000 }, { 65, 1000 }, { 36, 1000 }, { 1, 1000 }, { 147, 1000 },
  { 62, 1000 }, { 193, 2000 }, { 241, 2000 }, { 2, 5000 }, { 125, 5000 }, { 42, 1000 }, { 178, -1 }, { 163, -1 }, { 27, -1 },
  { 116, -1 }, { 129, -1 }, { 29, -1 }, { 137, -1 }, { 143, -1 }, { 32, -1 }, { 152, -1 }, { 124, -1 }, { 136, -1 },
  { 168, -1 }, { 11030, -1 } }
local thinned, thin_i = nil, 0

local function thin_out(chan)
  -- a few per call: once a second, all again every few seconds in case the GCS asked for its own rates
  thinned = chan
  for _ = 1, 8 do
    thin_i = thin_i % #THIN + 1
    local ms = THIN[thin_i][2]
    gcs:set_message_interval(chan, THIN[thin_i][1], ms < 0 and -1 or ms * 1000)
  end
end

local function full_telemetry()
  if not thinned then return end
  for _, m in ipairs(THIN) do gcs:set_message_interval(thinned, m[1], 0) end      -- 0 = the usual rate
  thinned = nil
end

local function receive()
  for _ = 1, 12 do
    local msg, chan = mavlink:receive_chan()
    if not msg then return end
    local hdr, at = mav.decode_header(msg)
    if hdr and hdr.msgid == TUNNEL then
      local kind = string.unpack("<I2", msg, at)
      local body = at + 5
      if kind == T_MEMBER then
        local m = { t = now(), ok = true }
        local echo, hold
        m.session, m.flags, m.batt, m.spare, m.lat, m.lng, m.h, m.err, m.thr, m.load, m.vn, m.ve, echo, hold =
            string.unpack(F_MEMBER, msg, body)
        if echo > 0 then
          m.trip = math.max(0, now() - echo - hold)
          m.t = m.t - m.trip * 0.5
        end
        local was = members[hdr.sysid]
        if not was or m.t > was.t or now() - was.t > 2000 then members[hdr.sysid] = m end
      elseif kind == T_LEADER and hdr.sysid == par.LEAD:get() and not is_leader() then
        local s = { t = now() }
        local rel, spare, stamp
        s.session, s.phase, s.count, rel, spare, spare, s.lat, s.lng, s.lat0, s.lng0, s.h, s.vn, s.ve, s.vh, s.spread, s.h0, s.load, stamp =
            string.unpack(F_LEADER, msg, body)
        s.release = rel == 1
        s.t = s.t - leader_lag(stamp)
        if stamp > clock.stamp or stamp < clock.stamp - 2000 then       -- not one that was overtaken
          clock.stamp, clock.recv = stamp, now()
          ld = s
        end
      end
    elseif hdr and hdr.msgid == COMMAND_LONG then
      local ok, m = pcall(mav.decode, msg, { [COMMAND_LONG] = "COMMAND_LONG" })
      if ok and m and m.command == 31011 and m.target_system == my_id and m.param1 < 0.5 then
        gcs_chan = chan
        thin_out(chan)
      elseif ok and m and m.command == 31011 and m.target_system == my_id then
        local res = command(math.floor(m.param1 + 0.5)) and 0 or 2
        mavlink:send_chan(chan, mav.encode("COMMAND_ACK", { command = 31011, result = res, progress = 0,
                          result_param2 = 0, target_system = m.sysid, target_component = m.compid }))
      end
    end
  end
end

--------------------------------------------------------------------------------------------------
-- leader: checks

local function dist(a, b)
  local d = loc(a.lat, a.lng):get_distance_NE(loc(b.lat, b.lng))
  return d:length()
end

--- distance now: the packets are not equally old, each drone is moved on with its speed
local function dist_now(a, b)
  local d = loc(a.lat, a.lng):get_distance_NE(loc(b.lat, b.lng))
  local ta, tb = (now() - a.t) * 0.001, (now() - b.t) * 0.001
  local n, e = d:x() + b.vn * tb - a.vn * ta, d:y() + b.ve * tb - a.ve * ta
  return math.sqrt(n * n + e * e)
end

--- list of drones heard now, smallest distance between two of them
local function group()
  local list, dmin = {}, 1e9
  for id, m in pairs(members) do
    if now() - m.t < stale_ms() and m.ok then
      m.id = id
      list[#list + 1] = m
    end
  end
  for i = 1, #list do
    for k = i + 1, #list do
      -- in flight a drone that is down is not in the way
      local down = L.lost and (L.lost[list[i].id] or L.lost[list[k].id])
      if (L.phase == OFF or L.phase == ARM) or (list[i].flags & list[k].flags & 1 ~= 0 and not down) then
        dmin = math.min(dmin, dist_now(list[i], list[k]))
      end
    end
  end
  return list, dmin
end

local function all(list, bit)
  if #list < par.COUNT:get() then return false end
  for _, m in ipairs(list) do
    if m.flags & bit == 0 then return false end
  end
  return true
end

local function to_phase(p)
  L.phase, L.t = p, now()
  ld.phase = p
  local names = { "arming", "lepas landas", "mengangkat", "di rute", "menurunkan", "melepas", "naik tanpa muatan", "pulang", "mendarat" }
  say(6, p == OFF and "selesai" or names[p])
end

local function read_route()
  local home, wps = ahrs:get_home(), {}
  if not home then return nil end
  for i = 1, mission:num_commands() - 1 do
    local it = mission:get_item(i)
    if it and it:command() == 16 then
      wps[#wps + 1] = { lat = it:x(), lng = it:y(), h = it:z() }
    end
  end
  return wps
end

local function start()
  if L.phase ~= OFF then return false, "sudah berjalan" end
  local n = par.COUNT:get()
  if n < 2 or n > 4 then return false, "MLT_COUNT harus 2 sampai 4" end
  local list, dmin = group()
  if #list ~= n then return false, string.format("terdengar %d dari %d drone", #list, n) end
  local lat, lng = 0, 0
  for _, m in ipairs(list) do
    if m.flags & 1 ~= 0 then return false, "Drone " .. m.id .. " sudah armed" end
    if m.id ~= my_id and (m.trip or 9999) > 1200 then
      return false, string.format("link Drone %d lambat (%.1f dtk)", m.id, (m.trip or 9999) / 1000)
    end
    if m.flags & 8 ~= 0 then return false, "Drone " .. m.id .. ": kunci gripper dulu" end
    lat, lng = lat + m.lat / n, lng + m.lng / n
  end
  -- the load stands in the middle of the drones
  local c, rmin, rmax = { lat = lat, lng = lng }, 1e9, 0
  for _, m in ipairs(list) do
    local r = dist(c, m)
    rmin, rmax = math.min(rmin, r), math.max(rmax, r)
  end
  if dmin < 1.6 * par.MIN_D:get() then return false, string.format("jarak antar drone %.1f m, minimal %.1f m", dmin, 1.6 * par.MIN_D:get()) end
  if rmax > 1.25 * rmin then return false, "drone tidak sama jauh dari muatan" end
  if rmax > 0.7 * par.ROPE:get() then return false, string.format("tali terlalu pendek untuk radius %.1f m", rmax) end
  local wps = read_route()
  if not wps or #wps == 0 then return false, "rute kosong di drone ketua" end
  local taut = math.sqrt(par.ROPE:get() ^ 2 - rmax ^ 2)
  for i, w in ipairs(wps) do
    if w.h < taut + 3 then return false, string.format("titik %d harus lebih tinggi dari %.0f m", i, taut + 3) end
  end
  L = { phase = ARM, session = (L.session + 1 + math.floor(now())) % 65000 + 1, wps = wps, i = 1, taut = taut, t = now(),
        cn = 0, ce = 0, vn = 0, ve = 0, h = 0, vh = 0, why = W.NONE, low = {}, lost = {} }
  ld = { session = L.session, phase = ARM, count = n, release = false, lat = lat, lng = lng, lat0 = lat, lng0 = lng,
         h = 0, vn = 0, ve = 0, vh = 0, spread = 1, h0 = math.max(1.5, 0.55 * taut), t = now() }
  say(6, string.format("%d drone, radius %.1f m, tegang di %.1f m", n, rmax, taut))
  return true
end

function command(a)
  local ok, why = false, "tidak bisa sekarang"
  local flying = L.phase >= TAKEOFF and L.phase <= BACK
  if not is_leader() or par.ENABLE:get() < 1 then
    why = "bukan drone ketua / MLT_ENABLE 0"
  elseif a == 1 then
    ok, why = start()
  elseif a == 2 and flying then
    L.pause, ok = true, true
  elseif a == 3 and flying then
    L.pause, ok = false, true
  elseif a == 4 and (L.phase == ROUTE or L.phase == LIFT) then
    L.here, L.pause, L.settle, ok = true, false, nil, true
    to_phase(LOWER)
  elseif a == 5 and L.phase == ROUTE then
    -- the points already flown, backwards, then A
    local back = {}
    for i = L.i - 1, 1, -1 do back[#back + 1] = L.wps[i] end
    back[#back + 1] = { lat = ld.lat0, lng = ld.lng0, h = math.max(L.h, L.wps[1].h) }
    L.wps, L.i, L.home, L.pause, ok = back, 1, true, false, true
  elseif a == 6 and L.phase ~= OFF then
    ld.release, ok = true, true
    if L.phase == ARM then
      to_phase(OFF)
    elseif L.phase <= LOWER then
      L.after = now()
      to_phase(RELEASE)
    end
  end
  if not ok then say(4, "ditolak: " .. (why or "")) end
  return ok
end

--------------------------------------------------------------------------------------------------
-- leader: moving the centre

--- one step towards lat/lng (nil = stay) and height h with vertical speed limit vz; true when there
local function move(dt, stop, lat, lng, h, vz)
  local here = loc(ld.lat0, ld.lng0)
  local wn, we, left = 0, 0, 0
  if lat then
    local d = here:get_distance_NE(loc(lat, lng))
    local dn, de = d:x() - L.cn, d:y() - L.ce
    left = math.sqrt(dn * dn + de * de)
    if left > 0.02 and not stop then
      local v = math.min(par.SPD:get(), math.sqrt(2 * 0.7 * par.ACC:get() * left), left / 0.5)
      wn, we = dn / left * v, de / left * v
    end
  end
  -- change of speed limited to MLT_ACC
  local an, ae = wn - L.vn, we - L.ve
  local a, amax = math.sqrt(an * an + ae * ae), par.ACC:get() * dt
  local k = a > amax and amax / a or 1
  L.vn, L.ve = L.vn + an * k, L.ve + ae * k
  local dh = h - L.h
  local wz = stop and 0 or clamp(dh / 0.8, -vz, vz)
  L.vh = L.vh + clamp(wz - L.vh, -ACC_Z * dt, ACC_Z * dt)
  L.cn, L.ce, L.h = L.cn + L.vn * dt, L.ce + L.ve * dt, L.h + L.vh * dt
  here:offset(L.cn, L.ce)
  ld.lat, ld.lng, ld.h, ld.vn, ld.ve, ld.vh = here:lat(), here:lng(), L.h, L.vn, L.ve, L.vh
  return left < 0.5 and math.abs(dh) < 0.25
end

local function total_load(list)
  local sum = 0
  for _, m in ipairs(list) do sum = sum + m.load end
  return sum
end

--- The drones together are back near their throttle without load: the load stands on the ground
local function load_down(list)
  if L.blind then                                   -- link lost: only the drones that are heard
    local was = 0
    for _, m in ipairs(list) do was = was + (L.part and L.part[m.id] or 0) end
    return total_load(list) < 0.3 * was
  end
  return #list >= par.COUNT:get() and L.load and total_load(list) < 0.3 * L.load
end

--- load = throttle above the hover without load. Averages of each drone and of all together
local function average(list, k)
  if #list < par.COUNT:get() then return end          -- a part of the drones says nothing about the load
  L.part = L.part or {}
  for _, m in ipairs(list) do
    local a = L.part[m.id]
    L.part[m.id] = a and a + (m.load - a) * k or m.load
  end
  local sum = total_load(list)
  L.load = L.load and L.load + (sum - L.load) * k or sum
end

local function lead(dt)
  local p = L.phase
  if p == OFF then return end
  ld.t = now()
  local list, dmin = group()
  L.dmin, L.n = dmin, #list
  local t = now() - L.t

  if p == ARM then
    if all(list, 1) and all(list, 32) then
      to_phase(TAKEOFF)
    elseif t > 15000 then
      say(3, "ada drone yang tidak mau arm: dibatalkan")
      to_phase(OFF)          -- drones that did arm disarm again (see follow)
    end
    return
  end

  -- why the centre must stop
  local why, who = L.pause and W.PAUSE or W.NONE, nil
  if #list < par.COUNT:get() then
    why = W.LINK
  elseif p < LAND then
    for _, m in ipairs(list) do
      if m.flags & 64 == 0 then why, who = W.LINK, m.id      -- heard, but does not hear the leader
      elseif m.flags & 3 ~= 3 then why, who = W.MODE, m.id
      elseif p > TAKEOFF and m.err > par.ERRM:get() and why == W.NONE then why, who = W.FAR, m.id end
    end
  end
  -- without the load the others do not wait for ever for a drone that is lost or flown by its pilot
  if p >= RELEASE and (why == W.LINK or why == W.MODE or why == W.FAR) then
    L.alone = (L.alone or 0) + dt
    if L.alone > 10 then
      why = W.NONE
      -- the missing drone may still hover at its place: go over it, not through it
      if not L.extra then L.extra, L.rise = 6, L.h + 6 end
    end
  end
  -- link lost for long: the drones on the other side count too and do the same now
  L.gone = why == W.LINK and (L.gone or stale_ms() * 0.001) + dt or nil
  if par.LOST:get() > 0 and L.gone and L.gone > par.LOST:get() and not L.blind then
    -- nothing on the ropes yet, or a practice flight without a load: simply land
    if p == TAKEOFF or (p <= LOWER and L.load and L.load < 0.015 * par.COUNT:get()) then
      say(3, "link putus lama: mendarat")
      to_phase(LAND)
      return
    elseif p >= LIFT and p <= LOWER then
      say(2, "link putus lama: MENURUNKAN MUATAN DI SINI")
      L.blind, L.here, L.settle, L.pause = true, true, -SETTLE_MS, false
      if p ~= LOWER then to_phase(LOWER) end
      p = LOWER
    end
  end
  if L.blind and why == W.LINK then why = W.NONE end
  -- a late radio makes drones look closer than they are. They stood at least 1.6 x MLT_MIN_D apart, so when
  -- they really are close, one of them must be off its place (measured by the drone itself)
  local off = 0
  for _, m in ipairs(list) do off = L.lost[m.id] and off or math.max(off, m.err) end
  if p > TAKEOFF and p < LAND and dmin < 1.3 * par.MIN_D:get() and off > 0.14 * par.MIN_D:get() then why, who = W.CLOSE, nil end

  -- emergencies: seen for 0.3 s, a single odd packet is not enough
  local bad
  L.falls = nil
  if p > TAKEOFF and p < LAND and ld.spread == 1 then
    if dmin < par.MIN_D:get() and off > 0.28 * par.MIN_D:get() then bad = string.format("DRONE TERLALU DEKAT (%.1f m)", dmin) end
    if p <= LOWER then
      for _, m in ipairs(list) do
        if m.flags & 1 == 0 then bad, L.falls = string.format("DRONE %d MATI", m.id), m.id
        elseif m.flags & 2 ~= 0 and m.h < ld.h - 3 then bad, L.falls = string.format("DRONE %d JATUH", m.id), m.id end
      end
    end
  end
  L.bad = bad and (L.bad or 0) + dt or 0
  if L.bad > 0.3 then
    say(2, bad)
    if L.falls then L.lost[L.falls] = true end
    ld.spread = 1.4
    if par.CRIT:get() > 0 and p <= LOWER then
      ld.release, L.after = true, now()
      say(2, "MUATAN DILEPAS SEMUA DRONE")
      to_phase(RELEASE)
      p = RELEASE
    end
  end

  -- go on only when all has been well for a second
  L.well = why == W.NONE and (L.well or 1) + dt or 0
  if why == W.NONE and L.well < 1 then why = L.why end
  if why ~= L.why then
    L.why = why
    if why ~= W.NONE then
      say(4, "berhenti: " .. (who and string.format("Drone %d ", who) or "") .. WHY[why])
    else
      say(6, "lanjut")
    end
  end
  for _, m in ipairs(list) do
    if m.batt < par.BATT:get() and not L.low[m.id] then
      L.low[m.id] = true
      say(3, string.format("baterai Drone %d tinggal %d %%", m.id, m.batt))
    end
  end
  local stop = why ~= W.NONE
  -- a drone is missing: its load is not known, the share is what it was
  ld.load = (#list < par.COUNT:get() and L.load) and L.load / par.COUNT:get() or total_load(list) / #list

  if p == TAKEOFF then
    L.h = ld.h0
    ld.h = L.h
    if all(list, 16) and t > 4000 then
      L.hover = (L.hover or 0) + dt
      if L.hover > 3 and not stop then to_phase(LIFT) end
    end
  elseif p == LIFT then
    if move(dt, stop, nil, nil, L.taut + 1.5, V_TENSION) then
      -- hang still for a moment, then: does every rope carry its part?
      average(list, 0.03)
      L.hang = (L.hang or 0) + dt
      if L.hang > 3 and not L.weighed then
        L.weighed = true
        if L.load < 0.015 * #list then say(4, "tidak ada muatan di tali") end
        for _, m in ipairs(list) do
          if L.part[m.id] < 0.015 or L.part[m.id] < 0.3 * L.load / #list then
            L.pause = true
            say(3, string.format("tali Drone %d tidak memikul beban", m.id))
          end
        end
      elseif L.weighed and not stop then
        to_phase(ROUTE)
      end
    end
  elseif p == ROUTE then
    average(list, 0.005)
    local w = L.wps[L.i]
    if move(dt, stop, w.lat, w.lng, w.h, V_UP) then
      if L.i < #L.wps then L.i = L.i + 1 else L.settle = nil to_phase(LOWER) end
    end
  elseif p == LOWER then
    L.settle = L.settle or now()
    local w = L.wps[#L.wps]
    local ground                             -- not known when the load is set down on the way
    if not L.here then ground = L.home and 0 or par.GNDB:get() end
    if L.down and L.blind and L.load and not load_down(list) and total_load(list) > 0.6 * L.load * #list / par.COUNT:get() then
      L.down, L.touch = nil, 0                -- the load hangs on the rope again: it was only a swing
    end
    if L.down then
      if move(dt, stop, nil, nil, L.down - (L.taut - ld.h0), V_TENSION) then
        ld.release, L.after = true, now()
        to_phase(RELEASE)
      end
    elseif now() - L.settle < SETTLE_MS then
      move(dt, stop, not L.here and w.lat or nil, w.lng, L.h, V_DN)
    else
      -- slow near the expected ground, all the way down when it is not known
      local slow = not ground or L.h < ground + L.taut + 5
      move(dt, stop, not L.here and w.lat or nil, w.lng, L.h - 5, slow and V_TENSION or V_DN)
      -- practice flight without a load: down to where the load would stand
      local empty = L.load and L.load < 0.015 * #list
      if (empty and L.h < (ground or 0) + L.taut) or (not empty and load_down(list)) then
        L.touch = (L.touch or 0) + dt
        if L.touch > (L.blind and 1.5 or 0.7) then
          L.down = L.h
          say(6, string.format("muatan di tanah (tinggi drone %.1f m)", L.h))
        end
      else
        L.touch = 0
      end
      -- the load should have been down long ago: ask the operator, once
      if ground and L.h < ground + 0.5 * L.taut and not L.asked then
        L.pause, L.asked = true, true
        say(3, "tanah tidak terdeteksi: periksa muatan")
      end
    end
  elseif p == RELEASE then
    move(dt, true, nil, nil, L.h, V_DN)
    if (all(list, 8) and now() - L.after > 2000) or now() - L.after > 10000 then
      to_phase(CLIMB)
    end
  elseif p == CLIMB then
    local top = math.max(L.wps[#L.wps].h, L.h)
    L.top2 = L.top2 or top
    if L.blind or (par.FINISH:get() > 0 and not L.home and ld.spread == 1) then
      to_phase(LAND)
    elseif L.rise then
      if move(dt, stop, nil, nil, L.rise, V_UP) then L.rise, L.top2 = nil, math.max(L.top2, L.h) end
    elseif move(dt, stop, nil, nil, L.top2, V_UP) then
      if L.home then to_phase(LAND) else to_phase(BACK) end
    end
  elseif p == BACK then
    local w = L.i > 1 and L.wps[L.i - 1] or { lat = ld.lat0, lng = ld.lng0, h = L.top2 }
    if L.rise then
      if move(dt, stop, nil, nil, L.rise, V_UP) then L.rise = nil end
    elseif move(dt, stop, w.lat, w.lng, math.max(w.h, L.extra and L.h or 0), V_UP) then
      if L.i > 1 then L.i = L.i - 1 else to_phase(LAND) end
    end
  elseif p == LAND then
    local up = false
    for _, m in ipairs(list) do up = up or (m.flags & 1 ~= 0 and not L.lost[m.id]) end
    if not up and t > 5000 then to_phase(OFF) end
  end
end

--------------------------------------------------------------------------------------------------
-- every drone: hold the place next to the centre

local F        -- own copy of the centre: n, e from A, height, and its speed

--- One step of the own centre. It follows the leader's, but a jump (packets were missing) is made up
--- slowly, and without packets it brakes just as the leader does when it misses a drone
local function own_centre(dt, age)
  if alone then
    -- the link is gone: straight down, stop when the ropes are slack
    local want = alone.slack and F.h <= alone.slack and 0 or -V_TENSION
    F.vn, F.ve, F.away = 0, 0, 0
    F.vh = F.vh + clamp(want - F.vh, -ACC_Z * dt, ACC_Z * dt)
    F.h = F.h + F.vh * dt
  elseif age < stale_ms() * 0.001 - 0.1 then
    local d = loc(ld.lat0, ld.lng0):get_distance_NE(loc(ld.lat, ld.lng))
    local n, e, h = d:x() + ld.vn * age, d:y() + ld.ve * age, ld.h + ld.vh * age
    if not F then F = { n = n, e = e, h = h } end
    F.vn, F.ve, F.vh = ld.vn, ld.ve, ld.vh
    local dn, de = n - F.n - F.vn * dt, e - F.e - F.ve * dt
    local left = math.sqrt(dn * dn + de * de)
    local k = left > 0 and math.min(1, 0.6 * dt / left) or 0
    F.n, F.e = F.n + F.vn * dt + dn * k, F.e + F.ve * dt + de * k
    F.h = F.h + F.vh * dt + clamp(h - F.h - F.vh * dt, -0.6 * dt, 0.6 * dt)
    F.away = math.max(left, math.abs(h - F.h))
  elseif F then
    local v = math.sqrt(F.vn ^ 2 + F.ve ^ 2)
    local k = v > 0 and math.max(0, v - par.ACC:get() * dt) / v or 0
    F.vn, F.ve = F.vn * k, F.ve * k
    F.vh = F.vh - clamp(F.vh, -ACC_Z * dt, ACC_Z * dt)
    F.n, F.e, F.h, F.away = F.n + F.vn * dt, F.e + F.ve * dt, F.h + F.vh * dt, 0
  end
end

--- The leader has not been heard for MLT_LOST seconds. Returns true when there is nothing left to hold
local function by_myself(dt, p)
  if p <= TAKEOFF or (not alone and p <= LOWER and part and part < 0.015) then
    say(3, "link putus lama: mendarat")
    vehicle:set_mode(MODE_LAND)
    return true
  elseif p >= RELEASE or released and not alone then
    say(3, "link putus lama: RTL")
    vehicle:set_mode(MODE_RTL)
    return true
  end
  if not alone then
    alone = { touch = 0 }
    say(2, "link putus lama: MENURUNKAN MUATAN DI SINI")
  end
  if not alone.slack then
    alone.touch = my_load() < 0.3 * (part or 0) and alone.touch + dt or 0
    if alone.touch > 1.5 then
      local taut = math.sqrt(math.max(0, par.ROPE:get() ^ 2 - ofs[1] ^ 2 - ofs[2] ^ 2))
      alone.slack = F.h - (taut - ld.h0)
    end
  elseif not released and my_load() > 0.6 * (part or 1) then
    alone.slack, alone.touch = nil, 0         -- the load hangs on the rope again: it was only a swing
  elseif F.h <= alone.slack and not released then
    released, alone.t = true, now()
    gripper(0)
  elseif released and now() - alone.t > 2000 then
    vehicle:set_mode(MODE_LAND)
    return true
  end
  return false
end

local function follow(dt)
  my_err = 0
  if not ld or ld.phase == OFF then
    if ofs and arming:is_armed() and not took_off then arming:disarm() end    -- start was cancelled
    ofs, took_off, climbing, session = nil, false, false, nil
    return
  end
  if session ~= ld.session then
    if ld.phase ~= ARM then return end                -- joined too late: not part of this flight
    local p = ahrs:get_location()
    if not p then return end
    local d = loc(ld.lat0, ld.lng0):get_distance_NE(p)
    ofs, session, took_off, released = { d:x(), d:y() }, ld.session, false, false
    thr0, trim, spread, F, alone, part = nil, 0, 1, nil, nil, nil
  end
  if ld.release and not released then
    released = true
    gripper(0)
  end
  local p = ld.phase
  if p == ARM then
    if vehicle:get_mode() ~= MODE_GUIDED then vehicle:set_mode(MODE_GUIDED) end
    if not arming:is_armed() and now() - last_arm > 3000 then
      last_arm = now()
      arming:arm()
    end
    return
  end
  if not arming:is_armed() then return end
  if p == LAND then
    if vehicle:get_mode() == MODE_GUIDED then vehicle:set_mode(MODE_LAND) end
    return
  end
  if vehicle:get_mode() ~= MODE_GUIDED then return end  -- the pilot has this drone

  local age = (now() - ld.t) * 0.001
  if age > 2 and now() - lost_note > 15000 then
    lost_note = now()
    say(3, "tidak mendengar drone ketua")
  end
  if age < 1 and alone and not released and not alone.slack then alone = nil end      -- the leader is back
  if alone or (par.LOST:get() > 0 and age > par.LOST:get()) then
    if by_myself(dt, p) then return end
  end
  if p == TAKEOFF and not took_off then
    if not climbing then climbing = vehicle:start_takeoff(ld.h0) end
    if height() > ld.h0 - 0.3 then took_off, climbing = true, false end
    return
  end

  if p == TAKEOFF then            -- hovering without load
    local thr = motors:get_throttle()
    thr0 = thr0 and thr0 + (thr - thr0) * 0.05 or thr
  end
  -- 4 ropes: a few centimetres of height decide who carries the load, two drones could end up with all
  -- of it. A drone that carries more than the average goes down a little
  if ld.count > 3 and p >= LIFT and p <= LOWER and not released then
    -- ld.load: average of all, from the leader. Without the leader: keep the own share as it was
    local share = ld.load
    if age > stale_ms() * 0.001 then share = part end
    if share and not (alone and alone.slack) then
      -- gentle near the average (a tight rope is stiff), quick when a rope is slack or carries double:
      -- without RTK the drones wander by metres and the heights have to follow
      local d = clamp(share - my_load(), -0.15, 0.15)
      local more = d > 0.05 and d - 0.05 or d < -0.05 and d + 0.05 or 0
      trim = clamp(trim + (d * SHARE + more * SHARE_FAR) * dt, -1.5, 1.5)
    end
  elseif p > LOWER then
    trim = 0
  end

  if p == ROUTE then part = part and part + (my_load() - part) * 0.005 or my_load() end

  own_centre(dt, age)
  local origin = ahrs:get_origin()
  local me, down = ahrs:get_relative_position_NED_origin(), ahrs:get_relative_position_D_home()
  if not F or not origin or not me or not down then return end
  local a = origin:get_distance_NE(loc(ld.lat0, ld.lng0))
  spread = spread + clamp(ld.spread - spread, -0.2 * dt, 0.2 * dt)
  local pos, vel = Vector3f(), Vector3f()
  pos:x(a:x() + F.n + ofs[1] * spread)
  pos:y(a:y() + F.e + ofs[2] * spread)
  pos:z(me:z() - down - F.h - trim)          -- height above own home, in the frame of the origin
  vel:x(F.vn); vel:y(F.ve); vel:z(-F.vh)
  vehicle:set_target_posvel_NED(pos, vel)
  local e = me - pos
  my_err = e:length() + F.away
end

--------------------------------------------------------------------------------------------------

local last = now()
local function step()
  receive()
  if par.ENABLE:get() < 1 then
    if auth then arming:set_aux_auth_passed(auth) end
    ld, L.phase = nil, OFF
    full_telemetry()
    return
  end
  local dt = clamp((now() - last) * 0.001, 0, 0.2)
  last = now()
  -- roped to the load: no take off alone. Only a multi-lift start arms this drone
  if auth then
    if ld and ld.phase ~= OFF then
      arming:set_aux_auth_passed(auth)
    else
      arming:set_aux_auth_failed(auth, "multi-lift aktif")
    end
  end
  -- gripper locked by the operator before the flight: a new load
  if not arming:is_armed() and (not ld or ld.phase == OFF) then released = false end
  local me = self_state()
  members[my_id] = me
  if is_leader() then lead(dt) end
  follow(dt)
  if now() - last_send >= SEND_MS then
    last_send = now()
    if is_leader() then send_leader() end
    if par.CHAN:get() >= 0 or now() - last_member >= 2 * SEND_MS then
      last_member = now()
      send_member(self_state())
    end
  end
  if now() - last_tlm >= TLM_MS then
    last_tlm = now()
    if is_leader() then
      local list, dmin = group()
      gcs:send_named_float("ML_PH", L.phase)
      gcs:send_named_float("ML_WHY", L.why or 0)
      gcs:send_named_float("ML_DM", #list > 1 and dmin or -1)
      gcs:send_named_float("ML_N", #list)
      gcs:send_named_float("ML_WP", L.i or 0)
    end
    gcs:send_named_float("ML_ER", my_err)
    gcs:send_named_float("ML_TH", me.thr)
  end
end

mavlink:init(20, 2)
mavlink:register_rx_msgid(TUNNEL)
mavlink:register_rx_msgid(COMMAND_LONG)
mavlink:block_command(31011)
say(6, "script multi-lift v1.3 jalan")

local function update()
  local ok, err = pcall(step)
  if not ok then say(2, tostring(err)) return update, 1000 end
  return update, LOOP_MS
end
return update()
