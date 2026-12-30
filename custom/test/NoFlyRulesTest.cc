// Standalone unit tests for nofly::planFenceSync / planParams (no-fly zones on the FC).
// Needs Qt Core only.
// Build:  g++ -std=c++17 -Wall -Wextra -fPIC -I../src/Core $(pkg-config --cflags Qt6Core)
//             NoFlyRulesTest.cc ../src/Core/NoFlyRules.cc $(pkg-config --libs Qt6Core) -o noflytest

#include "NoFlyRules.h"

#include <cstdio>

using namespace nofly;

static int g_failures = 0;
static int g_checks   = 0;

#define CHECK(cond, what)                                                          \
    do {                                                                           \
        ++g_checks;                                                                \
        if (!(cond)) {                                                             \
            ++g_failures;                                                          \
            std::printf("  FAIL %s:%d: %s | %s\n", __FILE__, __LINE__, #cond, what); \
        }                                                                          \
    } while (0)

static Ring square(double lat, double lon, double d = 0.0001)
{
    return { { lat, lon }, { lat, lon + d }, { lat - d, lon + d }, { lat - d, lon } };
}

static Ring readBack(const Ring &r)   // lat/lon as the FC stores them: int32 1e-7 deg
{
    Ring out;
    for (const LatLon &p : r) {
        out.push_back({ static_cast<double>(static_cast<long long>(p.lat * 1e7 + (p.lat > 0 ? 0.5 : -0.5))) / 1e7,
                        static_cast<double>(static_cast<long long>(p.lon * 1e7 + (p.lon > 0 ? 0.5 : -0.5))) / 1e7 });
    }
    return out;
}

static int changeTo(const ParamPlan &plan, const char *name)
{
    for (const ParamChange &c : plan.changes) {
        if (c.name == QLatin1String(name)) {
            return c.to;
        }
    }
    return -999;
}

static int indexOf(const ParamPlan &plan, const char *name)
{
    for (size_t i = 0; i < plan.changes.size(); ++i) {
        if (plan.changes[i].name == QLatin1String(name)) {
            return static_cast<int>(i);
        }
    }
    return -1;
}

static void testFenceSync()
{
    std::printf("planFenceSync\n");
    const Ring zA = square(-7.0, 110.0);
    const Ring zB = square(-7.001, 110.002);
    const Ring userZone = square(-7.01, 110.01);

    // empty fence, two zones -> both added
    FenceSync s = planFenceSync({}, {}, { zA, zB });
    CHECK(s.add.size() == 2 && s.removeIndices.empty(), "new zones added to an empty fence");

    // fence already holds them (also as read back from the FC) -> nothing to do
    std::vector<FencePolygon> fence = { { false, zA }, { false, readBack(zB) } };
    s = planFenceSync(fence, { zA, zB }, { zA, zB });
    CHECK(s.empty(), "idempotent: no change when the fence already holds the zones");

    // a file saved before this feature: zones in the plan, fence empty, no mirror -> added
    s = planFenceSync({}, { zA }, { zA });
    CHECK(s.add.size() == 1, "older plan file: zone added on load");

    // zone moved: old mirror removed, new shape added, user polygon kept
    Ring zAmoved = square(-7.0, 110.0003);
    fence = { { false, zA }, { true, square(-6.9, 109.9, 0.01) }, { false, userZone }, { false, zB } };
    s = planFenceSync(fence, { zA, zB }, { zAmoved, zB });
    CHECK(s.removeIndices.size() == 1 && s.removeIndices[0] == 0, "old shape of the moved zone removed");
    CHECK(s.add.size() == 1 && sameRing(s.add[0], zAmoved), "new shape added");

    // zone deleted in the spray editor -> its mirror goes; GeoFence-editor polygons stay
    s = planFenceSync(fence, { zA, zB }, { zB });
    CHECK(s.removeIndices.size() == 1 && s.removeIndices[0] == 0 && s.add.empty(), "deleted zone removed from the fence");

    // a user polygon with the same shape as a zone is not duplicated
    s = planFenceSync({ { false, userZone } }, {}, { userZone });
    CHECK(s.empty(), "no duplicate of an identical user polygon");

    // inclusion polygon with the same shape is not an exclusion zone
    s = planFenceSync({ { true, zA } }, { zA }, { zA });
    CHECK(s.add.size() == 1 && s.removeIndices.empty(), "inclusion polygon is never removed, zone still added");

    // invalid ring ignored
    s = planFenceSync({}, {}, { { { -7.0, 110.0 }, { -7.0, 110.1 } } });
    CHECK(s.empty(), "ring with < 3 vertices ignored");

    // different vertex order is a different polygon (QGC keeps the order)
    Ring rotated = { zA[1], zA[2], zA[3], zA[0] };
    CHECK(!sameRing(zA, rotated), "vertex order matters");
    CHECK(sameRing(zA, readBack(zA)), "1e-7 deg read-back matches");
}

static void testParams()
{
    std::printf("planParams\n");
    // ArduCopter defaults: fence off, type 7 (alt max | circle | polygon), action 1, avoid 3, OA off
    QMap<QString, int> p = { { "FENCE_ENABLE", 0 }, { "FENCE_TYPE", 7 }, { "FENCE_ACTION", 1 },
                             { "AVOID_ENABLE", 3 }, { "GUID_OPTIONS", 0 }, { "OA_TYPE", 0 } };
    ParamPlan plan = planParams(p);
    CHECK(changeTo(plan, "FENCE_ENABLE") == 1, "fence switched on");
    CHECK(changeTo(plan, "FENCE_TYPE") == (kFenceAltMax | kFencePolygon), "circle dropped when the fence was off, polygon on");
    CHECK(changeTo(plan, "FENCE_ACTION") == -999, "FENCE_ACTION 1 kept");
    CHECK(changeTo(plan, "AVOID_ENABLE") == -999, "AVOID_ENABLE 3 already has the fence bit");
    CHECK(changeTo(plan, "GUID_OPTIONS") == 64, "GUID_OPTIONS bit 6");
    CHECK(changeTo(plan, "OA_TYPE") == 2 && plan.rebootNeeded, "OA_TYPE Dijkstra, restart needed");
    CHECK(indexOf(plan, "FENCE_TYPE") < indexOf(plan, "FENCE_ENABLE"), "FENCE_TYPE sent before FENCE_ENABLE");
    CHECK(plan.missing.isEmpty(), "nothing missing");

    // fence already on with circle: user's types kept, polygon bit added
    p = { { "FENCE_ENABLE", 1 }, { "FENCE_TYPE", 3 }, { "FENCE_ACTION", 0 }, { "AVOID_ENABLE", 2 },
          { "GUID_OPTIONS", 8 }, { "OA_TYPE", 1 } };
    plan = planParams(p);
    CHECK(changeTo(plan, "FENCE_TYPE") == 7, "fence on: circle kept, polygon added");
    CHECK(changeTo(plan, "FENCE_ENABLE") == -999, "FENCE_ENABLE unchanged");
    CHECK(changeTo(plan, "FENCE_ACTION") == 1, "Report only -> RTL or Land");
    CHECK(changeTo(plan, "AVOID_ENABLE") == 3, "AVOID_ENABLE + fence bit");
    CHECK(changeTo(plan, "GUID_OPTIONS") == 72, "GUID_OPTIONS other bits kept");
    CHECK(changeTo(plan, "OA_TYPE") == 3, "BendyRuler -> Dijkstra + BendyRuler");

    // everything already set: no change, no restart
    p = { { "FENCE_ENABLE", 1 }, { "FENCE_TYPE", 4 }, { "FENCE_ACTION", 4 }, { "AVOID_ENABLE", 1 },
          { "GUID_OPTIONS", 64 }, { "OA_TYPE", 2 } };
    plan = planParams(p);
    CHECK(plan.changes.empty() && !plan.rebootNeeded, "already protected: nothing to do");
    CHECK(describe(plan).isEmpty(), "empty description");

    // firmware without the path planner (small boards)
    p = { { "FENCE_ENABLE", 1 }, { "FENCE_TYPE", 4 }, { "FENCE_ACTION", 1 } };
    plan = planParams(p);
    CHECK(plan.missing.contains(QStringLiteral("OA_TYPE")) && !plan.rebootNeeded, "OA_TYPE reported missing");

    p = { { "FENCE_ENABLE", 0 }, { "FENCE_TYPE", 4 }, { "FENCE_ACTION", 0 }, { "OA_TYPE", 0 } };
    CHECK(describe(planParams(p)).contains(QStringLiteral("OA_TYPE 0 -> 2")), "description lists changes");
}

int main()
{
    testFenceSync();
    testParams();
    std::printf("%d checks, %d failed\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
