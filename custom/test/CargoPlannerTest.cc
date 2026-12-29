// Unit test for the cargo route builder and formation geometry (pure C++, no Qt).
// Build: g++ -std=c++20 -Wall -Wextra -I../src/Cargo CargoPlannerTest.cc ../src/Cargo/CargoPlanner.cc ../src/Cargo/CargoFormation.cc

#include "CargoFormation.h"
#include "CargoPlanner.h"

#include <cmath>
#include <cstdio>
#include <string>
#include <vector>

using namespace cargo;
using T = CommandType;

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

static bool near(double a, double b, double tol = 1e-6) { return std::fabs(a - b) <= tol; }

static std::vector<T> types(const std::vector<Command> &cmds)
{
    std::vector<T> t;
    for (const Command &c : cmds) t.push_back(c.type);
    return t;
}

static Stop stop(Action a, double alt = 30, double ground = 0)
{
    Stop s;
    s.action = a;
    s.alt = alt;
    s.ground = ground;
    return s;
}

/// the mission as the vehicle holds it: home, takeoff, route
static std::vector<ItemView> onVehicle(const std::vector<Command> &cmds)
{
    std::vector<ItemView> v = { { 16, 0, 0 }, { 22, 0, 0 } };
    for (const Command &c : cmds) {
        int id = 0;
        switch (c.type) {
        case T::ChangeSpeed: id = 178; break;
        case T::Waypoint: id = 16; break;
        case T::LoiterTime: id = 19; break;
        case T::LoiterUnlimited: id = 17; break;
        case T::PayloadPlace: id = 94; break;
        case T::Land: id = 21; break;
        case T::ReturnToLaunch: id = 20; break;
        case T::Winch: id = 42600; break;
        case T::Gripper: id = 211; break;
        case T::VtolTransition: id = 3000; break;
        }
        v.push_back({ id, c.p2, c.p3 });
    }
    return v;
}

static void testActions()
{
    Params p;
    // release at the waypoint, return
    auto c = buildRoute({ stop(Action::AtWaypoint) }, p);
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::Gripper, T::LoiterTime, T::ReturnToLaunch }));
    CHECK(c[1].p1 == kSettleS && c[1].alt == 30 && c[1].stop == 0);
    CHECK(c[2].p2 == kGripperRelease);

    // descend, release, climb; ground 12 m above home
    c = buildRoute({ stop(Action::LowRelease, 40, 12) }, p);
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::Waypoint, T::Gripper, T::LoiterTime, T::Waypoint, T::ReturnToLaunch }));
    CHECK(near(c[2].alt, 17) && near(c[4].alt, 17) && near(c[5].alt, 40));

    // landing: payload place when the drone goes on, plain land when it finishes there
    c = buildRoute({ stop(Action::Land, 30, -5) }, p);
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::PayloadPlace, T::ReturnToLaunch }));
    CHECK(near(c[2].p1, 35 + kPlaceMarginM));
    p.end = EndAction::Finish;
    c = buildRoute({ stop(Action::Land) }, p);
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::Land }));
    c = buildRoute({ stop(Action::Land), stop(Action::Pass) }, p);
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::PayloadPlace, T::Waypoint }));
}

static void testWinch()
{
    Params p;
    p.winchHeight = 8;
    p.winchSlack = 0.5;
    p.winchRate = 0.5;
    auto c = buildRoute({ stop(Action::Winch) }, p);
    // self releasing hook: airframe lock opens before the line runs out
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::Waypoint, T::Gripper, T::Winch, T::LoiterTime,
                                       T::LoiterTime, T::Winch, T::LoiterTime, T::Waypoint, T::ReturnToLaunch }));
    CHECK(near(c[4].p3, 8.5) && near(c[7].p3, -8.5));
    CHECK(c[4].p2 == kWinchRelativeLengthControl);
    CHECK(c[5].p1 >= 8.5 / 0.5);
    p.hook = Hook::LineGripper;
    c = buildRoute({ stop(Action::Winch) }, p);
    CHECK((types(c) == std::vector<T>{ T::ChangeSpeed, T::Waypoint, T::Waypoint, T::Winch, T::LoiterTime, T::Gripper,
                                       T::LoiterTime, T::Winch, T::LoiterTime, T::Waypoint, T::ReturnToLaunch }));
    // time covers the slow end of ArduPilot's position control (simulated)
    for (double rate : { 0.2, 0.5, 1.0, 2.0 }) {
        for (double posP : { 0.5, 1.0, 2.0 }) {
            p.winchRate = rate;
            p.winchPosP = posP;
            double line = 0, t = 0;
            const double len = winchLengthM(p);
            for (; t < winchTimeS(p); t += 0.01) line += std::min(rate, posP * (len - line)) * 0.01;
            CHECK(len - line < 0.06);
        }
    }
}

