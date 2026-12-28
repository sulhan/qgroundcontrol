// Unit test for the cargo delivery command builder (pure C++, no Qt).
// Build: g++ -std=c++20 -Wall -Wextra -I../src/Cargo CargoPlannerTest.cc ../src/Cargo/CargoPlanner.cc

#include "CargoPlanner.h"

#include <cmath>
#include <cstdio>
#include <string>
#include <vector>

using namespace cargo;

static int g_checks = 0;
static int g_fail = 0;

#define CHECK(cond)                                                                 \
    do {                                                                            \
        ++g_checks;                                                                 \
        if (!(cond)) {                                                              \
            ++g_fail;                                                               \
            std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond);             \
        }                                                                           \
    } while (0)

static bool isNav(CommandType t)
{
    return (t == CommandType::Waypoint) || (t == CommandType::LoiterTime) || (t == CommandType::PayloadPlace);
}

static std::vector<CommandType> types(const std::vector<Command> &cmds)
{
    std::vector<CommandType> t;
    for (const Command &c : cmds) {
        t.push_back(c.type);
    }
    return t;
}

static void testWinch()
{
    Params p;
    p.method = Method::Winch;
    p.cruiseAlt = 30;
    p.hoverAlt = 12;
    p.winchLength = 10;
    p.winchRate = 0.5;
    p.releaseWait = 4;
    CHECK(validate(p).empty());
    const std::vector<Command> c = buildDelivery(p);
    const std::vector<CommandType> expect = {
        CommandType::ChangeSpeed, CommandType::Waypoint, CommandType::Waypoint, CommandType::Winch,
        CommandType::LoiterTime, CommandType::Gripper, CommandType::LoiterTime, CommandType::Winch,
        CommandType::LoiterTime, CommandType::Waypoint,
    };
    CHECK(types(c) == expect);
    if (types(c) != expect) {
        return;
    }
    CHECK(c[0].p1 == 1.0 && c[0].p2 == 8.0);          // ground speed 8 m/s
    CHECK(c[1].alt == 30.0);                           // approach at cruise
    CHECK(c[2].alt == 12.0);                           // descend to hover
    CHECK(c[3].p1 == 1 && c[3].p2 == kWinchRelativeLengthControl && c[3].p3 == 10.0 && c[3].p4 == 0.5);
    CHECK(c[4].p1 == winchTimeS(p) && winchTimeS(p) == 22.0);   // 10/0.5 + 2
    CHECK(c[5].p1 == 1 && c[5].p2 == kGripperRelease);
    CHECK(c[6].p1 == 4.0);
    CHECK(c[7].p3 == -10.0);                           // wind back
    CHECK(c[8].p1 == 22.0);
    CHECK(c[9].alt == 30.0);                           // climb back
    CHECK(hoverTimeS(p) == 48.0);
    // every DO command must follow a NAV command (DO runs when that NAV completes)
    for (size_t i = 1; i < c.size(); ++i) {
        if (!isNav(c[i].type) && c[i].type != CommandType::ChangeSpeed) {
            CHECK(isNav(c[i - 1].type));
        }
    }
    CHECK(isNav(c.back().type));
}

static void testLandRelease()
{
    Params p;
    p.method = Method::LandRelease;
    p.cruiseSpeed = 0;   // keep speed
    p.cruiseAlt = 25;
    p.placeMaxDescent = 40;
    CHECK(validate(p).empty());
    CHECK(warning(p).empty());
    const std::vector<Command> c = buildDelivery(p);
    const std::vector<CommandType> expect = { CommandType::Waypoint, CommandType::PayloadPlace, CommandType::Waypoint };
    CHECK(types(c) == expect);
    if (types(c) == expect) {
        CHECK(c[1].p1 == 40.0 && c[1].alt == 25.0);
    }
    p.placeMaxDescent = 10;
    CHECK(validate(p).empty());
    CHECK(!warning(p).empty());
    CHECK(hoverTimeS(p) == 0.0);
}

