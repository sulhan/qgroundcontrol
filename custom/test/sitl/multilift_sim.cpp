// Physics for the multi-lift test: N multicopters, one rope each, one load. Every drone is flown by its own
// ArduCopter SITL through the JSON backend; all of them and the load advance in lockstep.
//   g++ -O3 -march=native -std=c++17 multilift_sim.cpp -o multilift_sim
//   multilift_sim <log.csv> <speed> <load kg> <rope m> <wind m/s> <ground at B m> <drone n,e> <drone n,e> ...
// stdin: "wind <m/s>", "motor <drone> <factor>" (all motors of a drone weaker)
#include <arpa/inet.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <thread>
#include <vector>

struct V {
    double x = 0, y = 0, z = 0;
    V operator+(V b) const { return { x + b.x, y + b.y, z + b.z }; }
    V operator-(V b) const { return { x - b.x, y - b.y, z - b.z }; }
    V operator*(double k) const { return { x * k, y * k, z * k }; }
    double dot(V b) const { return x * b.x + y * b.y + z * b.z; }
    V cross(V b) const { return { y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x }; }
    double len() const { return std::sqrt(dot(*this)); }
};
struct Q {
    double w = 1, x = 0, y = 0, z = 0;
    V rot(V v) const { V u{ x, y, z }; V t = u.cross(v) * 2; return v + t * w + u.cross(t); }
    V inv(V v) const { return Q{ w, -x, -y, -z }.rot(v); }
    void step(V g, double dt)
    {
        Q d{ -x * g.x - y * g.y - z * g.z, w * g.x + y * g.z - z * g.y, w * g.y - x * g.z + z * g.x, w * g.z + x * g.y - y * g.x };
        w += d.w * dt / 2; x += d.x * dt / 2; y += d.y * dt / 2; z += d.z * dt / 2;
        double n = std::sqrt(w * w + x * x + y * y + z * z);
        w /= n; x /= n; y /= n; z /= n;
    }
};

constexpr double G = 9.80665;
// small drone. HEAVY=1 in the environment: a drone of the 25-50 kg payload class
double M = 8.0, ARM = 0.354, TMAX = 65.0, IXY = 0.32, IZ = 0.55, HOOK = 0.08, TAU = 0.04, CDA = 0.12, LOAD_CDA = 0.3;
double K = 4000.0, C = 60.0;                    // rope spring and damping
constexpr double DT = 1.0 / 1200;
constexpr int SUB = 4;

struct Drone {
    V p, v, w, acc;
    Q q;
    double u[4] = {}, tension = 0, power = 1;
    bool hooked = true;
    int fd = -1;
    sockaddr_in peer{};
    uint16_t pwm[16] = {};
};

