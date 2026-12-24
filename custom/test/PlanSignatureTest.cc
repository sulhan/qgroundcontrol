// Standalone unit tests for plansig::sameMission (PlanStore: is the editable copy of an upload
// still what the drone holds?). Needs Qt Core only.
// Build:  g++ -std=c++17 -Wall -Wextra -fPIC -I../src/Core $(pkg-config --cflags Qt6Core)
//             PlanSignatureTest.cc ../src/Core/PlanSignature.cc $(pkg-config --libs Qt6Core) -o plansigtest

#include "PlanSignature.h"

#include <QtCore/QJsonDocument>
#include <QtCore/QJsonObject>

#include <cmath>
#include <cstdio>

using namespace plansig;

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

/// Mission as QGC uploads it to ArduPilot: home, takeoff, speed, lanes with sprayer on/off, RTL
static std::vector<ItemKey> uploadedMission()
{
    std::vector<ItemKey> m;
    m.push_back({ 16, 0, -7.0, 110.0, 0 });                      // home (planned)
    m.push_back({ 22, 0, -7.0001, 110.0001, 3 });                // takeoff
    m.push_back({ 178, 1, 0, 0, 0 });                            // DO_CHANGE_SPEED
    for (int lane = 0; lane < 20; lane++) {
        const double lat = -7.0 + lane * 4.5e-5;
        m.push_back({ 16, 0, lat, 110.0, 3 });
        m.push_back({ kCmdDoSprayer, 1, 0, 0, 0 });
        m.push_back({ 16, 0, lat, 110.0009, 3 });
        m.push_back({ kCmdDoSprayer, 0, 0, 0, 0 });
    }
    m.push_back({ 20, 0, 0, 0, 0 });                              // RTL
    return m;
}

/// The same mission read back from the drone: lat/lon as int32 1e-7 deg, alt in cm, real home
static std::vector<ItemKey> readBack(std::vector<ItemKey> m)
{
    for (ItemKey &k : m) {
        k.latitude  = std::round(k.latitude * 1e7) / 1e7;
        k.longitude = std::round(k.longitude * 1e7) / 1e7;
        k.altitude  = std::round(k.altitude * 100.0f) / 100.0;
    }
    m[0].latitude  = -7.00031;   // the drone's real home
    m[0].longitude = 110.00017;
    m[0].altitude  = 41.2;
    return m;
}

int main()
{
    const std::vector<ItemKey> up = uploadedMission();

    CHECK(sameMission(up, up), "identical");
    CHECK(sameMission(up, readBack(up)), "read back from the drone (rounding, real home)");

    std::vector<ItemKey> moved = readBack(up);
    moved[10].latitude += 3e-5;   // a waypoint ~3 m away: another plan
    CHECK(!sameMission(up, moved), "moved waypoint");

    std::vector<ItemKey> higher = readBack(up);
    higher[5].altitude += 2.0;
    CHECK(!sameMission(up, higher), "other altitude");

    std::vector<ItemKey> sprayer = readBack(up);
    sprayer[4].param1 = 0;        // first DO_SPRAYER on -> off
    CHECK(!sameMission(up, sprayer), "sprayer switched");

    std::vector<ItemKey> fewer = readBack(up);
    fewer.pop_back();
    CHECK(!sameMission(up, fewer), "item missing");

    std::vector<ItemKey> cmd = readBack(up);
    cmd.back().command = 21;      // LAND instead of RTL
    CHECK(!sameMission(up, cmd), "other command");

    CHECK(!sameMission({}, {}), "empty never matches");
    CHECK(!sameMission(up, {}), "drone without mission");

    // JSON round trip (stored in drone<N>.json)
    const QByteArray json = QJsonDocument(QJsonObject{ { "items", toJson(up) } }).toJson();
    const std::vector<ItemKey> back = fromJson(QJsonDocument::fromJson(json).object().value("items").toArray());
    CHECK(back.size() == up.size(), "json size");
    CHECK(sameMission(back, readBack(up)), "json round trip still matches the drone");
    CHECK(fromJson(QJsonArray{ QJsonArray{ 1, 2 } }).empty(), "malformed entry rejected");

    std::printf("%d checks, %d failures\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