static void testAirDropVtol()
{
    Params p;
    p.method = Method::AirDrop;
    p.vtolHover = true;
    p.speedIsAirspeed = true;
    p.cruiseSpeed = 20;
    p.hoverAlt = 6;
    p.releaseWait = 2;
    CHECK(validate(p).empty());
    const std::vector<Command> c = buildDelivery(p);
    const std::vector<CommandType> expect = {
        CommandType::ChangeSpeed, CommandType::Waypoint, CommandType::VtolTransition, CommandType::Waypoint,
        CommandType::Gripper, CommandType::LoiterTime, CommandType::Waypoint, CommandType::VtolTransition,
    };
    CHECK(types(c) == expect);
    if (types(c) == expect) {
        CHECK(c[0].p1 == 0.0 && c[0].p2 == 20.0);   // airspeed
        CHECK(c[2].p1 == kVtolStateMc);
        CHECK(c[3].alt == 6.0);
        CHECK(c[7].p1 == kVtolStateFw);
    }
}

static void testValidation()
{
    Params p;
    p.method = Method::Winch;
    p.hoverAlt = 8;
    p.winchLength = 8;   // line as long as the hover height
    CHECK(!validate(p).empty());
    CHECK(buildDelivery(p).empty());
    p.winchLength = 5;
    CHECK(validate(p).empty());
    CHECK(warning(p).empty());    // payload hangs exactly 3 m: no remark
    p.winchLength = 4;
    CHECK(!warning(p).empty());   // payload hangs 4 m above ground
    p.winchRate = 0;
    CHECK(!validate(p).empty());
    p.winchRate = 0.5;
    p.hoverAlt = 40;              // above cruise
    CHECK(!validate(p).empty());
    p.hoverAlt = 8;
    p.cruiseAlt = std::nan("");
    CHECK(!validate(p).empty());
    p.cruiseAlt = 30;
    p.cruiseSpeed = -1;
    CHECK(!validate(p).empty());
    p.cruiseSpeed = 5;
    p.releaseWait = -1;
    CHECK(!validate(p).empty());

    Params a;
    a.method = Method::AirDrop;
    a.hoverAlt = 0;
    CHECK(!validate(a).empty());
    Params l;
    l.method = Method::LandRelease;
    l.placeMaxDescent = 0;
    CHECK(!validate(l).empty());
}

static void testSweep()
{
    // Random-ish sweep: every valid parameter set gives a sequence that starts and ends with NAV
    // at cruise altitude and keeps all NAV altitudes within (0, cruise].
    int built = 0;
    for (int m = 0; m < 3; ++m) {
        for (double cruise = 5; cruise <= 120; cruise += 23) {
            for (double hover = 1; hover <= 60; hover += 7) {
                for (double len = 0.5; len <= 50; len += 9.5) {
                    for (int v = 0; v < 2; ++v) {
                        Params p;
                        p.method = static_cast<Method>(m);
                        p.cruiseAlt = cruise;
                        p.hoverAlt = hover;
                        p.winchLength = len;
                        p.vtolHover = (v == 1);
                        const std::vector<Command> c = buildDelivery(p);
                        if (!validate(p).empty()) {
                            CHECK(c.empty());
                            continue;
                        }
                        ++built;
                        CHECK(!c.empty());
                        size_t first = 0;
                        while (first < c.size() && !isNav(c[first].type)) {
                            ++first;
                        }
                        CHECK(first < c.size() && c[first].type == CommandType::Waypoint && c[first].alt == cruise);
                        size_t last = c.size() - 1;
                        while (last > 0 && !isNav(c[last].type)) {
                            --last;
                        }
                        CHECK(c[last].type == CommandType::Waypoint && c[last].alt == cruise);
                        for (const Command &cmd : c) {
                            if (isNav(cmd.type)) {
                                CHECK(cmd.alt > 0.0 && cmd.alt <= cruise);
                            }
                            if (cmd.type == CommandType::LoiterTime) {
                                CHECK(cmd.p1 >= 0.0);
                            }
                        }
                    }
                }
            }
        }
    }
    CHECK(built > 100);
}

int main()
{
    testWinch();
    testLandRelease();
    testAirDropVtol();
    testValidation();
    testSweep();
    std::printf("%d checks, %d failed\n", g_checks, g_fail);
    return g_fail == 0 ? 0 : 1;
}
