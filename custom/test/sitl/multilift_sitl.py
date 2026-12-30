#!/usr/bin/env python3
"""Several ArduCopters (SITL) carry one load with fc/scripts/iteragri_multilift.lua. Physics: multilift_sim.cpp.

  g++ -O3 -march=native -std=c++17 multilift_sim.cpp -o multilift_sim
  pip install pymavlink
  python3 multilift_sitl.py --copter <ardupilot>/build/sitl/bin/arducopter --sim ./multilift_sim [test ...]

The drones hear each other only through Radio, on their second MAVLink port, with delay and loss: normally as
Iteragri does it (each drone has a link to the GCS only, the GCS passes the packets on), or as a direct radio.
"""
import argparse, collections, math, os, random, shutil, socket, subprocess, sys, tempfile, threading, time
from pymavlink import mavutil

HERE = os.path.dirname(os.path.abspath(__file__))
FC = os.path.join(HERE, "../../fc/scripts")
HOME = (-6.9948621, 107.5444620, 700.0)
PH = ["mati", "arm", "takeoff", "angkat", "rute", "turun", "lepas", "naik", "pulang", "land"]
PARAMS = "".join(l.replace(",", " ") for l in open(os.path.join(HERE, "../../docs/params/Cargo_gripper_servo.param"), encoding="utf-8")
                 if not l.startswith("#")) + """
FRAME_CLASS 1
FRAME_TYPE 1
FS_GCS_ENABLE 0
FS_THR_ENABLE 0
ARMING_CHECK 1
SCR_ENABLE 1
SCR_HEAP_SIZE 200000
SIM_BATT_CAP_AH 0
BATT_MONITOR 0
"""
# one USB telemetry radio (SiK, 57600) per drone: about 3.8 kB/s are left for the way down
USB = """
SIM_BAUDLIMIT_EN 1
SERIAL1_BAUD 38
"""
# a big drone has slow motors and has to be tuned: the default gains are for a small one
HEAVY = """
ATC_RAT_RLL_P 0.1
ATC_RAT_PIT_P 0.1
ATC_RAT_RLL_I 0.1
ATC_RAT_PIT_I 0.1
ATC_RAT_RLL_D 0.006
ATC_RAT_PIT_D 0.006
"""
fails = []


def check(name, ok, detail=""):
    print(f"  {'ok  ' if ok else 'FAIL'} {name} {detail}", flush=True)
    if not ok:
        fails.append(name)


def offset(n, e):
    return HOME[0] + n / 111319.5, HOME[1] + e / (111319.5 * math.cos(math.radians(HOME[0])))


