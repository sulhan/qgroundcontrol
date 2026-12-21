#!/usr/bin/env python3
"""
Flight simulation of fc/scripts/iteragri_agri.lua with AGR_DUMMY = 2 (SITL dummy sensors) over
real spray missions made by the Iteragri spray planner (fixtures/mission_1ha*.json, 1 ha;
fixtures/mission_5ha_obst_3m.json, 5 ha / 375 items).

    pip install lupa
    python3 fc/test/test_flight_sim.py          (all cases)
    python3 fc/test/test_flight_sim.py "5 ha"   (cases whose file or label contains the text)

A small ArduCopter model flies the mission like AP_Mission does (DO commands run when the NAV
before them is reached), RTL climbs / returns / lands / disarms, GUIDED takes off and flies to a
target. The GCS answers every "Siap lanjut" with RESUME after a few seconds. Checked:
  - the whole field is sprayed, with several refills (small tank), and the mission completes,
  - every refill returns home, lands, and resumes at the breakpoint (no lane skipped),
  - the script never stops: each update stays inside ArduPilot's instruction budget
    (SCR_VM_I_COUNT, default 10000), measured with a Lua count hook, also for a large mission
    (v1.0-v1.2 read the whole mission in one update: ~11500 instructions at 375 items), and
    memory stays flat.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from apmock import Sim  # noqa: E402

AUTO, GUIDED, LOITER, RTL, LAND, BRAKE = 3, 4, 5, 6, 9, 17
NAV_WAYPOINT, NAV_RTL, NAV_TAKEOFF, DO_CHANGE_SPEED, DO_SPRAYER = 16, 20, 22, 178, 216
M_PER_DEG = 111320.0          # same scale as the mock's Location:get_distance
SCR_VM_I_COUNT = 10000        # ArduPilot default instructions per script run

failures = []


def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond:
        failures.append(msg)


class Copter:
    """Minimal ArduCopter: AUTO mission, RTL + land + disarm, GUIDED takeoff / goto, BRAKE."""

    def __init__(self, sim, cmds, spray_alt=3.0, home=(-20.0, -20.0)):
        self.sim, self.g = sim, sim.g
        self.home = home
        self.x, self.y, self.z = home[0], home[1], 0.0
        self.speed = 5.0
        self.wp_speed = 5.0
        self.spray_on = False
        self.rtl_phase = None
        self.disarm_at = None
        self.last_t = 0.0
        self.moving = False
        self.prev_mode = None
        self.auto_entries = []
        self.sprayed_m = 0.0            # distance flown with the sprayer on, on spray legs
        self.spray_by_leg = {}          # nav index -> metres sprayed while flying TO that index
        # mission: index 0 = home, then takeoff, the planner commands, RTL
        items = [{"cmd": NAV_TAKEOFF, "p1": 0, "x": home[0], "y": home[1], "alt": spray_alt}]
        for c in cmds:
            if c["t"] == "wp":
                items.append({"cmd": NAV_WAYPOINT, "p1": 0, "x": c["x"], "y": c["y"], "alt": spray_alt})
            elif c["t"] == "speed":
                items.append({"cmd": DO_CHANGE_SPEED, "p1": 1, "x": 0, "y": 0, "alt": 0})
            else:
                items.append({"cmd": DO_SPRAYER, "p1": 1 if c["t"] == "on" else 0, "x": 0, "y": 0, "alt": 0})
        items.append({"cmd": NAV_RTL, "p1": 0, "x": 0, "y": 0, "alt": 0})
        self.items = items
        self.g.HOME.la = -7.0 + home[1] / M_PER_DEG
        self.g.HOME.lo = 110.0 + home[0] / M_PER_DEG
        M = self.g.M
        for i, it in enumerate(items, start=1):
            M["items"][i] = self.sim.L.table_from(it)
        self.spray_legs = {i for i in range(1, len(items) + 1) if self._leg_sprayed(i)}
        self.sync()

    # ------------------------------------------------------------ mission helpers
    def _leg_sprayed(self, nav):
        """True when the leg flown TO item `nav` has the sprayer on (planner intent)."""
        if self.items[nav - 1]["cmd"] != NAV_WAYPOINT:
            return False
        on = False
        for it in self.items[:nav - 1]:
            if it["cmd"] == DO_SPRAYER:
                on = it["p1"] >= 0.5
        return on

    def item(self, idx):
        return self.items[idx - 1]

    def advance(self, from_idx):
        """AP_Mission: run DO commands after `from_idx`, return the next NAV index (or None)."""
        i = from_idx + 1
        while i <= len(self.items):
            it = self.item(i)
            if it["cmd"] == DO_SPRAYER:
                self.spray_on = it["p1"] >= 0.5
            elif it["cmd"] == DO_CHANGE_SPEED:
                pass
            else:
                return i
            i += 1
        return None

    # ------------------------------------------------------------ model
    def sync(self):
        V = self.g.V
        V.lat = -7.0 + self.y / M_PER_DEG
        V.lng = 110.0 + self.x / M_PER_DEG
        V.alt = self.z
        V.gs = self.speed if self.moving else 0.0
        V.flying = self.z > 0.3

    def move_to(self, tx, ty, tz, dt, hspeed):
        dx, dy = tx - self.x, ty - self.y
        d = math.hypot(dx, dy)
        step = hspeed * dt
        self.moving = d > 0.05
        if d <= step:
            self.x, self.y = tx, ty
            moved = d
        else:
            self.x += dx / d * step
            self.y += dy / d * step
            moved = step
        # vertical 2 m/s
        dz = tz - self.z
        self.z += max(-2 * dt, min(2 * dt, dz))
        return moved, math.hypot(tx - self.x, ty - self.y) < 0.3 and abs(tz - self.z) < 0.3

    def step(self, sim):
        g = self.g
        t = g.T.now / 1000.0
        dt = t - self.last_t
        self.last_t = t
        if dt <= 0:
            return
        V, M = g.V, g.M
        self.moving = False

        # mode change handling
        mode = V.mode
        if mode != AUTO and M.state == 1:
            M.state = 0                     # ModeAuto::exit() stops the mission
        in_rtl = mode == RTL or (mode == AUTO and M.state == 1 and self.item(M.nav)["cmd"] == NAV_RTL)
        if not in_rtl and self.rtl_phase != "landed":
            self.rtl_phase = None
        if mode not in (RTL, AUTO):
            self.rtl_phase = None
        # battery: ArduPilot monitor counts mAh against BATT_CAPACITY 3300 even though SITL's
        # simulated battery is unlimited; ~15 A while armed
        if V.armed:
            g.BATT.pct = max(0.0, g.BATT.pct - 15.0 * dt / 3600.0 / 3.3 * 100.0)
        # mode entry: remember where AUTO continues
        if mode == AUTO and self.prev_mode != AUTO and self.prev_mode is not None:
            self.auto_entries.append(int(M.nav))
        self.prev_mode = mode

        if not V.armed:
            self.z = 0.0
            self.sync()
            return

        if mode == AUTO:
            if M.state != 1:
                if M.state == 2:
                    pass                    # complete: stay
                else:
                    M.state = 1
                    if M.nav < 1:
                        M.nav = 1
            if M.state == 1:
                it = self.item(M.nav)
                if it["cmd"] == NAV_TAKEOFF:
                    _, done = self.move_to(self.x, self.y, it["alt"], dt, 0)
                    if done:
                        nxt = self.advance(M.nav)
                        M.nav = nxt if nxt else M.nav
                elif it["cmd"] == NAV_WAYPOINT:
                    moved, done = self.move_to(it["x"], it["y"], it["alt"], dt, self.wp_speed)
                    if self.spray_on and M.nav in self.spray_legs:
                        self.sprayed_m += moved
                        self.spray_by_leg[M.nav] = self.spray_by_leg.get(M.nav, 0) + moved
                    if done:
                        nxt = self.advance(M.nav)
                        if nxt is None:
                            M.state = 2
                        else:
                            M.nav = nxt
                elif it["cmd"] == NAV_RTL:
                    self.rtl(dt)
                    if self.z <= 0.0:
                        M.state = 2
        elif mode == RTL:
            self.spray_on = False
            self.rtl(dt)
        elif mode == GUIDED:
            if V.takeoff is not None and self.z < V.takeoff - 0.2 and V.target is None:
                self.move_to(self.x, self.y, V.takeoff, dt, 0)
            elif V.target is not None:
                tgt = V.target
                tx = (tgt.lo - 110.0) * M_PER_DEG
                ty = (tgt.la + 7.0) * M_PER_DEG
                self.move_to(tx, ty, tgt.al, dt, 5.0)
        elif mode in (BRAKE, LOITER):
            pass

        # landed: auto disarm after 2 s
        if self.z <= 0.0 and mode in (RTL, AUTO, LAND) and (self.rtl_phase == "landed" or M.state == 2):
            if self.disarm_at is None:
                self.disarm_at = t + 2.0
            elif t >= self.disarm_at:
                V.armed = False
                self.disarm_at = None
        self.sync()

    def rtl(self, dt):
        hx, hy = self.home
        if self.rtl_phase is None:
            self.rtl_phase = "climb"
        if self.rtl_phase == "climb":
            _, done = self.move_to(self.x, self.y, 15.0, dt, 0)
            if done:
                self.rtl_phase = "return"
        elif self.rtl_phase == "return":
            _, done = self.move_to(hx, hy, 15.0, dt, 7.0)
            if done:
                self.rtl_phase = "land"
        elif self.rtl_phase == "land":
            self.z = max(0.0, self.z - 1.0 * dt)
            if self.z <= 0.0:
                self.rtl_phase = "landed"


def boot(params):
    """A fresh FC: new Lua state running the script, with an instruction counter."""
    sim = Sim(params)
    sim.g.BATT.pct = 100
    # instruction counter: a count hook every 100 VM instructions, reset before each update
    sim.L.execute("""
        ICOUNT, ICOUNT_MAX = 0, 0
        function _icount_hook() ICOUNT = ICOUNT + 100 end
    """)
    wrap_fn = sim.L.eval("""
        function(fn)
            ICOUNT = 0
            debug.sethook(_icount_hook, "", 100)
            local a, b = fn()
            debug.sethook()
            if ICOUNT > ICOUNT_MAX then ICOUNT_MAX = ICOUNT end
            return a, b
        end""")
    return sim, sim.g, wrap_fn


def fly(fixture, tank_l, max_minutes=60, extra=None, reboot_at_refill=False):
    data = json.load(open(os.path.join(HERE, "fixtures", fixture)))
    params = {"AGR_DUMMY": 2, "AGR_TANK_L": tank_l, "AGR_REFILL_S": 10}
    params.update(extra or {})
    sim, g, wrap_fn = boot(params)
    copter = Copter(sim, data["cmds"])
    g.V.armed = True
    g.V.mode = AUTO               # pilot starts the mission in AUTO
    g.M.nav = 1
    rebooted, restored_text, max_instr_before = False, [], 0

    states, breakpoints, denied = [], [], 0
    ready_since, last_state, n_cmds, n_updates, mem = None, None, 0, 0, []
    end_t = max_minutes * 60 * 1000
    while g.T.now < end_t:
        g.T.now = max(sim.next_t, g.T.now)
        copter.step(sim)
        fn, delay = wrap_fn(sim.fn)
        sim.fn, sim.next_t = fn, g.T.now + delay
        n_updates += 1
        # the script's own sprayer commands (gcs:run_command_int DO_SPRAYER) drive the sprayer too
        while n_cmds < len(g.CMDS):
            n_cmds += 1
            c = g.CMDS[n_cmds]
            if c["cmd"] == DO_SPRAYER:
                copter.spray_on = c["p1"] >= 0.5
        st = int(g.NF["AG_STATE"]) if g.NF["AG_STATE"] is not None else -1
        if st != last_state:
            states.append((round(g.T.now / 1000), st))
            if st == 4:
                breakpoints.append(int(g.NF["AG_BKWP"]))
            last_state = st
            if st == 5 and reboot_at_refill and not rebooted:
                # battery swap: the FC power-cycles; only saved parameters and the mission remain
                rebooted = True
                max_instr_before = int(g.ICOUNT_MAX)
                saved = {k: v for k, v in g.P.items()}
                now = g.T.now
                old = copter
                sim, g, wrap_fn = boot(saved)
                g.T.now = now
                sim.next_t = now + 1000
                copter = Copter(sim, data["cmds"])
                copter.sprayed_m, copter.spray_by_leg = old.sprayed_m, old.spray_by_leg
                copter.auto_entries, copter.last_t = old.auto_entries, now / 1000
                copter.prev_mode = 6
                g.V.mode = 6                     # the FC comes back in its default mode, disarmed
                n_cmds = 0
                last_state = None
                continue
        # GCS: press "Lanjut semprot" 5 s after "Siap lanjut" (and again every 5 s if refused)
        if st == 6:
            if ready_since is None:
                ready_since = g.T.now
            elif g.T.now - ready_since > 5000:
                if sim.command(1) != 0:
                    denied += 1
                ready_since = None
        else:
            ready_since = None
        if n_updates % 600 == 0:
            mem.append(sim.L.eval("collectgarbage('count')"))
        if g.M.state == 2 and not g.V.armed and st == 8:
            break
    if rebooted:
        restored_text = [t for t in sim.texts() if "dipulihkan" in t]
    errors = [t for t in sim.texts() if "error" in t.lower() or "Exceeded" in t]
    warnings = sorted({t for t in sim.texts() if "ditolak" in t or "gagal" in t})
    return dict(data=data, copter=copter, states=states, breakpoints=breakpoints, denied=denied,
                max_instr=max(int(g.ICOUNT_MAX), max_instr_before), mem=mem, done=(g.M.state == 2), t=g.T.now / 1000,
                restored=restored_text, bk_param=float(g.P["AGR_BK_IDX"]),
                errors=errors, warnings=warnings, final_state=last_state,
                paused=sum(1 for _, st in states if st == 2))


CASES = [
    ("mission_1ha.json", 6, None, False, "1 ha, 5 m swath", 60),
    ("mission_1ha_obst_3m.json", 4, None, False, "1 ha + pole, 3 m swath", 60),
    ("mission_1ha.json", 6, {"AGR_OBST_ACT": 1}, False, "1 ha, AGR_OBST_ACT = 1 (SITL dummy obstacle)", 60),
    ("mission_1ha.json", 6, None, True, "1 ha, FC restarted at the first refill (battery swap)", 60),
    # v1.0-v1.2 read the whole mission in one update: ~11500 instructions here, over the budget
    ("mission_5ha_obst_3m.json", 20, None, False, "5 ha + 2 poles, 3 m swath (375 items: CPU budget per update)", 180),
]
only = [c for c in CASES if len(sys.argv) < 2 or sys.argv[1] in c[0] + c[4]]
for fixture, tank, extra, reboot, label, minutes in only:
    print(f"{label}: {fixture}, AGR_TANK_L = {tank} L, AGR_DUMMY = 2")
    r = fly(fixture, tank, max_minutes=minutes, extra=extra, reboot_at_refill=reboot)
    d, c = r["data"], r["copter"]
    planned_spray = d["spray_m"]
    refills = len(r["breakpoints"])
    print(f"     {len(c.items)} mission items, {d['lanes']} lanes, {planned_spray:.0f} m to spray; "
          f"flight {r['t'] / 60:.1f} min, {refills} refills, RESUME refused {r['denied']}x, "
          f"paused {r['paused']}x, max {r['max_instr']} VM instructions per update")
    if r["warnings"]:
        print("     FC warnings:", r["warnings"])
    check(r["done"] and r["final_state"] == 8, "mission completed, AG_STATE 8 (Selesai)  [last states %s]" % r["states"][-3:])
    check(refills >= 2, "at least 2 refills (%d)" % refills)
    check(r["denied"] == 0, "no RESUME refused (%d)" % r["denied"])
    check(c.auto_entries == r["breakpoints"], "AUTO continues at the breakpoint after every refill (breakpoints %s, AUTO from %s)"
          % (r["breakpoints"], c.auto_entries))
    cover = c.sprayed_m / planned_spray
    check(cover > 0.98, "whole field sprayed: %.1f %% of the planned spray length" % (cover * 100))
    check(r["paused"] == 0, "never paused in the middle of the field")
    check(r["max_instr"] < SCR_VM_I_COUNT, "every update below SCR_VM_I_COUNT %d (max %d)" % (SCR_VM_I_COUNT, r["max_instr"]))
    check(not r["errors"], "no script error %s" % r["errors"][:2])
    if reboot:
        check(len(r["restored"]) == 1, "breakpoint restored after the restart %s" % r["restored"])
    check(r["bk_param"] == -1, "saved breakpoint cleared when done (AGR_BK_IDX %s)" % r["bk_param"])
    m = r["mem"]
    check(len(m) > 3 and max(m[len(m) // 2:]) < 2.0 * max(m[:len(m) // 2]) + 50,
          "Lua memory flat (KB %s)" % [int(x) for x in m[::max(1, len(m) // 8)]])
    print()

print("ALL PASSED" if not failures else "%d FAILURES" % len(failures))
sys.exit(1 if failures else 0)
