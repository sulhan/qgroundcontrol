#!/usr/bin/env python3
"""Flies missions made by the cargo planner in ArduCopter SITL and checks what the vehicle did.

  g++ -std=c++20 -I../../src/Cargo dump_route.cc ../../src/Cargo/CargoPlanner.cc -o dump_route
  pip install pymavlink
  python3 cargo_sitl.py --copter <ardupilot>/build/sitl/bin/arducopter --dump ./dump_route [test ...]
"""
import argparse, math, os, subprocess, sys, tempfile, time
from pymavlink import mavutil

HOME = (-6.9948621, 107.5444620, 700.0)
DOCS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../docs/params")
# the parameter files given to users, plus what only a simulated flight needs
PARAMS = "".join(l.replace(",", " ") for f in ("Cargo_gripper_servo.param", "Cargo_winch_pwm.param")
                 for l in open(os.path.join(DOCS, f), encoding="utf-8") if not l.startswith("#")) + """
FRAME_CLASS 1
FRAME_TYPE 1
FS_GCS_ENABLE 0
ARMING_CHECK 0
"""
SPEEDUP = 8
fails = []


def offset(lat, lon, n, e):
    return lat + n / 111319.5, lon + e / (111319.5 * math.cos(math.radians(lat)))


def ne(lat, lon):
    return (lat - HOME[0]) * 111319.5, (lon - HOME[1]) * 111319.5 * math.cos(math.radians(HOME[0]))