class Radio(threading.Thread):
    """direct: every frame goes to all other drones. Otherwise as CargoLift::relay(): TUNNEL only, the leader's to all
    others, the others' to the leader, each way late and with loss, and a HELLO every second"""
    def __init__(self, n, speed, delay, loss, direct, usb):
        super().__init__(daemon=True)
        self.s = []
        for i in range(n):
            for _ in range(100):
                try:
                    self.s.append(socket.create_connection(("127.0.0.1", 5762 + 10 * i)))
                    break
                except OSError:
                    time.sleep(0.1)
        for s in self.s:
            s.setblocking(False)
        self.speed, self.delay, self.loss = speed, delay, loss
        self.cut, self.run_, self.sent, self.direct = set(), True, 0, direct
        self.mav = mavutil.mavlink.MAVLink(None, 255, 190)
        self.hello, self.usb, self.asked = 0.0, usb, 0

    def goes(self, i, k, f):
        if i == k or {i, k} & self.cut:
            return False
        if not self.direct:
            if int.from_bytes(f[7:10], "little") != 385:
                return False
            kind = int.from_bytes(f[10:12], "little")
            if not (kind == 40101 or (kind == 40102 and k == 0)):
                return False
        return random.random() >= self.loss and (self.direct or random.random() >= self.loss)

    def run(self):
        buf = [b""] * len(self.s)
        queue = collections.deque()
        while self.run_:
            for i, s in enumerate(self.s):
                try:
                    buf[i] += s.recv(65536)
                except (BlockingIOError, OSError):
                    pass
                b = buf[i]
                while len(b) >= 12:
                    if b[0] != 0xFD:
                        b = b[1:]
                        continue
                    size = b[1] + 12 + (13 if b[2] & 1 else 0)
                    if len(b) < size:
                        break
                    self.sent += size if b[7:10] == b"\x81\x01\x00" else 0
                    for k in range(len(self.s)):
                        if self.goes(i, k, b[:size]):
                            queue.append((time.time() + self.delay * (1 if self.direct else 2) * random.uniform(0.5, 1.5) / self.speed, k, b[:size]))
                    b = b[size:]
                buf[i] = b
            now = time.time()
            if not self.direct and now > self.hello:
                self.hello = now + 1 / self.speed
                if self.usb and self.asked < 5:       # telemetry as QGC asks an ArduPilot for it
                    self.asked += 1
                    for k, s in enumerate(self.s):
                        for stream, rate in ((1, 2), (2, 2), (3, 2), (6, 3), (10, 10), (11, 10), (12, 3)):
                            s.send(self.mav.request_data_stream_encode(k + 1, 1, stream, rate, 1).pack(self.mav))
                for k, s in enumerate(self.s):
                    if k not in self.cut:
                        s.send(self.mav.command_long_encode(k + 1, 1, 31011, 0, 0, 0, 0, 0, 0, 0, 0).pack(self.mav))
            while queue and queue[0][0] <= now:
                _, k, f = queue.popleft()
                try:
                    self.s[k].send(f)
                except OSError:
                    pass
            time.sleep(0.001)


