// Standalone unit tests for SurfaceModel (track altitude, sloped fields) and TreePlanner
// (spraying tree by tree). Pure C++17, no Qt, no test framework.
// Build:  g++ -std=c++17 -O2 -Wall -Wextra -I../src/Agri SurfaceTreeTest.cc ../src/Agri/SurfaceModel.cc
//             ../src/Agri/TreePlanner.cc ../src/Agri/SprayPlanner.cc -o surfacetest

#include "SprayPlanner.h"
#include "SurfaceModel.h"
#include "TreePlanner.h"

#include <cmath>
#include <cstdio>
#include <algorithm>
#include <random>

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

// ------------------------------------------------------------------------------- surface
static void testSurface()
{
    std::printf("SurfaceModel\n");

    CHECK(!SurfaceModel().valid(), "empty model invalid");

    // one sample: flat at its height
    SurfaceModel one({ { { 10, 10 }, 7.5 } });
    CHECK(near(one.at({ -200, 300 }), 7.5, 1e-9) && near(one.slopeDeg(), 0, 1e-6), "one sample -> flat");

    // two samples: slope along their line, flat across it
    SurfaceModel two({ { { 0, 0 }, 0 }, { { 0, 100 }, 10 } });
    CHECK(near(two.at({ 0, 50 }), 5, 1e-6), "two samples: midpoint %.3f", two.at({ 0, 50 }));
    CHECK(near(two.at({ 40, 50 }), 5, 0.05), "two samples: flat across the line (%.3f)", two.at({ 40, 50 }));
    CHECK(near(two.uphillBearingDeg(), 0, 0.5), "rises to the north (%.1f)", two.uphillBearingDeg());

    // uniform slope (corners of a 100 x 60 m field rising 15 m to the east): exact everywhere
    auto plane = [](const Vec2 &p) { return 2.0 + 0.15 * p.x + 0.02 * p.y; };
    std::vector<ElevationSample> corners;
    for (const Vec2 &p : std::vector<Vec2> { { 0, 0 }, { 100, 0 }, { 100, 60 }, { 0, 60 } }) {
        corners.push_back({ p, plane(p) });
    }
    SurfaceModel slope(corners);
    double worst = 0;
    for (double x = -20; x <= 120; x += 7) {
        for (double y = -20; y <= 80; y += 7) {
            worst = std::fmax(worst, std::fabs(slope.at({ x, y }) - plane({ x, y })));
        }
    }
    CHECK(worst < 1e-6, "plane reproduced exactly (max err %.2e m)", worst);
    CHECK(near(slope.slopeDeg(), std::atan(std::hypot(0.15, 0.02)) * 180 / 3.14159265358979, 1e-6), "slope %.3f deg", slope.slopeDeg());
    CHECK(near(slope.uphillBearingDeg(), std::atan2(0.15, 0.02) * 180 / 3.14159265358979, 1e-6), "uphill bearing %.2f", slope.uphillBearingDeg());

    // non-planar: a ridge in the middle of the field is a sample -> passes through all samples
    std::vector<ElevationSample> ridge = corners;
    ridge.push_back({ { 50, 30 }, plane({ 50, 30 }) + 4.0 });
    SurfaceModel bumpy(ridge);
    bool exact = true;
    for (const ElevationSample &s : ridge) {
        exact = exact && near(bumpy.at(s.p), s.z, 1e-9);
    }
    CHECK(exact, "surface passes through every sample");
    auto bump = [&](const Vec2 &p) { return bumpy.at(p) - plane(p); };
    CHECK(bump({ 50, 30 }) > bump({ 20, 30 }) + 1.0 && bump({ 50, 30 }) > bump({ 80, 30 }) + 1.0,
          "ridge stays above its sides (%.2f vs %.2f / %.2f)", bump({ 50, 30 }), bump({ 20, 30 }), bump({ 80, 30 }));
    // bounded by the samples (no overshoot of IDW residuals)
    double lo = 1e9, hi = -1e9;
    for (double x = 0; x <= 100; x += 2) {
        for (double y = 0; y <= 60; y += 2) {
            const double r = bumpy.at({ x, y }) - plane({ x, y });
            lo = std::fmin(lo, r);
            hi = std::fmax(hi, r);
        }
    }
    CHECK(lo > -1.0 && hi <= 4.0 + 1e-9, "residual inside the sample residuals (%.2f .. %.2f)", lo, hi);
}