int main(int argc, char **argv)
{
    if (argc < 9) return 1;
    if (getenv("HEAVY")) {
        M = 45; ARM = 0.75; TMAX = 430; IXY = 9; IZ = 16; HOOK = 0.3; TAU = getenv("ML_TAU") ? atof(getenv("ML_TAU")) : 0.1; CDA = 0.5; LOAD_CDA = 1.0;
        K = 12000; C = 400;
    }
    FILE *log = fopen(argv[1], "w");
    const double speed = atof(argv[2]), ML = atof(argv[3]), ROPE = atof(argv[4]), GB = atof(argv[6]);
    double wind = atof(argv[5]);
    std::vector<Drone> d(argc - 7);
    for (size_t i = 0; i < d.size(); ++i) {
        sscanf(argv[7 + i], "%lf,%lf", &d[i].p.x, &d[i].p.y);
        d[i].fd = socket(AF_INET, SOCK_DGRAM, 0);
        sockaddr_in a{};
        a.sin_family = AF_INET;
        a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        a.sin_port = htons(9002 + 10 * i);
        if (bind(d[i].fd, reinterpret_cast<sockaddr *>(&a), sizeof a)) { perror("bind"); return 1; }
    }
    fcntl(0, F_SETFL, O_NONBLOCK);
    V lp, lv;
    std::mt19937 rng(4);
    std::normal_distribution<double> gauss;
    V gust;
    // the ground is GB higher from 20 m north on
    auto ground = [&](const V &p) { return p.x > 20 ? -GB : 0.0; };
    const auto t0 = std::chrono::steady_clock::now();
    for (uint64_t n = 0;; ++n) {
        const double t = n * DT;
        for (Drone &k : d) {
            struct { uint16_t magic, rate; uint32_t count; uint16_t pwm[32]; } pkt;
            socklen_t len = sizeof k.peer;
            recvfrom(k.fd, &pkt, sizeof pkt, 0, reinterpret_cast<sockaddr *>(&k.peer), &len);
            memcpy(k.pwm, pkt.pwm, sizeof k.pwm);
            // SERVO10 = gripper. On the ground next to the load the operator puts the rope in
            if (k.pwm[9] > 900 && k.pwm[9] < 1300) k.hooked = false;
            else if (k.v.len() < 1e-6 && (k.p - lp).len() < ROPE) k.hooked = true;
        }
        char cmd[80];
        const ssize_t got = n % 120 ? 0 : read(0, cmd, sizeof cmd - 1);
        if (got > 0) {
            cmd[got] = 0;
            int i; double f;
            if (sscanf(cmd, "wind %lf", &f) == 1) wind = f;
            if (sscanf(cmd, "motor %d %lf", &i, &f) == 2) d[i].power = f;
        }
        for (int s = 0; s < SUB; ++s) {
            const double dt = DT / SUB;
            const double a = dt / 2.0, sg = 0.25 * wind * std::sqrt(2 * a);           // gusts: 25 %, 2 s
            gust = gust + gust * -a + V{ gauss(rng) * sg, gauss(rng) * sg, gauss(rng) * sg * 0.4 };
            const V air = V{ wind * 0.8, wind * 0.6, 0 } + gust;
            V lf{ 0, 0, ML * G };
            const V lr = air - lv;
            lf = lf + lr * (0.5 * 1.2 * LOAD_CDA * lr.len());
            for (Drone &k : d) {
                static const double sx[4] = { 1, -1, 1, -1 }, sy[4] = { 1, -1, -1, 1 }, sz[4] = { 1, 1, -1, -1 };
                double T = 0;
                V m;
                for (int i = 0; i < 4; ++i) {
                    const double c = std::fmin(1, std::fmax(0, (k.pwm[i] - 1000) / 1000.0));
                    k.u[i] += (c - k.u[i]) * dt / TAU;
                    const double f = TMAX * k.power * (0.35 * k.u[i] + 0.65 * k.u[i] * k.u[i]);
                    T += f;
                    m = m + V{ -sy[i] * ARM * f, sx[i] * ARM * f, sz[i] * 0.03 * f };
                }
                const V hook = k.q.rot({ 0, 0, HOOK });
                const V r = lp - (k.p + hook);
                const double l = r.len();
                V pull;
                k.tension = 0;
                if (k.hooked && l > ROPE) {
                    const V e = r * (1 / l);
                    k.tension = std::fmax(0, K * (l - ROPE) + C * (lv - k.v).dot(e));
                    pull = e * k.tension;
                    lf = lf - pull;
                    m = m + k.q.inv(hook.cross(pull));
                }
                const V vr = air - k.v;
                V f = k.q.rot({ 0, 0, -T }) + pull + vr * (0.5 * 1.2 * CDA * vr.len() + 0.25);
                const double g = ground(k.p);
                if (k.p.z >= g - 1e-3 && f.z + M * G > 0) {       // standing on the ground
                    k.acc = { 0, 0, -G };
                    k.v = k.w = {};
                    k.p.z = g;
                    continue;
                }
                k.acc = f * (1 / M);
                m = m - V{ k.w.x * 0.15, k.w.y * 0.15, k.w.z * 0.1 };
                const V iw{ k.w.x * IXY, k.w.y * IXY, k.w.z * IZ };
                const V mm = m - k.w.cross(iw);
                k.w = k.w + V{ mm.x / IXY, mm.y / IXY, mm.z / IZ } * dt;
                k.q.step(k.w, dt);
                k.v = k.v + (k.acc + V{ 0, 0, G }) * dt;
                k.p = k.p + k.v * dt;
            }
            const double g = ground(lp);
            if (lp.z > g) {                                       // load on the ground, with friction
                const double N = std::fmax(0, 20000 * (lp.z - g) + 800 * lv.z);
                lf.z -= N;
                const double h = std::hypot(lv.x, lv.y);
                const double fr = std::fmin(0.5 * N, h * ML / dt * 0.5) / (h + 1e-9);
                lf.x -= lv.x * fr;
                lf.y -= lv.y * fr;
            }
            lv = lv + lf * (dt / ML);
            lp = lp + lv * dt;
        }
        for (Drone &k : d) {
            const V a = k.q.inv(k.acc);
            char b[512];
            const int len = snprintf(b, sizeof b,
                "\n{\"timestamp\":%.6f,\"imu\":{\"gyro\":[%.6f,%.6f,%.6f],\"accel_body\":[%.5f,%.5f,%.5f]},"
                "\"position\":[%.4f,%.4f,%.4f],\"quaternion\":[%.7f,%.7f,%.7f,%.7f],\"velocity\":[%.4f,%.4f,%.4f]}\n",
                t + DT, k.w.x, k.w.y, k.w.z, a.x, a.y, a.z, k.p.x, k.p.y, k.p.z, k.q.w, k.q.x, k.q.y, k.q.z, k.v.x, k.v.y, k.v.z);
            sendto(k.fd, b, len, 0, reinterpret_cast<sockaddr *>(&k.peer), sizeof k.peer);
        }
        if (n % 120 == 0) {
            fprintf(log, "%.1f %.2f %.2f %.2f", t, lp.x, lp.y, -lp.z);
            for (Drone &k : d) {
                const V up = k.q.rot({ 0, 0, 1 });
                fprintf(log, " %.2f %.2f %.2f %.1f %d %.1f", k.p.x, k.p.y, -k.p.z, k.tension, k.hooked, std::acos(up.z) * 57.3);
            }
            fputc('\n', log);
            fflush(log);
        }
        if (n % 12 == 0) std::this_thread::sleep_until(t0 + std::chrono::duration<double>(t / speed));
    }
}