class Lift:
    def __init__(self, a, **kw):
        self.procs, self.radio = [], None
        try:
            self.begin(a, **kw)
        except BaseException:
            self.close()
            raise

    def begin(self, a, n=3, load=12.0, rope=6.0, radius=2.5, wind=3.0, ground=0.0, delay=0.05, loss=0.03, direct=False, usb=False, heavy=False, **mlt):
        self.n, self.a = n, a
        self.dir = tempfile.mkdtemp(prefix="mlift_")
        self.start_ne = [(radius * math.cos(2 * math.pi * i / n + 0.3), radius * math.sin(2 * math.pi * i / n + 0.3)) for i in range(n)]
        self.log = f"{self.dir}/log.txt"
        self.procs += [subprocess.Popen([a.sim, self.log, str(a.speed), str(load), str(rope), str(wind), str(ground)]
                                       + [f"{x:.3f},{y:.3f}" for x, y in self.start_ne], stdin=subprocess.PIPE,
                                        env={**os.environ, **({"HEAVY": "1"} if heavy else {})})]
        defaults = os.path.abspath(os.path.join(os.path.dirname(a.copter), "../../../Tools/autotest/default_params/copter.parm"))
        for i in range(n):
            d = f"{self.dir}/{i}"
            shutil.copytree(FC, f"{d}/scripts")
            os.remove(f"{d}/scripts/iteragri_agri.lua")
            open(f"{d}/p.parm", "w").write(PARAMS + (USB if usb else "") + (HEAVY if heavy else ""))
            self.procs.append(subprocess.Popen([a.copter, "-w", "--model", "JSON", "--speedup", str(a.speed), f"-I{i}", "--sysid", str(i + 1), "--home",
                                                f"{HOME[0]},{HOME[1]},{HOME[2]},0", "--defaults", f"{defaults},{d}/p.parm"],
                                               cwd=d, stdout=open(f"{d}/out.txt", "w"), stderr=subprocess.STDOUT))
        self.m = [mavutil.mavlink_connection(f"tcp:127.0.0.1:{5760 + 10 * i}", source_system=255, retries=60) for i in range(n)]
        self.radio = Radio(n, a.speed, delay, loss, direct, usb)
        self.radio.start()
        self.val = [dict() for _ in range(n)]
        self.pos = [None] * n
        self.mode, self.armed = [""] * n, [False] * n
        self.texts, self.phases, self.rows, self.acks = [], [], [], []
        self.t, self.hb = 0.0, 0.0
        self.f, self.part = None, ""
        self.wait(lambda: self.t > 35 and all(any(k == i and "using GPS" in x for _, k, x in self.texts) for i in range(n)), 90)
        for i in range(n):
            for k, v in dict(MLT_ENABLE=1, MLT_LEAD=1, MLT_COUNT=n, MLT_ROPE=rope, MLT_CHAN=1 if direct else -1, **mlt).items():
                self.param(i, k, v)
            self.cmd(i, 211, 1, 1)
        self.wait(lambda: self.val[0].get("ML_N") == n, 20)
        # nobody can take off alone while roped to the load
        self.cmd(1, 400, 1)
        self.after(3)
        check("arming alone refused", not self.armed[1], next((x for _, k, x in self.texts if k == 1 and "multi-lift aktif" in x), ""))

    def param(self, i, name, value):
        self.m[i].mav.param_set_send(i + 1, 1, name.encode(), value, 9)

    def cmd(self, i, c, *p):
        self.m[i].mav.command_long_send(i + 1, 1, c, 0, *(list(p) + [0] * (7 - len(p))))

    def lead(self, action):
        self.cmd(0, 31011, action)

    def sim(self, text):
        self.procs[0].stdin.write(text.encode())
        self.procs[0].stdin.flush()

    def poll(self):
        if time.time() > self.hb:
            self.hb = time.time() + 0.3
            for m in self.m:
                m.mav.heartbeat_send(6, 8, 0, 0, 0)
        for i, m in enumerate(self.m):
            while (x := m.recv_match(blocking=False)) is not None:
                if x.get_srcSystem() != i + 1:
                    continue
                k = x.get_type()
                if k == "NAMED_VALUE_FLOAT":
                    self.val[i][x.name] = x.value
                    if i == 0 and x.name == "ML_PH" and (not self.phases or self.phases[-1][1] != x.value):
                        self.phases.append((self.t, int(x.value)))
                elif k == "STATUSTEXT":
                    self.texts.append((self.t, i, x.text))
                    if self.a.verbose and ("MLT" in x.text or "Lua" in x.text):
                        print(f"    {self.t:6.1f} D{i + 1} {x.text}", flush=True)
                elif k == "HEARTBEAT":
                    self.mode[i], self.armed[i] = mavutil.mode_string_v10(x), bool(x.base_mode & 128)
                elif k == "COMMAND_ACK":
                    self.acks.append((self.t, i, x.command, x.result))
        if self.f is None and os.path.exists(self.log):
            self.f = open(self.log)
        while self.f and (l := self.f.readline()):
            self.part += l
            if not l.endswith("\n"):
                break                       # the simulator is still writing this line
            v = [float(q) for q in self.part.split()]
            self.part = ""
            self.rows.append(v)
            self.t = v[0]

    def wait(self, cond, sim_s):
        t0, w0 = self.t, time.time()
        while not cond():
            self.poll()
            time.sleep(0.005)
            if self.t - t0 > sim_s or time.time() - w0 > sim_s * 2 + 30:
                raise RuntimeError(f"timeout t={self.t:.0f} phase={self.val[0].get('ML_PH')} {self.val} {self.texts[-6:]}")

    def after(self, s):
        e = self.t + s
        self.wait(lambda: self.t > e, s + 5)

    def phase(self):
        return int(self.val[0].get("ML_PH", 0))

    def route(self, pts):
        items = [(HOME[0], HOME[1], HOME[2], 0)] + [(*offset(n, e), h, 6) for n, e, h in pts]
        m = self.m[0]
        m.mav.mission_count_send(1, 1, len(items), 0)
        while True:
            r = m.recv_match(type=["MISSION_REQUEST", "MISSION_REQUEST_INT", "MISSION_ACK"], blocking=True, timeout=5)
            assert r, "upload timeout"
            if r.get_type() == "MISSION_ACK":
                assert r.type == 0
                break
            la, lo, h, fr = items[r.seq]
            m.mav.mission_item_int_send(1, 1, r.seq, fr, 16, 0, 1, 0, 0, 0, 0, int(la * 1e7), int(lo * 1e7), h, 0)
        self.after(1)

    def close(self):
        if self.radio:
            self.radio.run_ = False
        for p in self.procs[::-1]:
            p.kill()
            p.wait()
        time.sleep(1)

    # ---- what happened (true positions)
    def drones(self, r):
        return [r[4 + 6 * i:10 + 6 * i] for i in range(self.n)]

    def dmin(self, r):
        d = self.drones(r)
        return min(math.dist(d[i][:2], d[k][:2]) for i in range(self.n) for k in range(i))

    def between(self, a, b=None):
        """rows from the start of phase a to the start of phase b"""
        t0 = next(t for t, p in self.phases if p == a)
        t1 = next((t for t, p in self.phases if t > t0 and (b is None or p == b)), 1e9)
        return [r for r in self.rows if t0 <= r[0] <= t1]

    def released(self):
        t0 = next(t for t, p in self.phases if p == 2)
        return [next((r[0] for r in self.rows if r[0] > t0 and r[8 + 6 * i] == 0), None) for i in range(self.n)]