static void testFormUpAndOffset()
{
    Params p;
    p.formUp = true;
    p.altOffset = 6;
    const auto c = buildRoute({ stop(Action::Pass, 30), stop(Action::LowRelease, 30) }, p);
    CHECK(c[1].type == T::Waypoint && c[1].stop == kAtHome && near(c[1].alt, 36));
    CHECK(c[2].type == T::LoiterUnlimited);
    CHECK(near(c[3].alt, 36));                 // route height moves with the offset
    CHECK(near(c[5].alt, p.releaseHeight));    // release height does not
    int waits = 0;
    for (const Command &x : c) waits += x.type == T::LoiterUnlimited;
    CHECK(waits == 2);                         // at the start and after the delivery
    CHECK(c[c.size() - 2].type == T::Waypoint && c[c.size() - 2].stop == kAtHome && c.back().type == T::ReturnToLaunch);
    p.altOffset = 95;
    CHECK(!validate({ stop(Action::Pass, 30) }, p).empty());
}

static void testValidate()
{
    Params p;
    CHECK(!validate({}, p).empty());
    CHECK(!validate({ stop(Action::Pass, 0) }, p).empty());
    CHECK(!validate({ stop(Action::Pass, 30, 29) }, p).empty());       // 1 m above a hill
    CHECK(!validate({ stop(Action::LowRelease, 10, 6) }, p).empty());  // release height above the route
    CHECK(!validate({ stop(Action::Winch, 7) }, p).empty());
    CHECK(validate({ stop(Action::Winch, 8) }, p).empty());
    CHECK(!validate({ stop(Action::Pass, std::nan("")) }, p).empty());
    p.winchRate = 0;
    CHECK(!validate({ stop(Action::Winch) }, p).empty());
    CHECK(validate({ stop(Action::Land) }, p).empty());                // winch settings do not matter here
    p = Params();
    CHECK(warnings({ stop(Action::LowRelease) }, p).empty());
    CHECK(warnings({ stop(Action::Pass) }, p).size() == 1);
    CHECK(warnings({ stop(Action::AtWaypoint, 30) }, p).size() == 1);
    CHECK(warnings({ stop(Action::LowRelease), stop(Action::LowRelease) }, p).size() == 1);
    CHECK(buildRoute({}, p).empty());
}

static void testVtol()
{
    Params p;
    p.vtolHover = true;
    p.speedIsAirspeed = true;
    const auto c = buildRoute({ stop(Action::Pass), stop(Action::LowRelease) }, p);
    CHECK(c[0].p1 == 0.0);
    int mc = 0, fw = 0;
    for (const Command &x : c) {
        if (x.type == T::VtolTransition) (x.p1 == kVtolStateMc ? mc : fw)++;
    }
    CHECK(mc == 1 && fw == 1);
}

static void testProgress()
{
    Params p;
    const auto v = onVehicle(buildRoute({ stop(Action::Pass), stop(Action::Winch), stop(Action::LowRelease), stop(Action::Land) }, p));
    CHECK(deliveryItems(v).size() == 3);
    CHECK(progressAt(v, 1).stage == Stage::Takeoff);
    CHECK(progressAt(v, 3).stage == Stage::Enroute && progressAt(v, 3).delivered == 0);
    CHECK(progressAt(v, 0).total == 3);
    CHECK(progressAt(v, static_cast<int>(v.size()) - 1).stage == Stage::Returning);
    CHECK(progressAt(v, static_cast<int>(v.size()) - 1).delivered == 3);
    CHECK(progressAt(v, static_cast<int>(v.size()) - 2).stage == Stage::Placing);
    CHECK(progressAt(v, 99).stage == Stage::Idle);
    int lowering = 0, winding = 0, released = 0;
    for (int i = 0; i < static_cast<int>(v.size()); ++i) {
        if (v[i].command != 19) continue;
        const Stage s = progressAt(v, i).stage;
        lowering += s == Stage::Lowering;
        winding += s == Stage::Winding;
        released += s == Stage::Released;
    }
    CHECK(lowering == 1 && winding == 1 && released == 2);

    p.hook = Hook::LineGripper;
    CHECK(deliveryItems(onVehicle(buildRoute({ stop(Action::Winch) }, p))).size() == 1);
    p.end = EndAction::Finish;
    CHECK(deliveryItems(onVehicle(buildRoute({ stop(Action::Land) }, p))).size() == 1);
    CHECK(deliveryItems({ { 16, 0, 0 }, { 16, 0, 0 }, { 20, 0, 0 } }).empty());
}