// ------------------------------------------------------------------------------- densify
static void testDensify()
{
    std::printf("densifyForSurface\n");
    // uniform slope: straight legs already follow it, nothing added
    SurfaceModel slope({ { { 0, 0 }, 0 }, { { 100, 0 }, 20 }, { { 100, 100 }, 20 }, { { 0, 100 }, 0 } });
    std::vector<PathPoint> path = { { { 0, 10 }, true }, { { 100, 10 }, false }, { { 100, 20 }, true }, { { 0, 20 }, false } };
    std::vector<PathPoint> d = densifyForSurface(path, slope);
    CHECK(d.size() == path.size(), "planar slope: no extra points (%zu)", d.size());

    // ridge: points are added, every straight 3D leg stays within the tolerance
    SurfaceModel ridge({ { { 0, 0 }, 0 }, { { 100, 0 }, 0 }, { { 100, 100 }, 0 }, { { 0, 100 }, 0 }, { { 50, 50 }, 6 } });
    std::vector<PathPoint> lanes;
    for (int i = 0; i <= 20; ++i) {
        const double x = 2.5 + i * 5.0;
        lanes.push_back({ { x, (i % 2) ? 98.0 : 2.0 }, true });
        lanes.push_back({ { x, (i % 2) ? 2.0 : 98.0 }, false });
    }
    const double before = maxSurfaceDeviation(lanes, ridge);
    std::vector<PathPoint> dl = densifyForSurface(lanes, ridge, 0.25);
    const double after = maxSurfaceDeviation(dl, ridge, 0.25);
    CHECK(before > 1.0, "ridge: straight lanes miss the surface by %.2f m", before);
    CHECK(after <= 0.30, "ridge: densified legs within 0.3 m (%.3f m, %zu -> %zu points)", after, lanes.size(), dl.size());
    CHECK(dl.size() < lanes.size() * 12, "reasonable number of points (%zu)", dl.size());
    // sprayer state is kept: added points inherit their leg, original points unchanged
    bool okFlags = true;
    size_t k = 0;
    for (size_t i = 0; i + 1 < lanes.size(); ++i) {
        while (k < dl.size() && !(dl[k].p.x == lanes[i].p.x && dl[k].p.y == lanes[i].p.y)) {
            ++k;
        }
        okFlags = okFlags && (k < dl.size()) && (dl[k].sprayToNext == lanes[i].sprayToNext);
        size_t m = k + 1;
        while (m < dl.size() && !(dl[m].p.x == lanes[i + 1].p.x && dl[m].p.y == lanes[i + 1].p.y)) {
            okFlags = okFlags && (dl[m].sprayToNext == lanes[i].sprayToNext);
            ++m;
        }
        k = m;
    }
    CHECK(okFlags, "added points keep the sprayer state of their leg");

    // whole spray plan on a 1 ha slope with a hump, mission commands consistent
    Ring field = { { 0, 0 }, { 100, 0 }, { 100, 100 }, { 0, 100 } };
    SprayParams prm;
    prm.swathWidth = 5;
    SprayPlan plan = planSpray(field, {}, prm);
    CHECK(plan.error == PlanError::None, "1 ha plan");
    SurfaceModel hill({ { { 0, 0 }, 0 }, { { 100, 0 }, 12 }, { { 100, 100 }, 20 }, { { 0, 100 }, 8 }, { { 40, 60 }, 16 } });
    const size_t n0 = plan.path.size();
    const auto cmds0 = buildMissionCommands(plan);
    plan.path = densifyForSurface(plan.path, hill, 0.25);
    const auto cmds = buildMissionCommands(plan);
    int on0 = 0, on1 = 0, wp1 = 0;
    for (const auto &c : cmds0) { on0 += (c.type == CommandType::SprayerOn); }
    for (const auto &c : cmds) { on1 += (c.type == CommandType::SprayerOn); wp1 += (c.type == CommandType::Waypoint); }
    CHECK(on0 == on1, "same number of sprayer-on commands after densify (%d vs %d)", on0, on1);
    CHECK(wp1 == static_cast<int>(plan.path.size()) && plan.path.size() > n0, "waypoints %d (was %zu)", wp1, n0);
    CHECK(maxSurfaceDeviation(plan.path, hill, 0.5) <= 0.30, "route within 0.3 m of the hill surface");
}