ROUTE = [(30, 0, 25), (60, 40, 25)]


def report(v, b, tol=1.5, home=True, spacing=None, least=5):
    carry = [r for r in v.rows if v.phases[0] and any(p == 4 for _, p in v.phases) and v.between(4)[0][0] <= r[0] <= (v.released()[0] or 1e9)]
    air = [r for r in v.rows if all(d[2] > 1 for d in v.drones(r))]
    nominal = v.dmin(v.rows[0])
    low = min(v.dmin(r) for r in air)
    check("distance between drones", low > (spacing or 0.75) * nominal, f"{nominal:.2f} m on the ground, smallest in flight {low:.2f} m")
    rt = v.between(4, 5)
    swing = max(math.degrees(math.atan2(math.hypot(r[1] - sum(d[0] for d in v.drones(r)) / v.n, r[2] - sum(d[1] for d in v.drones(r)) / v.n),
                                        sum(d[2] for d in v.drones(r)) / v.n - r[3])) for r in rt)
    ten = [d[3] for r in rt[50:] for d in v.drones(r)]
    print(f"       on the route: load off centre at most {swing:.1f} deg, rope tension {min(ten):.0f}..{max(ten):.0f} N, "
          f"tilt at most {max(d[5] for r in rt for d in v.drones(r)):.0f} deg")
    check("no rope goes slack on the route", min(ten) > least, f"{min(ten):.0f} N")
    check("load in the air on the route", min(r[3] for r in rt[80:]) > 2)
    rel = v.released()
    check("all ropes released", all(rel), str(rel))
    if all(rel):
        check("released together", max(rel) - min(rel) < 0.6 + 4 * v.radio.loss, f"{max(rel) - min(rel):.1f} s apart")
        r = next(r for r in v.rows if r[0] >= min(rel))
        prev = [q for q in v.rows if r[0] - 1 <= q[0] <= r[0]]
        check("ropes slack at release", max(d[3] for q in prev[-2:] for d in v.drones(q)) < 8, f"{max(d[3] for q in prev[-2:] for d in v.drones(q)):.0f} N")
        end = v.rows[-1]
        check("load at B", math.hypot(end[1] - b[0], end[2] - b[1]) < tol, f"{math.hypot(end[1] - b[0], end[2] - b[1]):.2f} m from B")
        down = [q for q in v.rows if q[0] < min(rel) and v.between(5)[0][0] <= q[0]]
        speed = max(((down[i - 1][3] - down[i][3]) / 0.1 for i in range(1, len(down)) if down[i][3] < 0.4 + b[2] and down[i - 1][3] > 0.05 + b[2]), default=0)
        check("load set down softly", speed < 0.7, f"{speed:.1f} m/s")
    check("all landed and disarmed", not any(v.armed) and all(d[2] < 0.3 + (b[2] if not home else 0) for d in v.drones(v.rows[-1])))
    if home:
        off = max(math.dist(d[:2], s) for d, s in zip(v.drones(v.rows[-1]), v.start_ne))
        check("landed where they started", off < 1, f"at most {off:.2f} m off")


