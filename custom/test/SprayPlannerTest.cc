// Standalone unit tests for the spray-route engine (no Qt, no test framework).
// Build:  g++ -std=c++17 -O2 -Wall -Wextra -I../src/Agri SprayPlannerTest.cc ../src/Agri/SprayPlanner.cc -o spraytest
// Run:    ./spraytest            (all tests)
//         ./spraytest --dump N   (print JSON of scenario N for plotting)

#include "SprayPlanner.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>

using namespace agri;

static int g_failures = 0;
static int g_checks   = 0;

#define CHECK(cond, ...)                                                   \
    do {                                                                   \
        ++g_checks;                                                        \
        if (!(cond)) {                                                     \
            ++g_failures;                                                  \
            std::printf("  FAIL %s:%d: %s | ", __FILE__, __LINE__, #cond); \
            std::printf(__VA_ARGS__);                                      \
            std::printf("\n");                                             \
        }                                                                  \
    } while (0)

static bool near(double a, double b, double tol) { return std::fabs(a - b) <= tol; }

// ---------------------------------------------------------------- geometry helpers
static double distPointSeg(const Vec2 &p, const Vec2 &a, const Vec2 &b)
{
    const double dx = b.x - a.x, dy = b.y - a.y;
    const double l2 = dx * dx + dy * dy;
    double t = l2 > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2 : 0.0;
    t = std::fmax(0.0, std::fmin(1.0, t));
    const double cx = a.x + t * dx - p.x, cy = a.y + t * dy - p.y;
    return std::sqrt(cx * cx + cy * cy);
}

static double distToBoundary(const Vec2 &p, const Ring &r)
{
    double d = 1e300;
    for (size_t i = 0; i < r.size(); ++i) {
        d = std::fmin(d, distPointSeg(p, r[i], r[(i + 1) % r.size()]));
    }
    return d;
}

static bool insidePolygon(const Vec2 &p, const Ring &r)
{
    bool in = false;
    for (size_t i = 0, j = r.size() - 1; i < r.size(); j = i++) {
        if (((r[i].y > p.y) != (r[j].y > p.y))
            && (p.x < (r[j].x - r[i].x) * (p.y - r[i].y) / (r[j].y - r[i].y) + r[i].x)) {
            in = !in;
        }
    }
    return in;
}

/// Distance from point to polygon as a solid region (0 inside).
static double distToRegion(const Vec2 &p, const Ring &r)
{
    return insidePolygon(p, r) ? 0.0 : distToBoundary(p, r);
}

struct LegStats {
    double minEdge   = 1e300;   // min distance of spray samples to field boundary
    bool   outside   = false;   // a spray sample outside the field
    double minObsSpray   = 1e300;
    double minObsTransit = 1e300;
};

static LegStats sampleLegs(const SprayPlan &plan, const Ring &field, const std::vector<Ring> &obs)
{
    LegStats st;
    for (size_t i = 0; i + 1 < plan.path.size(); ++i) {
        const Vec2 a = plan.path[i].p, b = plan.path[i + 1].p;
        const double len = std::hypot(b.x - a.x, b.y - a.y);
        const int n = std::max(2, static_cast<int>(len / 0.25));
        for (int k = 0; k <= n; ++k) {
            const double t = static_cast<double>(k) / n;
            const Vec2 p{a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t};
            for (const Ring &o : obs) {
                const double d = distToRegion(p, o);
                if (plan.path[i].sprayToNext) {
                    st.minObsSpray = std::fmin(st.minObsSpray, d);
                } else {
                    st.minObsTransit = std::fmin(st.minObsTransit, d);
                }
            }
            if (plan.path[i].sprayToNext) {
                if (!insidePolygon(p, field) && distToBoundary(p, field) > 1e-6) {
                    st.outside = true;
                }
                st.minEdge = std::fmin(st.minEdge, distToBoundary(p, field));
            }
        }
    }
    return st;
}

static Ring rect(double x0, double y0, double x1, double y1) { return {{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}}; }

static Ring rotate(const Ring &r, double deg, const Vec2 &c = {0, 0})
{
    const double t = deg * 3.14159265358979323846 / 180.0, cs = std::cos(t), sn = std::sin(t);
    Ring out;
    for (const Vec2 &v : r) {
        const double x = v.x - c.x, y = v.y - c.y;
        out.push_back({c.x + x * cs - y * sn, c.y + x * sn + y * cs});
    }
    return out;
}


/// Simulates ArduPilot executing the command list: DO commands after a waypoint run when that
/// waypoint is reached. Checks that the pump is on exactly on spray legs and off at the end.
static bool checkCommands(const SprayPlan &p, std::string &why)
{
    const std::vector<MissionCommand> cmds = buildMissionCommands(p);
    if (cmds.size() != 2 + p.path.size() + 2 * static_cast<size_t>(p.segmentCount)) {
        why = "count " + std::to_string(cmds.size());
        return false;
    }
    if (cmds[0].type != CommandType::ChangeSpeed || cmds[1].type != CommandType::SprayerOff) {
        why = "preamble";
        return false;
    }
    bool pump = false;
    int wpIndex = -1;
    int onCount = 0;
    for (size_t i = 2; i < cmds.size(); ++i) {
        const MissionCommand &c = cmds[i];
        if (c.type == CommandType::Waypoint) {
            // Leg (wpIndex -> wpIndex+1) has just been flown with the current pump state
            if (wpIndex >= 0 && pump != p.path[wpIndex].sprayToNext) {
                why = "pump state wrong on leg " + std::to_string(wpIndex);
                return false;
            }
            ++wpIndex;
            if (std::hypot(c.p.x - p.path[wpIndex].p.x, c.p.y - p.path[wpIndex].p.y) > 1e-9) {
                why = "waypoint position";
                return false;
            }
        } else if (c.type == CommandType::SprayerOn) {
            if (pump) { why = "double on"; return false; }
            pump = true;
            ++onCount;
        } else if (c.type == CommandType::SprayerOff) {
            if (!pump) { why = "double off"; return false; }
            pump = false;
        }
    }
    if (pump) { why = "pump left on"; return false; }
    if (onCount != p.segmentCount) { why = "on count " + std::to_string(onCount); return false; }
    if (wpIndex + 1 != static_cast<int>(p.path.size())) { why = "waypoint count"; return false; }
    return true;
}

// ---------------------------------------------------------------- scenarios (also used by --dump)
struct Scenario {
    const char *name;
    Ring field;
    std::vector<Ring> obstacles;
    SprayParams prm;
};

static std::vector<Scenario> scenarios()
{
    std::vector<Scenario> s;

    SprayParams base;
    base.swathWidth = 5; base.edgeMargin = 0; base.obstacleMargin = 2; base.minSegment = 0;
    base.speed = 5; base.doseLPerHa = 10; base.tankLiters = 2;

    s.push_back({"rect_ns", rect(0, 0, 100, 50), {}, base});                       // 0

    SprayParams ew = base; ew.laneBearingDeg = 90;
    s.push_back({"rect_ew", rect(0, 0, 100, 50), {}, ew});                         // 1

    SprayParams obsP = base; obsP.edgeMargin = 1;
    s.push_back({"rect_obstacle", rect(0, 0, 100, 60), {rect(40, 20, 55, 32)}, obsP});   // 2

    SprayParams lP = base; lP.edgeMargin = 1.5; lP.laneBearingDeg = 0;
    s.push_back({"l_shape", {{0, 0}, {80, 0}, {80, 30}, {30, 30}, {30, 70}, {0, 70}}, {}, lP});   // 3

    SprayParams rotP = base; rotP.laneBearingDeg = 150;   // long side of the rotated rectangle
    s.push_back({"rotated_rect", rotate(rect(0, 0, 120, 40), -60), {}, rotP});    // 4

    SprayParams multi = base; multi.edgeMargin = 1; multi.laneBearingDeg = 20; multi.swathWidth = 4;
    multi.hasEntryHint = true; multi.entryHint = {150, -20};
    s.push_back({"field_two_obstacles",
                 {{0, 0}, {110, -10}, {140, 50}, {90, 95}, {10, 80}},
                 {rotate(rect(40, 30, 52, 45), 15, {46, 37}), {{85, 55}, {95, 50}, {100, 62}, {88, 66}}},
                 multi});                                                          // 5
    return s;
}

static SprayPlan run(const Scenario &sc) { return planSpray(sc.field, sc.obstacles, sc.prm); }

// ---------------------------------------------------------------- tests
static void testRectNorthSouth()
{
    std::printf("rect north-south lanes\n");
    const Scenario sc = scenarios()[0];
    const SprayPlan p = run(sc);
    CHECK(p.error == PlanError::None, "error %d", (int)p.error);
    CHECK(p.laneCount == 20, "lanes %d", p.laneCount);
    CHECK(p.segmentCount == 20, "segments %d", p.segmentCount);
    CHECK(near(p.sprayLengthM, 1000.0, 1e-6), "spray %.3f", p.sprayLengthM);
    CHECK(near(p.coveredAreaM2, p.fieldAreaM2, 1e-6), "covered %.1f field %.1f", p.coveredAreaM2, p.fieldAreaM2);
    CHECK(near(p.transitLengthM, 19 * 5.0, 1e-6), "transit %.3f", p.transitLengthM);
    CHECK(near(p.litersRequired, 5.0, 1e-9), "liters %.4f", p.litersRequired);
    CHECK(near(p.flowLPerMin, 1.5, 1e-9), "flow %.4f", p.flowLPerMin);
    CHECK(p.refillsRequired == 2, "refills %d", p.refillsRequired);
    CHECK(near(p.sprayTimeS, 200.0, 1e-9), "spray time %.2f", p.sprayTimeS);
    // First leg starts bottom-left and goes north; second lane goes south.
    CHECK(near(p.path[0].p.x, 2.5, 1e-6) && near(p.path[0].p.y, 0.0, 1e-6), "start %.2f,%.2f", p.path[0].p.x, p.path[0].p.y);
    CHECK(p.path[0].sprayToNext && !p.path[1].sprayToNext, "spray flags");
    CHECK(near(p.path[1].p.y, 50.0, 1e-6) && near(p.path[2].p.y, 50.0, 1e-6) && near(p.path[3].p.y, 0.0, 1e-6), "snake");
    // Tank (2 L) is empty after exactly 400 m = 8 lanes; the refill point is reported at the
    // start of the first leg that can no longer be sprayed (lane 9, x = 42.5, bottom end).
    CHECK(p.refillPoints.size() == 2, "refill pts");
    if (p.refillPoints.size() == 2) {
        CHECK(near(p.refillPoints[0].x, 42.5, 1e-6) && near(p.refillPoints[0].y, 0.0, 1e-6),
              "refill1 %.2f,%.2f", p.refillPoints[0].x, p.refillPoints[0].y);
        CHECK(near(p.refillPoints[1].x, 82.5, 1e-6) && near(p.refillPoints[1].y, 0.0, 1e-6),
              "refill2 %.2f,%.2f", p.refillPoints[1].x, p.refillPoints[1].y);
    }
}

static void testRectEastWest()
{
    std::printf("rect east-west lanes\n");
    const SprayPlan p = run(scenarios()[1]);
    CHECK(p.error == PlanError::None, "error");
    CHECK(p.laneCount == 10, "lanes %d", p.laneCount);
    CHECK(near(p.sprayLengthM, 1000.0, 1e-6), "spray %.3f", p.sprayLengthM);
    for (size_t i = 0; i + 1 < p.path.size(); ++i) {
        if (p.path[i].sprayToNext) {
            CHECK(near(p.path[i].p.y, p.path[i + 1].p.y, 1e-6), "spray leg not east-west");
        }
    }
}

static void testMargins()
{
    std::printf("edge margin\n");
    Scenario sc = scenarios()[0];
    sc.prm.edgeMargin = 1.0;
    const SprayPlan p = run(sc);
    CHECK(p.error == PlanError::None, "error");
    CHECK(near(p.sprayLengthM, 20 * 48.0, 1e-6), "spray %.3f", p.sprayLengthM);
    const LegStats st = sampleLegs(p, sc.field, {});
    CHECK(!st.outside, "outside");
    CHECK(st.minEdge >= 1.0 - 1e-6, "edge %.4f", st.minEdge);

    sc.prm.edgeMargin = 4.0;   // larger than swath/2 -> first lane shifts inwards
    const SprayPlan q = run(sc);
    const LegStats sq = sampleLegs(q, sc.field, {});
    CHECK(q.error == PlanError::None, "error");
    CHECK(sq.minEdge >= 4.0 - 1e-6, "edge %.4f", sq.minEdge);
    CHECK(near(q.path[0].p.x, 4.0, 1e-6), "first lane x %.3f", q.path[0].p.x);
}

static void testObstacle()
{
    std::printf("obstacle keep-out and routing\n");
    const Scenario sc = scenarios()[2];
    const SprayPlan p = run(sc);
    CHECK(p.error == PlanError::None, "error");
    const LegStats st = sampleLegs(p, sc.field, sc.obstacles);
    CHECK(!st.outside, "outside");
    CHECK(st.minEdge >= 1.0 - 1e-6, "edge %.4f", st.minEdge);
    CHECK(st.minObsSpray >= 2.0 - 1e-6, "obs spray %.4f", st.minObsSpray);
    CHECK(st.minObsTransit >= 2.0 - 1e-6, "obs transit %.4f", st.minObsTransit);
    CHECK(!p.routingFallback, "fallback");
    CHECK(p.segmentCount > p.laneCount, "split lanes %d/%d", p.segmentCount, p.laneCount);
}

static void testConcave()
{
    std::printf("concave L-shaped field\n");
    const Scenario sc = scenarios()[3];
    const SprayPlan p = run(sc);
    CHECK(p.error == PlanError::None, "error");
    const LegStats st = sampleLegs(p, sc.field, {});
    CHECK(!st.outside, "outside");
    CHECK(st.minEdge >= 1.5 - 1e-6, "edge %.4f", st.minEdge);
}

static void testRotated()
{
    std::printf("rotated field, lanes parallel to its sides\n");
    const Scenario sc = scenarios()[4];
    const SprayPlan p = run(sc);
    CHECK(p.error == PlanError::None, "error");
    CHECK(near(p.coveredAreaM2, p.fieldAreaM2, 1.0), "covered %.2f field %.2f", p.coveredAreaM2, p.fieldAreaM2);
    CHECK(near(bestLaneBearing(sc.field), 150.0, 1e-6), "best %.3f", bestLaneBearing(sc.field));
    CHECK(p.laneCount == 8, "lanes %d", p.laneCount);
}

static void testBestBearing()
{
    std::printf("best lane bearing\n");
    CHECK(near(bestLaneBearing(rect(0, 0, 100, 50)), 90.0, 1e-9), "%.3f", bestLaneBearing(rect(0, 0, 100, 50)));
    CHECK(near(bestLaneBearing(rect(0, 0, 50, 100)), 0.0, 1e-9), "%.3f", bestLaneBearing(rect(0, 0, 50, 100)));
}

static void testEntryHint()
{
    std::printf("entry hint picks the nearest corner\n");
    Scenario sc = scenarios()[0];
    sc.prm.hasEntryHint = true;
    sc.prm.entryHint = {110, 60};   // beyond top-right corner
    const SprayPlan p = run(sc);
    CHECK(p.error == PlanError::None, "error");
    CHECK(near(p.path[0].p.x, 97.5, 1e-6) && near(p.path[0].p.y, 50.0, 1e-6), "start %.2f,%.2f", p.path[0].p.x, p.path[0].p.y);
    CHECK(near(p.sprayLengthM, 1000.0, 1e-6), "spray %.3f", p.sprayLengthM);
}

static void testErrors()
{
    std::printf("input validation\n");
    SprayParams prm;
    CHECK(planSpray({{0, 0}, {10, 0}}, {}, prm).error == PlanError::FieldInvalid, "2 vertices");
    CHECK(planSpray({{0, 0}, {10, 10}, {10, 0}, {0, 10}}, {}, prm).error == PlanError::FieldInvalid, "bow-tie");
    SprayParams bad = prm; bad.swathWidth = 0;
    CHECK(planSpray(rect(0, 0, 10, 10), {}, bad).error == PlanError::ParamsInvalid, "swath 0");
    bad = prm; bad.tankLiters = 0;
    CHECK(planSpray(rect(0, 0, 10, 10), {}, bad).error == PlanError::ParamsInvalid, "tank 0");
    bad = prm; bad.swathWidth = 0.2;
    CHECK(planSpray(rect(0, 0, 5000, 5000), {}, bad).error == PlanError::ParamsInvalid, "too many lanes");
    SprayParams big = prm; big.edgeMargin = 20;
    CHECK(planSpray(rect(0, 0, 30, 30), {}, big).error == PlanError::NoCoverage, "no coverage");
    // Duplicate closing vertex is tolerated.
    Ring closed = rect(0, 0, 20, 20); closed.push_back(closed.front());
    CHECK(planSpray(closed, {}, prm).error == PlanError::None, "closed ring");
}

static Ring randomPolygon(std::mt19937 &rng, Vec2 c, double rMin, double rMax, int n)
{
    std::uniform_real_distribution<double> ur(rMin, rMax), jitter(-0.3, 0.3);
    Ring r;
    for (int i = 0; i < n; ++i) {
        const double a = 2 * 3.14159265358979323846 * (i + 0.5 + jitter(rng)) / n;
        const double rr = ur(rng);
        r.push_back({c.x + rr * std::cos(a), c.y + rr * std::sin(a)});
    }
    return r;   // star-shaped -> simple
}

static void testMissionCommands()
{
    std::printf("mission command sequence (DO_SPRAYER placement)\n");
    for (const Scenario &sc : scenarios()) {
        const SprayPlan p = run(sc);
        std::string why;
        CHECK(checkCommands(p, why), "%s: %s", sc.name, why.c_str());
    }
    SprayPlan bad;
    bad.error = PlanError::NoCoverage;
    CHECK(buildMissionCommands(bad).empty(), "error plan must give no commands");
}

// Mission as a drone holds it: takeoff at home, the spray commands, RTL (no position), land at home.
static std::vector<StoredMissionItem> storedMission(const SprayPlan &p, const Vec2 &home)
{
    std::vector<StoredMissionItem> items;
    items.push_back({22, 0, true, home.y, home.x});                    // NAV_TAKEOFF at home
    for (const MissionCommand &c : buildMissionCommands(p)) {
        switch (c.type) {
        case CommandType::SprayerOn:   items.push_back({216, 1, false, 0, 0}); break;
        case CommandType::SprayerOff:  items.push_back({216, 0, false, 0, 0}); break;
        case CommandType::ChangeSpeed: items.push_back({178, 1, false, 0, 0}); break;
        case CommandType::Waypoint:    items.push_back({16, 0, true, c.p.y, c.p.x}); break;
        }
    }
    items.push_back({20, 0, false, 0, 0});                             // NAV_RETURN_TO_LAUNCH
    items.push_back({21, 0, true, home.y, home.x});                    // NAV_LAND at home
    return items;
}

static void testSprayedPositions()
{
    std::printf("sprayed positions read back from a drone mission\n");
    const Vec2 home {-60, -40};                                          // well outside every field
    for (const Scenario &sc : scenarios()) {
        const SprayPlan p = run(sc);
        const std::vector<GeoPoint> pts = sprayedPositions(storedMission(p, home));
        // every lane is sprayed between two waypoints: at least 2 points per sprayed segment
        CHECK(static_cast<int>(pts.size()) >= 2 * p.segmentCount && p.segmentCount > 0,
              "%s: %zu points for %d segments", sc.name, pts.size(), p.segmentCount);
        double worst = 0;
        bool homeSeen = false;
        for (const GeoPoint &g : pts) {
            const Vec2 v {g.longitude, g.latitude};
            worst = std::max(worst, distToRegion(v, sc.field));
            homeSeen = homeSeen || (std::fabs(v.x - home.x) < 1e-9 && std::fabs(v.y - home.y) < 1e-9);
        }
        CHECK(worst < 1e-6, "%s: sprayed point %.3f m outside the field", sc.name, worst);
        CHECK(!homeSeen, "%s: home / transit point counted as sprayed", sc.name);
    }

    // hand-made: two lanes, refill in between, transit points between the lanes are not sprayed
    std::vector<StoredMissionItem> m = {
        {22, 0, true, 0, 0},                                            // takeoff at home
        {16, 0, true, 10, 10}, {216, 1, false, 0, 0}, {16, 0, true, 30, 10}, {216, 0, false, 0, 0},
        {20, 0, false, 0, 0}, {16, 0, true, 5, 5},                      // refill: RTL, transit point
        {16, 0, true, 30, 14}, {216, 1, false, 0, 0}, {16, 0, true, 10, 14}, {16, 0, true, 9, 15},
        {216, 0, false, 0, 0}, {21, 0, true, 0, 0}};
    const std::vector<GeoPoint> pts = sprayedPositions(m);
    const std::vector<std::pair<double, double>> want = {{10, 10}, {30, 10}, {30, 14}, {10, 14}, {9, 15}};
    bool same = pts.size() == want.size();
    for (size_t i = 0; same && i < want.size(); i++) {
        same = pts[i].latitude == want[i].first && pts[i].longitude == want[i].second;
    }
    CHECK(same, "hand-made mission: %zu points", pts.size());

    // no DO_SPRAYER: not a spray mission, nothing to outline
    CHECK(sprayedPositions({{22, 0, true, 0, 0}, {16, 0, true, 1, 1}, {16, 0, true, 2, 2}}).empty(), "survey mission gives no points");
    // sprayer switched on twice in a row: lane start added once
    const std::vector<GeoPoint> twice = sprayedPositions({{16, 0, true, 1, 1}, {216, 1, false, 0, 0}, {216, 1, false, 0, 0}, {16, 0, true, 2, 2}});
    CHECK(twice.size() == 2, "double ON: %zu points", twice.size());
}

static void testRandomProperties()
{
    std::printf("randomised invariants (500 fields)\n");
    std::mt19937 rng(12345);
    std::uniform_real_distribution<double> u01(0, 1);
    int fallbacks = 0, runs = 0;
    for (int it = 0; it < 500; ++it) {
        const Ring field = randomPolygon(rng, {0, 0}, 40, 120, 4 + it % 9);
        std::vector<Ring> obs;
        const int nObs = it % 4;
        for (int k = 0; k < nObs; ++k) {
            Vec2 c{(u01(rng) - 0.5) * 80, (u01(rng) - 0.5) * 80};
            obs.push_back(randomPolygon(rng, c, 2, 9, 3 + k));
        }
        SprayParams prm;
        prm.swathWidth     = 3 + u01(rng) * 6;
        prm.laneBearingDeg = u01(rng) * 180;
        prm.edgeMargin     = u01(rng) * 3;
        prm.obstacleMargin = 1 + u01(rng) * 3;
        prm.minSegment     = 1;
        prm.hasEntryHint   = (it % 2) == 0;
        prm.entryHint      = {200, 200};
        const SprayPlan p = planSpray(field, obs, prm);
        if (p.error != PlanError::None) {
            CHECK(p.error == PlanError::NoCoverage, "iter %d error %d", it, (int)p.error);
            continue;
        }
        ++runs;
        const LegStats st = sampleLegs(p, field, obs);
        CHECK(!st.outside, "iter %d spray outside field", it);
        CHECK(st.minEdge >= prm.edgeMargin - 1e-6, "iter %d edge %.4f < %.4f", it, st.minEdge, prm.edgeMargin);
        CHECK(st.minObsSpray >= prm.obstacleMargin - 1e-6, "iter %d obs spray %.4f < %.4f", it, st.minObsSpray, prm.obstacleMargin);
        if (p.routingFallback) {
            ++fallbacks;
        } else {
            CHECK(st.minObsTransit >= prm.obstacleMargin - 1e-6, "iter %d obs transit %.4f < %.4f", it, st.minObsTransit, prm.obstacleMargin);
        }
        // Without obstacles and margins, coverage must be close to the field area.
        if (obs.empty() && prm.edgeMargin < 1e-9) {
            CHECK(std::fabs(p.coveredAreaM2 - p.fieldAreaM2) / p.fieldAreaM2 < 0.08, "iter %d coverage %.3f",
                  it, p.coveredAreaM2 / p.fieldAreaM2);
        }
        CHECK(p.refillsRequired == std::max(0, (int)std::ceil(p.litersRequired / prm.tankLiters - 1e-9) - 1),
              "iter %d refills", it);
        std::string why;
        CHECK(checkCommands(p, why), "iter %d commands: %s", it, why.c_str());
    }
    std::printf("  %d plans checked, %d routing fallbacks (obstacles overlapping)\n", runs, fallbacks);
}

// ---------------------------------------------------------------- JSON dump for plotting
static void dump(int idx)
{
    const auto all = scenarios();
    const Scenario &sc = all.at(idx);
    const SprayPlan p = run(sc);
    std::printf("{\"name\":\"%s\",\"field\":[", sc.name);
    for (size_t i = 0; i < sc.field.size(); ++i) std::printf("%s[%.3f,%.3f]", i ? "," : "", sc.field[i].x, sc.field[i].y);
    std::printf("],\"obstacles\":[");
    for (size_t k = 0; k < sc.obstacles.size(); ++k) {
        std::printf("%s[", k ? "," : "");
        for (size_t i = 0; i < sc.obstacles[k].size(); ++i) std::printf("%s[%.3f,%.3f]", i ? "," : "", sc.obstacles[k][i].x, sc.obstacles[k][i].y);
        std::printf("]");
    }
    std::printf("],\"path\":[");
    for (size_t i = 0; i < p.path.size(); ++i) std::printf("%s[%.3f,%.3f,%d]", i ? "," : "", p.path[i].p.x, p.path[i].p.y, p.path[i].sprayToNext ? 1 : 0);
    std::printf("],\"refill\":[");
    for (size_t i = 0; i < p.refillPoints.size(); ++i) std::printf("%s[%.3f,%.3f]", i ? "," : "", p.refillPoints[i].x, p.refillPoints[i].y);
    std::printf("],\"stats\":{\"field_m2\":%.1f,\"covered_m2\":%.1f,\"spray_m\":%.1f,\"transit_m\":%.1f,\"liters\":%.2f,\"refills\":%d,\"bearing\":%.1f,\"swath\":%.1f}}\n",
                p.fieldAreaM2, p.coveredAreaM2, p.sprayLengthM, p.transitLengthM, p.litersRequired, p.refillsRequired,
                sc.prm.laneBearingDeg, sc.prm.swathWidth);
}

int main(int argc, char **argv)
{
    if ((argc == 3) && (std::strcmp(argv[1], "--dump") == 0)) {
        dump(std::atoi(argv[2]));
        return 0;
    }
    testRectNorthSouth();
    testRectEastWest();
    testMargins();
    testObstacle();
    testConcave();
    testRotated();
    testBestBearing();
    testEntryHint();
    testErrors();
    testMissionCommands();
    testSprayedPositions();
    testRandomProperties();
    std::printf("\n%d checks, %d failures\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