// ------------------------------------------------------------- automatic recording (dense, noisy)
static void testDenseSamples()
{
    std::printf("dense samples (Rekam otomatis)\n");
    // passing the same spot twice: averaged into one sample, no spike between
    std::vector<ElevationSample> twice = { { { 0, 0 }, 2.0 }, { { 0.8, 0.4 }, 2.6 }, { { 40, 0 }, 6.0 } };
    const std::vector<ElevationSample> merged = mergeCloseSamples(twice, 1.5);
    CHECK(merged.size() == 2, "close pair merged (%zu)", merged.size());
    CHECK(near(merged[0].z, 2.3, 1e-9) && near(merged[0].p.x, 0.4, 1e-9) && near(merged[0].p.y, 0.2, 1e-9),
          "merged sample = average (%.2f at %.2f,%.2f)", merged[0].z, merged[0].p.x, merged[0].p.y);
    SurfaceModel m(twice);
    CHECK(m.samples().size() == 2 && near(m.at({ 0.4, 0.2 }), 2.3, 1e-9), "model uses the merged sample");
    CHECK(mergeCloseSamples({ { { 0, 0 }, 1 }, { { 2, 0 }, 2 } }, 1.5).size() == 2, "2 m apart: kept");

    // a slope recorded every 8 m, radar over canopy: +-1 m noise
    std::vector<ElevationSample> dense;
    unsigned seed = 7;
    auto rnd = [&seed]() { seed = seed * 1103515245u + 12345u; return ((seed >> 8) % 1000) / 1000.0 - 0.5; };
    for (int i = 0; i <= 12; ++i) {
        for (int j = 0; j <= 12; ++j) {
            const Vec2 p { i * 8.0, j * 8.0 };
            dense.push_back({ p, 0.12 * p.x + 0.05 * p.y + 2.0 * rnd() });
        }
    }
    SurfaceModel noisy(dense);
    CHECK(near(noisy.slopeDeg(), std::atan(std::hypot(0.12, 0.05)) * 180 / 3.14159265358979, 0.5),
          "slope from noisy dense samples %.2f deg", noisy.slopeDeg());
    Ring field = { { 0, 0 }, { 96, 0 }, { 96, 96 }, { 0, 96 } };
    SprayParams prm;
    prm.swathWidth = 4;
    SprayPlan plan = planSpray(field, {}, prm);
    CHECK(plan.error == PlanError::None, "plan on the dense field");
    const size_t n0 = plan.path.size();
    const std::vector<PathPoint> free = densifyForSurface(plan.path, noisy, 0.25);
    double tol = 0;
    const std::vector<PathPoint> capped = densifyForSurfaceBudget(plan.path, noisy, 0.25, 60, &tol);
    std::printf("  free +%zu, capped +%zu at tol %.2f\n", free.size() - n0, capped.size() - n0, tol);
    CHECK(capped.size() <= n0 + 60 || tol >= 0.25 * 32 - 1e-9, "budget: %zu points added (limit 60), tol %.2f m",
          capped.size() - n0, tol);
    CHECK(free.size() > n0 + 60 && tol > 0.25, "tolerance raised only when needed (%.2f m, free %zu)", tol, free.size() - n0);
    CHECK(maxSurfaceDeviation(capped, noisy, 0.5) <= maxSurfaceDeviation(plan.path, noisy, 0.5) + 1e-9,
          "capped route still closer to the surface than straight lanes (%.2f vs %.2f m)",
          maxSurfaceDeviation(capped, noisy, 0.5), maxSurfaceDeviation(plan.path, noisy, 0.5));
    double tol2 = 0;
    const std::vector<PathPoint> roomy = densifyForSurfaceBudget(plan.path, noisy, 0.25, 100000, &tol2);
    CHECK(near(tol2, 0.25, 1e-12) && roomy.size() == free.size(), "large budget: same as densifyForSurface");
}