def fly(v, pts=ROUTE):
    v.route(pts)
    v.lead(1)
    v.wait(lambda: v.phase() > 0 or any(a[2] == 31011 and a[3] != 0 for a in v.acks), 10)
    check("start accepted", v.phase() > 0, str([t[2] for t in v.texts[-2:]]))


def run(a, pts=ROUTE, ground=0.0, **kw):
    v = Lift(a, ground=ground, **kw)
    try:
        fly(v, pts)
        v.wait(lambda: v.phase() == 0, 500)
        v.after(1)
        report(v, (*pts[-1][:2], ground))
        print("       phases " + " ".join(f"{PH[p]}@{t:.0f}" for t, p in v.phases) + f"; radio {v.radio.sent / v.t / v.n:.0f} B/s per drone")
    finally:
        v.close()


def t_three(a): run(a)
def t_two(a): run(a, n=2, load=8.0)
def t_four(a): run(a, n=4, load=16.0, radius=3.0)
def t_wind(a): run(a, wind=8.0)
def t_fast(a): run(a, pts=[(60, 0, 25), (120, 60, 35), (150, 60, 25)], MLT_SPD=4)
def t_direct(a): run(a, direct=True)            # a radio between the drones instead of the GCS
def t_wide(a): run(a, n=4, load=16.0, radius=5.7, rope=12.0, pts=[(30, 0, 30), (60, 40, 30)], MLT_MIN_D=5)
BIG = dict(n=4, load=100.0, radius=5.7, rope=12.0, heavy=True, usb=True, delay=0.1, MLT_MIN_D=5)     # 45 kg drones
FAR = [(30, 0, 30), (60, 40, 30)]


def t_usb(a): run(a, usb=True, delay=0.1)       # one telemetry radio per drone
def t_usb_4(a): run(a, n=4, load=16.0, radius=5.7, rope=12.0, pts=FAR, usb=True, delay=0.1, MLT_MIN_D=5)
def t_big_4(a): run(a, pts=FAR, **BIG)
def t_big_3(a): run(a, pts=FAR, **{**BIG, "n": 3, "load": 90.0, "radius": 4.7, "rope": 10.0})
def t_big_2(a): run(a, pts=FAR, **{**BIG, "n": 2, "load": 50.0, "radius": 4.1, "rope": 8.0})
def t_big_gcs_dead(a): lost(a, {0, 1, 2, 3}, wind=6.0, MLT_LOST=60, **BIG)
def t_radio(a): run(a, delay=0.1, loss=0.12)    # each way
def t_high_b(a): run(a, ground=3.0)          # B is 3 m higher than told


def t_gps_drift(a):
    """the GPS of drone 2 drifts 1 m towards the others (no RTK). Nobody notices: how close do they get?"""
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 5, 100)
        n, e = v.start_ne[1]
        r = math.hypot(n, e)
        for k in range(1, 11):              # position reads too far outside -> the drone moves in
            v.param(1, "SIM_GPS_GLITCH_X", k * 0.1 * n / r / 111319.5)
            v.param(1, "SIM_GPS_GLITCH_Y", k * 0.1 * e / r / (111319.5 * math.cos(math.radians(HOME[0]))))
            v.after(2)
        v.after(10)
        near = min(v.dmin(r) for r in v.rows[-100:])
        print(f"       true distance {near:.2f} m, reported {v.val[0].get('ML_DM'):.2f} m")
        check("the true distance got smaller unnoticed, no contact", 2.0 < near < 4.1)
        v.wait(lambda: v.phase() == 0, 400)
        check("load at B", math.hypot(v.rows[-1][1] - 60, v.rows[-1][2] - 40) < 1.5)
    finally:
        v.close()