def check(name, ok, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {name} {detail}")
    if not ok:
        fails.append(name)


class Copter:
    def __init__(self, exe, index=0, home_ne=(0, 0)):
        self.dir = tempfile.mkdtemp(prefix="cargo_sitl_")
        self.home = offset(HOME[0], HOME[1], *home_ne)
        with open(f"{self.dir}/cargo.parm", "w") as f:
            f.write(PARAMS)
        defaults = os.path.join(os.path.dirname(exe), "../../../Tools/autotest/default_params/copter.parm")
        self.proc = subprocess.Popen([exe, "-w", "--model", "quad", "--speedup", str(SPEEDUP), f"-I{index}",
                                      "--sysid", str(index + 1), "--home", f"{self.home[0]:.7f},{self.home[1]:.7f},{HOME[2]},0",
                                      "--defaults", f"{os.path.abspath(defaults)},{self.dir}/cargo.parm"],
                                     cwd=self.dir, stdout=open(f"{self.dir}/out.txt", "w"), stderr=subprocess.STDOUT)
        self.m = mavutil.mavlink_connection(f"tcp:127.0.0.1:{5760 + 10 * index}", source_system=255, retries=60)
        self.m.wait_heartbeat(timeout=60)
        self.m.target_system = index + 1
        self.m.target_component = 1
        for mid, hz in ((33, 10), (42, 5), (36, 5), (9005, 5)):
            self.cmd(511, mid, 1e6 / hz)
        self.track, self.texts, self.items = [], [], []   # track: (t, n, e, alt, seq, line)
        self.t = self.alt = self.line = 0.0
        self.n = self.e = 0.0
        self.seq = 0
        self.armed = False
        self.mode = ""
        self.servo10 = 0
        self.next_hb = 0

    def cmd(self, c, *p):
        p = list(p) + [0] * (7 - len(p))
        self.m.mav.command_long_send(self.m.target_system, 1, c, 0, *p)

    def poll(self):
        if time.time() > self.next_hb:
            self.next_hb = time.time() + 0.5
            self.m.mav.heartbeat_send(6, 8, 0, 0, 0)
        while True:
            x = self.m.recv_match(blocking=False)
            if x is None:
                return
            k = x.get_type()
            if k == "GLOBAL_POSITION_INT":
                self.t = x.time_boot_ms / 1000
                self.alt = x.relative_alt / 1000
                self.n, self.e = ne(x.lat / 1e7, x.lon / 1e7)
                self.track.append((self.t, self.n, self.e, self.alt, self.seq, self.line))
            elif k == "MISSION_CURRENT":
                self.seq = x.seq
            elif k == "SERVO_OUTPUT_RAW":
                self.servo10 = x.servo10_raw
            elif k == "WINCH_STATUS":
                self.line = x.line_length
            elif k == "STATUSTEXT":
                self.texts.append((self.t, self.n, self.e, self.alt, x.text))
            elif k == "HEARTBEAT" and x.get_srcComponent() == 1:
                self.armed = bool(x.base_mode & 128)
                self.mode = mavutil.mode_string_v10(x)

    def ready(self):
        end = time.time() + 90
        while time.time() < end:
            self.poll()
            time.sleep(0.02)
            if any("using GPS" in t[4] for t in self.texts) and self.t > 25:
                return
        raise RuntimeError("no GPS")

    def upload(self, route, stops, shift=(0, 0), takeoff_alt=30.0):
        """route: lines of dump_route; stops: [(north, east)] of the leader's route"""
        m = self.m
        rel = 6
        items = [(16, 0, 0, 0, 0, self.home[0], self.home[1], HOME[2], 0), (22, 0, 0, 0, 0, 0, 0, takeoff_alt, rel)]
        for c, p1, p2, p3, p4, stop, alt in route:
            lat = lon = 0
            if stop == -2:
                lat, lon = offset(HOME[0], HOME[1], *shift)
            elif stop >= 0:
                lat, lon = offset(HOME[0], HOME[1], stops[stop][0] + shift[0], stops[stop][1] + shift[1])
            items.append((c, p1, p2, p3, p4, lat, lon, alt, rel if stop != -1 else 2))
        self.items = items
        m.mav.mission_count_send(self.m.target_system, 1, len(items), 0)
        while True:
            r = m.recv_match(type=["MISSION_REQUEST", "MISSION_REQUEST_INT", "MISSION_ACK"], blocking=True, timeout=5)
            assert r, "upload timeout"
            if r.get_type() == "MISSION_ACK":
                assert r.type == 0, f"mission refused {r}"
                return
            c, p1, p2, p3, p4, lat, lon, alt, frame = items[r.seq]
            m.mav.mission_item_int_send(self.m.target_system, 1, r.seq, frame, c, 0, 1, p1, p2, p3, p4,
                                        int(lat * 1e7), int(lon * 1e7), alt, 0)

    def start(self):
        """same sequence as QGC's startMission: guided, arm, MISSION_START"""
        self.cmd(176, 1, 4)
        self.wait(lambda: "GUIDED" in self.mode, 30)
        self.cmd(400, 1)
        self.wait(lambda: self.armed, 60)
        self.cmd(300)

    def wait(self, cond, sim_s, others=()):
        t0, w0 = self.t, time.time()
        while not cond():
            for v in (self, *others):
                v.poll()
            time.sleep(0.005)
            if self.t - t0 > sim_s or time.time() - w0 > sim_s:
                raise RuntimeError(f"timeout seq={self.seq} alt={self.alt:.1f} mode={self.mode} {[t[4] for t in self.texts[-6:]]}")

    def text(self, part):
        return next((t for t in self.texts if part in t[4]), None)

    def close(self):
        self.proc.kill()
        self.proc.wait()


def route(a, stops, end=0, hook=0, form=0, off=0.0, rate=0.5):
    args = [a.dump, end, hook, form, off, rate]
    for s in stops:
        args += list(s)
    out = subprocess.run([str(x) for x in args], capture_output=True, text=True)
    if out.returncode:
        raise RuntimeError(out.stderr)
    return [tuple([int(f[0])] + [float(x) for x in f[1:5]] + [int(f[5]), float(f[6])]) for f in (l.split() for l in out.stdout.splitlines())]


def fly(a, stops, pos, sim_s=600, prep=None, done=None, **kw):
    v = Copter(a.copter)
    try:
        v.ready()
        v.cmd(211, 1, 1)                       # lock the gripper, as the operator does after loading
        r = route(a, stops, **kw)
        v.upload(r, pos)
        if prep:
            prep(v)
        v.wait(lambda: v.text("load grabbed"), 20)
        v.start()
        v.wait(lambda: v.alt > 3, 60)
        v.wait(done(v) if done else (lambda: not v.armed), sim_s)
        end = v.t + 3
        v.wait(lambda: v.t > end, 10)
        return v
    finally:
        v.close()


def near_b(v, x, b, tol=1.5):
    return math.hypot(x[1] - b[0], x[2] - b[1]) < tol


B = (60, 80)


def t_waypoint(a):
    v = fly(a, [(1, 30, 0)], [B])
    r = v.text("load releasing")
    check("lepas di atas B pada tinggi rute", r and near_b(v, r, B) and abs(r[3] - 30) < 1, f"alt={r and round(r[3], 1)}")
    check("pulang ke A", math.hypot(v.n, v.e) < 2 and v.alt < 1)


def t_low(a):
    v = fly(a, [(0, 30, 0), (2, 30, 4)], [(40, 0), B])
    r = v.text("load releasing")
    check("lepas 5 m di atas tanah titik (tanah +4 m)", r and near_b(v, r, B) and abs(r[3] - 9) < 0.7, f"alt={r and round(r[3], 1)}")
    after = [p[3] for p in v.track if r and p[0] > r[0]]
    check("naik lagi ke tinggi rute", max(after) > 29)
    check("pulang ke A", math.hypot(v.n, v.e) < 2 and v.alt < 1)


def t_land(a):
    v = fly(a, [(3, 30, 0)], [B])
    r = v.text("load releasing")
    check("lepas saat menyentuh tanah", r and near_b(v, r, B, 2) and r[3] < 0.5, f"alt={r and round(r[3], 2)}")
    check("tidak disarm di B, pulang ke A", math.hypot(v.n, v.e) < 2 and v.alt < 1)


def t_land_finish(a):
    v = fly(a, [(3, 30, 0)], [B], end=1)
    check("mendarat dan disarm di B", near_b(v, (0, v.n, v.e), B, 2) and v.alt < 0.5)
    check("FC tidak melepas sendiri (GCS yang melepas)", v.text("load releasing") is None)
    print("       MISSION_CURRENT setelah disarm:", v.seq, "item land:", len(v.items) - 1)


def t_finish_hover(a):
    v = fly(a, [(2, 30, 0)], [B], end=1, done=lambda v: (lambda: v.text("load released") and v.alt > 29.5))
    check("diam di B setelah selesai", near_b(v, (0, v.n, v.e), B) and v.armed)


def winch(a, hook):
    v = fly(a, [(4, 30, 0)], [B], hook=hook, sim_s=700)
    line = max(p[5] for p in v.track)
    r = v.text("load releasing")
    lowered = [p for p in v.track if p[5] > 8.4]
    check("tali terulur 8,5 m", 8.4 < line < 8.6, f"{line:.2f} m")
    check("hover 8 m saat tali di luar", lowered and max(abs(p[3] - 8) for p in v.track if p[5] > 0.3) < 0.7)
    moving = [p for p in v.track if p[5] > 0.3 and not near_b(v, p, B)]
    check("drone diam selama tali di luar", not moving)
    check("tali tergulung habis sebelum naik", abs(v.line) < 0.1, f"{v.line:.2f} m")
    if hook:
        check("gripper ujung tali lepas setelah tali habis terulur", r and r[0] >= next(p[0] for p in v.track if p[5] > 8.3))
    else:
        check("kunci badan lepas sebelum tali diulur", r and r[0] <= next(p[0] for p in v.track if p[5] > 0.2))


def t_winch_self(a):
    winch(a, 0)


def t_winch_grip(a):
    winch(a, 1)


def t_manual(a):
    """buttons of the cargo panel in flight"""
    v = Copter(a.copter)
    try:
        v.ready()
        v.cmd(211, 1, 1)
        v.upload(route(a, [(0, 30, 0)], end=1), [B])
        v.start()
        v.wait(lambda: v.alt > 29, 120)
        for _ in range(3):                      # jog: +length again and again while pressed
            v.cmd(42600, 1, 1, 1.0, 0.5)
            t = v.t + 1.0
            v.wait(lambda: v.t > t, 10)
        v.cmd(42600, 1, 2, 0, 0)
        t = v.t + 3
        v.wait(lambda: v.t > t, 10)
        l1 = v.line
        t = v.t + 4
        v.wait(lambda: v.t > t, 10)
        check("jog winch mengulur dan stop menahan", l1 > 0.5 and abs(v.line - l1) < 0.05, f"{l1:.2f} m")
        v.cmd(42600, 1, 1, 1.0, 0.5)            # link lost while pressed: stops by itself
        t = v.t + 15
        v.wait(lambda: v.t > t, 30)
        check("link putus saat jog: berhenti maks 1 m", v.line - l1 < 1.05, f"+{v.line - l1:.2f} m")
        v.cmd(211, 1, 0)
        v.wait(lambda: v.text("load released"), 20)
        check("lepas manual saat AUTO", True, f"servo10={v.servo10}")
    finally:
        v.close()


def t_formation(a):
    """3 drones: gather, go together, release low, return. Slots and offsets as CargoFormation."""
    d, step = 15.0, 5.0
    slots = [(0, 0), (-d * math.sqrt(3) / 2, -d / 2), (-d * math.sqrt(3) / 2, d / 2)]
    homes = [(0, 0), (-6, -4), (-6, 4)]
    stops, pos = [(0, 30, 0), (2, 30, 0)], [(60, 0), (90, 70)]
    vs = [Copter(a.copter, i, homes[i]) for i in range(3)]
    def pump():
        for v in vs:
            v.poll()
    def wait(cond, wall):
        w = time.time()
        while not cond():
            pump()
            time.sleep(0.004)
            if time.time() - w > wall:
                raise RuntimeError("timeout " + str([(v.seq, round(v.alt), v.mode, v.texts[-1][4]) for v in vs]))
    try:
        wait(lambda: all(v.t > 30 and v.text("using GPS") for v in vs), 120)
        for i, v in enumerate(vs):
            v.cmd(211, 1, 1)
            v.upload(route(a, stops, form=1, off=i * step), pos, slots[i], 30 + i * step)
        for v in vs:
            v.start()
        hold = next(i for i, it in enumerate(vs[0].items) if it[0] == 17)
        wait(lambda: all(v.seq == hold for v in vs), 120)
        check("semua berkumpul di slot", all(math.hypot(v.n - s[0], v.e - s[1]) < 2.5 for v, s in zip(vs, slots)))
        for v in vs:
            v.cmd(224, hold + 1)               # DO_SET_MISSION_CURRENT, sent back to back
        t0 = [v.t for v in vs]
        hold2 = next(i for i, it in enumerate(vs[0].items) if it[0] == 17 and i > hold)
        wait(lambda: all(v.seq == hold2 for v in vs), 240)      # waiting for each other after the delivery
        for v in vs:
            v.cmd(224, hold2 + 1)
        t1 = [v.t for v in vs]
        wait(lambda: all(not v.armed for v in vs), 240)
        check("ketiganya melepas muatan", all(v.text("load releasing") for v in vs),
              str([round(v.text("load releasing")[3], 1) for v in vs]))
        check("semua pulang ke titik masing-masing", all(math.hypot(v.n - h[0], v.e - h[1]) < 2 for v, h in zip(vs, homes)))
        # separation after "go", on simulated time since go
        # (the simulators run at slightly different speeds: each leg is aligned on its own "go")
        tracks = []
        for v, a0, a1 in zip(vs, t0, t1):
            tr = {round((p[0] - a0) * 5): p for p in v.track if a0 < p[0] <= a1 and p[3] > 1.5}
            tr.update({100000 + round((p[0] - a1) * 5): p for p in v.track if p[0] > a1 and p[3] > 1.5})
            tracks.append(tr)
        best = (9e9, 0)
        for k in tracks[0]:
            for i in range(3):
                for j in range(i + 1, 3):
                    if k in tracks[i] and k in tracks[j]:
                        p, q = tracks[i][k], tracks[j][k]
                        best = min(best, (math.dist(p[1:4], q[1:4]), k / 5, i + 1, j + 1))
        check("jarak 3D terkecil di udara", best[0] > 4, f"{best[0]:.1f} m pada t={best[1]:.0f} s (drone {best[2]}-{best[3]})")
        cruise = min((math.hypot(tracks[i][k][1] - tracks[j][k][1], tracks[i][k][2] - tracks[j][k][2]) for k in tracks[0]
                      for i in range(3) for j in range(i + 1, 3)
                      if k in tracks[i] and k in tracks[j] and vs[0].items[tracks[i][k][4]][0] != 20 and vs[0].items[tracks[j][k][4]][0] != 20))
        check("jarak mendatar terkecil sepanjang rute", cruise > 11, f"{cruise:.1f} m (rencana 15 m)")
    finally:
        for v in vs:
            v.close()


def t_own(a):
    """3 drones, each with its own mission, at the same time: low release, landing, winch"""
    homes = [(0, 0), (0, 6), (0, 12)]
    plans = [([(2, 30, 0)], [(60, -30)]),
             ([(0, 36, 0), (3, 36, 0)], [(70, 10), (90, 30)]),
             ([(4, 42, 0)], [(-50, 40)])]
    vs = [Copter(a.copter, i, homes[i]) for i in range(3)]

    def wait(cond, wall):
        w = time.time()
        while not cond():
            for v in vs:
                v.poll()
            time.sleep(0.004)
            if time.time() - w > wall:
                raise RuntimeError("timeout " + str([(v.seq, round(v.alt), v.mode, v.texts[-1][4]) for v in vs]))
    try:
        wait(lambda: all(v.t > 30 and v.text("using GPS") for v in vs), 120)
        for v, (stops, pos) in zip(vs, plans):
            v.cmd(211, 1, 1)
            v.upload(route(a, stops), pos, (0, 0), stops[0][1])
        for v in vs:
            v.start()
        wait(lambda: all(v.alt > 10 for v in vs), 120)
        wait(lambda: all(not v.armed for v in vs), 300)
        low = vs[0].text("load releasing")
        check("drone 1 turun lalu lepas di titiknya", low and math.hypot(low[1] - 60, low[2] + 30) < 1.5 and 3.5 < low[3] < 6.5, str(low))
        # NAV_PAYLOAD_PLACE releases by itself on touchdown
        near = [p for p in vs[1].track if math.hypot(p[1] - 90, p[2] - 30) < 1.5]
        check("drone 2 mendarat di titiknya lalu pulang", near and min(p[3] for p in near) < 0.5)
        w = max(vs[2].track, key=lambda p: p[5])
        check("drone 3 mengulur winch di titiknya", w[5] > 7.5 and math.hypot(w[1] + 50, w[2] - 40) < 1.5, f"{w[5]:.1f} m")
        check("semua pulang ke titik masing-masing", all(math.hypot(v.n - h[0], v.e - h[1]) < 2 for v, h in zip(vs, homes)))
    finally:
        for v in vs:
            v.close()


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--copter", required=True)
    ap.add_argument("--dump", required=True)
    ap.add_argument("tests", nargs="*")
    a = ap.parse_args()
    a.copter, a.dump = os.path.abspath(a.copter), os.path.abspath(a.dump)
    tests = {k[2:]: f for k, f in list(globals().items()) if k.startswith("t_")}
    for name in a.tests or tests:
        print(name)
        try:
            tests[name](a)
        except Exception as ex:
            check(name, False, repr(ex))
    print("GAGAL: " + ", ".join(fails) if fails else "semua lulus")
    sys.exit(bool(fails))