// ------------------------------------------------------------------------------- trees
static void testTrees()
{
    std::printf("TreePlanner\n");
    CHECK(sprayDurationS(0.25, 2.0) == 8, "0.25 L at 2 L/min = 7.5 s -> 8 s (%d)", sprayDurationS(0.25, 2.0));
    CHECK(sprayDurationS(0.01, 2.0) == 1, "tiny dose -> at least 1 s");
    CHECK(sprayDurationS(0.0, 2.0) == 0, "no dose -> no spraying");

    CHECK(planTrees({}, TreeParams()).error == TreePlanError::NoTrees, "no trees");
    TreeParams bad;
    bad.hoverFlowLpm = 0;
    CHECK(planTrees({ { { 0, 0 }, 10, 0.2 } }, bad).error == TreePlanError::ParamsInvalid, "zero flow invalid");

    // 3 trees, second without dose
    std::vector<Tree> trees = { { { 0, 0 }, 11.0, 0.3 }, { { 9, 0 }, 12.0, 0.0 }, { { 18, 0 }, 13.5, 0.5 } };
    TreeParams prm;
    prm.hoverFlowLpm = 3.0;
    prm.tankLiters = 10;
    prm.hasStart = true;
    prm.start = { 0, -20 };
    TreePlan plan = planTrees(trees, prm);
    CHECK(plan.error == TreePlanError::None, "plan ok");
    // ChangeSpeed, SprayerOff, then per tree WP [On Hover Off]
    CHECK(plan.commands.size() == 2 + 4 + 1 + 4, "command count %zu", plan.commands.size());
    CHECK(plan.commands[2].type == TreeCmdType::Waypoint && plan.commands[3].type == TreeCmdType::SprayerOn
          && plan.commands[4].type == TreeCmdType::Hover && plan.commands[5].type == TreeCmdType::SprayerOff, "tree 1: WP, on, hover, off");
    CHECK(plan.commands[4].seconds == 6 && near(plan.commands[4].flightAlt, 11.0, 1e-9), "hover 6 s at 11 m");
    CHECK(plan.commands[6].type == TreeCmdType::Waypoint && plan.commands[7].type == TreeCmdType::Waypoint, "tree without dose: waypoint only");
    CHECK(plan.commands[9].type == TreeCmdType::Hover && plan.commands[9].seconds == 10 && plan.commands[9].tree == 2, "tree 3: 10 s");
    CHECK(near(plan.litersRequired, 0.8, 1e-9), "liters %.3f", plan.litersRequired);
    CHECK(near(plan.distanceM, 20 + 18 + std::hypot(18, 20), 1e-9), "distance start -> trees -> start %.2f", plan.distanceM);
    CHECK(plan.refillsRequired == 0, "no refill");

    // refills: 30 trees x 0.5 L, 10 L tank -> refill on tree 21 (index 20)
    std::vector<Tree> many;
    for (int i = 0; i < 30; ++i) {
        many.push_back({ { i * 9.0, 0 }, 10, 0.5 });
    }
    prm.hoverFlowLpm = 2.0;   // 15 s per tree, 0.5 L exactly
    TreePlan big = planTrees(many, prm);
    CHECK(big.refillsRequired == 1 && big.refillBefore.size() == 1 && big.refillBefore[0] == 20,
          "refill on tree index %d (%d refills)", big.refillBefore.empty() ? -1 : big.refillBefore[0], big.refillsRequired);
    CHECK(near(big.sprayTimeS, 30 * 15, 1e-9), "spray time %.0f s", big.sprayTimeS);

    // ordering: a scrambled 6 x 5 grid (9 m palm spacing) comes back as a short tour
    std::vector<Vec2> grid;
    std::mt19937 rng(7);
    for (int r = 0; r < 5; ++r) {
        for (int c = 0; c < 6; ++c) {
            grid.push_back({ c * 9.0 + ((r % 2) ? 4.5 : 0.0), r * 7.8 });
        }
    }
    std::shuffle(grid.begin(), grid.end(), rng);
    const std::vector<int> order = orderTrees(grid, true, { -10, -10 });
    std::vector<bool> seen(grid.size(), false);
    bool perm = order.size() == grid.size();
    for (int i : order) {
        perm = perm && i >= 0 && i < static_cast<int>(grid.size()) && !seen[i];
        if (perm) seen[i] = true;
    }
    CHECK(perm, "order is a permutation");
    double len = std::hypot(grid[order[0]].x + 10, grid[order[0]].y + 10);
    for (size_t i = 1; i < order.size(); ++i) {
        len += std::hypot(grid[order[i]].x - grid[order[i - 1]].x, grid[order[i]].y - grid[order[i - 1]].y);
    }
    // 30 trees about 8.6 m apart: an ideal tour is ~29 x 8.6 = 250 m (+ start leg)
    CHECK(len < 330, "tour length %.0f m", len);
    double scrambled = 0;
    for (size_t i = 1; i < grid.size(); ++i) {
        scrambled += std::hypot(grid[i].x - grid[i - 1].x, grid[i].y - grid[i - 1].y);
    }
    CHECK(len < scrambled * 0.5, "much shorter than the scrambled order (%.0f vs %.0f m)", len, scrambled);
    CHECK(orderTrees({}, false, {}).empty() && orderTrees({ { 1, 1 } }, false, {}).size() == 1, "0 and 1 tree");
}

int main()
{
    testSurface();
    testDensify();
    testDenseSamples();
    testTrees();
    std::printf("%d checks, %d failed\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