def t_no_load(a):
    """practice without ropes: pauses because nothing is carried, goes on when told to"""
    v = Lift(a)
    try:
        for i in range(v.n):
            v.cmd(i, 211, 1, 0)
        v.after(1)
        fly(v)
        v.wait(lambda: v.val[0].get("ML_WHY") == 1, 60)
        check("noticed that there is no load", any("tidak ada muatan" in t[2] for t in v.texts))
        v.lead(3)
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        low = min(d[2] for r in v.between(5, 6) for d in v.drones(r))
        check("stayed off the ground at B", low > 2, f"{low:.1f} m")
        check("all landed where they started", not any(v.armed) and all(math.dist(d[:2], s) < 1 for d, s in zip(v.drones(v.rows[-1]), v.start_ne)))
    finally:
        v.close()


def t_link_cut(a):
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 15, 100)
        v.radio.cut = {2}
        t0 = v.t
        v.after(5)
        p1 = v.rows[-1]
        v.after(5)
        p2 = v.rows[-1]
        check("everything stops when a drone is not heard", math.dist(p1[1:3], p2[1:3]) < 1.0, f"moved {math.dist(p1[1:3], p2[1:3]):.2f} m in 5 s")
        check("reason reported", v.val[0].get("ML_WHY") == 2)
        v.radio.cut = set()
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        report(v, (*ROUTE[-1][:2], 0))
    finally:
        v.close()


def lost(a, cut, **kw):
    """link gone for good while the load is in the air: down here, together"""
    v = Lift(a, **{'MLT_LOST': 20, **kw})
    try:
        fly(v, kw and [(30, 0, 30), (60, 40, 30)] or ROUTE)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 15, 100)
        t0 = v.t
        v.radio.cut = cut
        v.wait(lambda: all(v.released()), 250)
        rel = v.released()
        check("load on the ground before the ropes open", all(next(q for q in v.rows if q[0] >= t - 0.2)[3] < 0.1 for t in rel), f"after {min(rel) - t0:.0f} s, {rel}")
        fallen = [q for q in v.rows if t0 < q[0] < min(rel)]
        speed = max(((fallen[i - 1][3] - fallen[i][3]) / 0.1 for i in range(1, len(fallen)) if fallen[i][3] < 0.4 and fallen[i - 1][3] > 0.05), default=0)
        check("load set down softly", speed < 0.9, f"{speed:.1f} m/s")
        v.wait(lambda: not any(v.armed), 120)
        near = min(v.dmin(q) for q in v.rows if q[0] > t0 and all(d[2] > 0.5 for d in v.drones(q)))
        check("distance kept", near > 3, f"{near:.2f} m")
        check("landed around the load", all(1.5 < math.dist(d[:2], v.rows[-1][1:3]) < 7.5 and d[2] < 0.3 for d in v.drones(v.rows[-1])))
    finally:
        v.close()


def t_gcs_dead(a): lost(a, {0, 1, 2})
def t_gcs_dead_4(a): lost(a, {0, 1, 2, 3}, n=4, load=16.0, radius=5.7, rope=12.0, wind=6.0, MLT_MIN_D=5, MLT_LOST=60)
def t_one_lost(a): lost(a, {2})
def t_one_lost_4(a): lost(a, {2}, n=4, load=16.0, radius=5.7, rope=12.0, wind=6.0, MLT_MIN_D=5, MLT_LOST=60)