static void testFormation()
{
    for (int n : { 2, 3, 4 }) {
        for (double h : { 0.0, 37.0, 180.0 }) {
            const auto s = formationSlots(n, 15, h);
            CHECK(static_cast<int>(s.size()) == n);
            for (int a = 0; a < n; ++a)
                for (int b = a + 1; b < n; ++b)
                    CHECK(std::hypot(s[a].n - s[b].n, s[a].e - s[b].e) > 14.999);
        }
    }
    // heading east: slot 2 (left of the leader) is north of it
    const auto east = formationSlots(2, 10, 90);
    CHECK(near(east[1].n, 10) && near(east[1].e, 0));

    // drones parked in reverse order still get non crossing paths
    const auto slots = formationSlots(4, 15, 0);
    const std::vector<NE> homes = { { 0, 0 }, { -8, -8 }, { -8, 0 }, { 0, -8 } };
    const auto a = assignSlots(homes, slots);
    CHECK((a == std::vector<int>{ 0, 3, 2, 1 }));
    CHECK(segmentDistance({ 0, 0 }, { 10, 0 }, { 5, -5 }, { 5, 5 }) == 0.0);
    CHECK(near(segmentDistance({ 0, 0 }, { 10, 0 }, { 0, 3 }, { 10, 3 }), 3));

    FormationInput in;
    in.homes = homes;
    CHECK(validateFormation(in).empty());
    in.spacing = 3;
    CHECK(!validateFormation(in).empty());
    in.spacing = 15;
    in.homes[1] = { 0, 1 };
    CHECK(!validateFormation(in).empty());        // two drones 1 m apart
    in.homes = { { 0, 0 }, { 0, 10 } };           // follower right of the leader, its slot is on the left
    CHECK(validateFormation(in).empty());
    in.heightStep = 0;
    CHECK(!validateFormation(in).empty());        // passes through the leader at the same height
    in.homes = { { 0, 0 } };
    CHECK(!validateFormation(in).empty());
}

static void testLiftPlaces()
{
    const auto ring = [](int n, double r) {
        std::vector<NE> v;
        for (int i = 0; i < n; ++i) v.push_back({ r * std::cos(2 * 3.14159265 * i / n), r * std::sin(2 * 3.14159265 * i / n) });
        return v;
    };
    CHECK(validateLiftPlaces(ring(2, 2.5), 6, 2.5).empty());
    CHECK(validateLiftPlaces(ring(3, 2.5), 6, 2.5).empty());
    CHECK(validateLiftPlaces(ring(4, 3.0), 6, 2.5).empty());
    CHECK(!validateLiftPlaces(ring(1, 2.5), 6, 2.5).empty());
    CHECK(!validateLiftPlaces(ring(5, 5.0), 9, 2.5).empty());
    CHECK(!validateLiftPlaces(ring(3, 2.0), 6, 2.5).empty());     // 3.5 m apart
    CHECK(!validateLiftPlaces(ring(3, 5.0), 6, 2.5).empty());     // ropes too flat
    std::vector<NE> bad = ring(3, 3.0);
    bad[0].n += 3.0;
    CHECK(!validateLiftPlaces(bad, 12, 2.5).empty());             // not around the load
    CHECK(near(liftRopeHeight(5, 3), 4));
}

static void testPathConflict()
{
    const auto route = [](double n0, double e0, double n1, double e1, double h) {
        return std::vector<PathPoint>{ { n0, e0, 0 }, { n0, e0, h }, { n1, e1, h }, { n0, e0, h }, { n0, e0, 0 } };
    };
    const std::vector<PathPoint> a = route(0, 0, 100, 0, 30);
    PathConflict c = pathConflict(a, route(50, -60, 50, 60, 31), 10, 5, 15);       // crosses
    CHECK(c.found && (c.distance < 1.0) && near(c.heightA, 30) && near(c.heightB, 31));
    CHECK(!pathConflict(a, route(50, -60, 50, 60, 36), 10, 5, 15).found);          // 6 m higher
    CHECK(!pathConflict(a, route(0, 12, 100, 12, 30), 10, 5, 15).found);           // beside
    c = pathConflict(a, route(0, 8, 100, 8, 30), 10, 5, 15);
    CHECK(c.found && near(c.distance, 8, 0.01));
    CHECK(!pathConflict(a, route(0, 8, -100, 8, 30), 10, 5, 15).found);            // side by side only at the launch
    CHECK(pathConflict(a, route(60, 2, 60, 80, 50), 10, 5, 15).found);             // climbs through the route
    CHECK(!pathConflict(a, {}, 10, 5, 15).found);
}

int main()
{
    testLiftPlaces();
    testPathConflict();
    testActions();
    testWinch();
    testFormUpAndOffset();
    testValidate();
    testVtol();
    testProgress();
    testFormation();
    std::printf("%d checks, %d failed\n", g_checks, g_fail);
    return g_fail ? 1 : 0;
}