def t_practice_gcs_dead(a):
    """practice without a load, the GCS is closed on the route: everybody lands where it is"""
    v = Lift(a, MLT_LOST=20)
    try:
        for i in range(v.n):
            v.cmd(i, 211, 1, 0)
        v.after(1)
        fly(v)
        v.wait(lambda: v.val[0].get("ML_WHY") == 1, 60)
        v.lead(3)
        v.wait(lambda: v.phase() == 4 and v.drones(v.rows[-1])[0][0] > 20, 60)
        t0 = v.t
        v.radio.cut = {0, 1, 2}
        v.after(3)
        v.wait(lambda: not any(v.armed), 120)
        near = min(v.dmin(q) for q in v.rows if q[0] > t0)
        check("landed, distance kept", near > 3.5 and all(d[2] < 0.3 for d in v.drones(v.rows[-1])), f"{near:.2f} m, {v.t - t0:.0f} s after the loss")
    finally:
        v.close()


def t_gcs_dead_empty(a):
    """GCS gone on the way back, without load"""
    v = Lift(a, MLT_LOST=20)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 8, 300)
        v.after(5)
        t0 = v.t
        v.radio.cut = {0, 1, 2}
        v.after(3)
        v.wait(lambda: not any(v.armed), 200)
        near = min(math.dist(v.drones(q)[i][:3], v.drones(q)[k][:3]) for q in v.rows if q[0] > t0 for i in range(3) for k in range(i))
        check("nobody close", near > 3, f"{near:.2f} m (3D)")
        check("landed where they started", all(math.dist(d[:2], s) < 1.5 for d, s in zip(v.drones(v.rows[-1]), v.start_ne)))
    finally:
        v.close()


def t_big_no_rtk(a): t_no_rtk(a, **BIG)


def t_no_rtk(a, **kw):
    """8 m apart, every GPS wanders by itself up to 1.5 m in each direction"""
    v = Lift(a, **(kw or dict(n=4, load=16.0, radius=5.7, rope=12.0, MLT_MIN_D=5)))
    try:
        fly(v, [(30, 0, 30), (60, 40, 30)])
        per = [(random.uniform(40, 90), random.uniform(0, 6.28), random.uniform(40, 90), random.uniform(0, 6.28)) for _ in range(4)]
        v.wait(lambda: v.phase() >= 2, 30)
        t0 = v.t
        while v.phase() != 0 and v.t - t0 < 500:
            for i, (pa, fa, pb, fb) in enumerate(per):
                g = min(1, (v.t - t0) / 30)
                n = 1.5 * g * math.sin(6.283 * v.t / pa + fa)
                e = 1.5 * g * math.sin(6.283 * v.t / pb + fb)
                v.param(i, "SIM_GPS_GLITCH_X", n / 111319.5)
                v.param(i, "SIM_GPS_GLITCH_Y", e / (111319.5 * math.cos(math.radians(HOME[0]))))
            v.after(1)
        v.after(2)
        near = min(v.dmin(r) for r in v.rows if all(d[2] > 1 for d in v.drones(r)))
        print(f"       true distance {near:.2f} m at the least, {v.dmin(v.rows[0]):.2f} m on the ground")
        check("no contact without RTK", near > 3.5)
        check("load delivered", all(v.released()) and math.hypot(v.rows[-1][1] - 60, v.rows[-1][2] - 40) < 3, f"{math.hypot(v.rows[-1][1] - 60, v.rows[-1][2] - 40):.1f} m from B")
        check("all landed", not any(v.armed))
    finally:
        v.close()


def t_leader_cut(a):
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 15, 100)
        v.radio.cut = {0}
        v.after(8)
        check("distance kept without the leader's packets", min(v.dmin(r) for r in v.rows[-80:]) > 3.0, f"{min(v.dmin(r) for r in v.rows[-80:]):.2f} m")
        v.radio.cut = set()
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        report(v, (*ROUTE[-1][:2], 0))
    finally:
        v.close()


def t_pilot(a):
    """one drone leaves GUIDED and comes back"""
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 15, 100)
        v.cmd(1, 176, 1, 17)            # BRAKE
        v.after(8)
        check("stop while a drone is out of GUIDED", v.val[0].get("ML_WHY") == 3)
        check("distance kept", min(v.dmin(r) for r in v.rows[-80:]) > 3.0, f"{min(v.dmin(r) for r in v.rows[-80:]):.2f} m")
        v.cmd(1, 176, 1, 4)
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        # BRAKE stops one drone much harder than the others: its rope may hang loose for a moment
        report(v, (*ROUTE[-1][:2], 0), least=-1)
    finally:
        v.close()


def t_commands(a):
    """pause, continue, back to A with the load"""
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 40, 120)
        v.lead(2)
        v.after(6)
        p = v.rows[-1]
        v.after(4)
        check("pause", math.dist(p[1:3], v.rows[-1][1:3]) < 1.0)
        v.lead(5)
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        report(v, (0, 0, 0))
    finally:
        v.close()


def t_stay_at_b(a):
    """MLT_END 1: land around the load"""
    v = Lift(a, MLT_END=1)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        report(v, (60, 40, 0), home=False)
        check("landed around the load", all(1.5 < math.dist(d[:2], v.rows[-1][1:3]) < 4 for d in v.drones(v.rows[-1])))
    finally:
        v.close()


def t_lower_here(a):
    """set the load down half way"""
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 25, 100)
        v.lead(4)
        v.after(8)
        p = v.rows[-1][1:3]
        v.wait(lambda: v.phase() == 0, 400)
        v.after(1)
        report(v, (*p, 0))
    finally:
        v.close()


def t_emergency(a):
    """release now, in the air"""
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 15, 100)
        v.lead(6)
        v.wait(lambda: v.phase() == 0, 400)
        v.after(2)
        rel = v.released()
        check("all release", all(rel) and max(rel) - min(rel) < 0.5, str(rel))
        air = [r for r in v.rows if all(d[2] > 1 for d in v.drones(r))]
        check("distance kept", min(v.dmin(r) for r in air) > 3, f"{min(v.dmin(r) for r in air):.2f} m")
        check("landed", not any(v.armed))
    finally:
        v.close()


def t_weak(a):
    """drone 2 has only a quarter of its thrust left: it falls. The others let go of the load and fly home"""
    v = Lift(a)
    try:
        fly(v)
        v.wait(lambda: v.phase() == 4 and v.rows[-1][1] > 15, 100)
        t0 = v.t
        v.sim("motor 1 0.25")
        v.wait(lambda: any("JATUH" in t[2] or "MATI" in t[2] or "DEKAT" in t[2] for t in v.texts), 20)
        check("noticed", True, f"after {v.t - t0:.1f} s")
        v.wait(lambda: v.phase() == 0 or (not v.armed[0] and not v.armed[2]), 300)
        v.after(2)
        d = v.drones(v.rows[-1])
        check("the other two landed at their places", all(math.dist(d[i][:2], v.start_ne[i]) < 2 and d[i][2] < 0.3 for i in (0, 2)), str(d))
        near = min(math.dist(v.drones(r)[i][:3], v.drones(r)[k][:3]) for r in v.rows if r[0] > t0 and min(v.drones(r)[0][2], v.drones(r)[2][2]) > 1 for i, k in ((0, 2), (0, 1), (1, 2)))
        check("no collision", near > 2, f"{near:.2f} m")
    finally:
        v.close()


if __name__ == "__main__":
    tests = {k[2:]: f for k, f in globals().items() if k.startswith("t_")}
    p = argparse.ArgumentParser()
    p.add_argument("--copter", required=True)
    p.add_argument("--sim", required=True)
    p.add_argument("--speed", type=float, default=3)
    p.add_argument("-v", "--verbose", action="store_true")
    p.add_argument("tests", nargs="*")
    a = p.parse_args()
    a.copter, a.sim = os.path.abspath(a.copter), os.path.abspath(a.sim)
    random.seed(1)
    for name in a.tests or tests:
        print(name, flush=True)
        try:
            tests[name](a)
        except Exception as ex:
            check(name, False, repr(ex)[:900])
    print("FAILED: " + ", ".join(fails) if fails else "ALL PASSED")
    sys.exit(bool(fails))
