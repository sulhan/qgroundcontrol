#include "CargoPlanner.h"

#include <algorithm>
#include <cmath>
#include <cstdio>

namespace cargo {

namespace {

bool positive(double v)
{
    return std::isfinite(v) && (v > 0.0);
}

std::string at(size_t i, const std::string &text)
{
    return "Titik " + std::to_string(i + 1) + ": " + text;
}

std::string num(double v)
{
    char buf[32];
    std::snprintf(buf, sizeof(buf), "%.1f", v);
    std::string s(buf);
    std::replace(s.begin(), s.end(), '.', ',');
    return s;
}

// MAVLink command numbers used by the progress functions
constexpr int kNavWaypoint     = 16;
constexpr int kNavLoiterUnlim  = 17;
constexpr int kNavLoiterTime   = 19;
constexpr int kNavRtl          = 20;
constexpr int kNavLand         = 21;
constexpr int kNavTakeoff      = 22;
constexpr int kNavPayloadPlace = 94;
constexpr int kNavLast         = 95;
constexpr int kDoGripper       = 211;
constexpr int kDoWinch         = 42600;

bool isNav(int command)
{
    return (command >= kNavWaypoint) && (command < kNavLast);
}

} // namespace

bool isDelivery(Action a)
{
    return a != Action::Pass;
}

int deliveryCount(const std::vector<Stop> &stops)
{
    return static_cast<int>(std::count_if(stops.begin(), stops.end(), [](const Stop &s) { return isDelivery(s.action); }));
}

double winchLengthM(const Params &p)
{
    return p.winchHeight + p.winchSlack;
}

std::string validate(const std::vector<Stop> &stops, const Params &p)
{
    if (stops.empty()) {
        return "Belum ada titik. Ketuk peta untuk menaruh titik antar.";
    }
    if (!std::isfinite(p.speed) || (p.speed < 0.0)) {
        return "Kecepatan tidak valid.";
    }
    if (!std::isfinite(p.releaseWait) || (p.releaseWait < 0.0)) {
        return "Waktu tunggu setelah lepas tidak valid.";
    }
    if (!std::isfinite(p.altOffset) || (p.altOffset < 0.0)) {
        return "Beda tinggi formasi tidak valid.";
    }
    for (size_t i = 0; i < stops.size(); ++i) {
        const Stop &s = stops[i];
        if (!std::isfinite(s.ground)) {
            return at(i, "tinggi tanah tidak valid.");
        }
        if (!positive(s.alt)) {
            return at(i, "tinggi harus lebih dari 0 m.");
        }
        if ((s.alt + p.altOffset) > kMaxAltM) {
            return at(i, "tinggi melebihi " + num(kMaxAltM) + " m di atas home.");
        }
        const double clearance = s.alt - s.ground;
        if (clearance < 2.0) {
            return at(i, "hanya " + num(clearance) + " m di atas tanah titik itu. Naikkan tinggi atau periksa beda tinggi tanah.");
        }
        switch (s.action) {
        case Action::Pass:
        case Action::AtWaypoint:
        case Action::Land:
            break;
        case Action::LowRelease:
            if (!positive(p.releaseHeight)) {
                return "Tinggi lepas harus lebih dari 0 m.";
            }
            if (p.releaseHeight >= clearance) {
                return at(i, "tinggi lepas (" + num(p.releaseHeight) + " m di atas tanah) harus lebih rendah dari tinggi terbang (" + num(clearance) + " m di atas tanah).");
            }
            break;
        case Action::Winch:
            if (!positive(p.winchHeight)) {
                return "Tinggi hover winch harus lebih dari 0 m.";
            }
            if (!positive(p.winchRate)) {
                return "Kecepatan winch harus lebih dari 0 m/s.";
            }
            if (!positive(p.winchPosP)) {
                return "WINCH_POS_P di FC harus lebih dari 0.";
            }
            if (!std::isfinite(p.winchSlack) || (p.winchSlack < 0.0)) {
                return "Kelebihan tali tidak valid.";
            }
            if (p.winchHeight > clearance) {
                return at(i, "tinggi hover winch (" + num(p.winchHeight) + " m) tidak boleh di atas tinggi terbang (" + num(clearance) + " m di atas tanah).");
            }
            break;
        }
    }
    return std::string();
}

std::vector<std::string> warnings(const std::vector<Stop> &stops, const Params &p)
{
    std::vector<std::string> list;
    const int deliveries = deliveryCount(stops);
    if (!stops.empty() && (deliveries == 0)) {
        list.push_back("Belum ada titik antar: drone hanya melewati titik-titik ini.");
    }
    if (deliveries > 1) {
        list.push_back(std::to_string(deliveries) + " titik antar, tetapi ArduPilot hanya punya satu gripper: semua muatan lepas di titik antar pertama kecuali kait diisi lagi.");
    }
    bool high = false;
    for (const Stop &s : stops) {
        high = high || ((s.action == Action::AtWaypoint) && ((s.alt - s.ground) > 10.0));
    }
    if (high) {
        list.push_back("Muatan dijatuhkan dari ketinggian terbang (lebih dari 10 m). Pakai parasut dan pastikan area jatuh kosong.");
    }
    if (!stops.empty() && (p.end == EndAction::Finish) && (stops.back().action != Action::Land)) {
        list.push_back("Selesai tanpa pulang: drone diam di udara di titik terakhir sampai pilot memberi perintah atau failsafe baterai.");
    }
    return list;
}

double winchTimeS(const Params &p)
{
    const double length = winchLengthM(p);
    if (!positive(p.winchRate) || !positive(length) || !positive(p.winchPosP)) {
        return 0.0;
    }
    // AP_Winch: rate = clamp(P * remaining, rate_max). Constant speed until remaining = rate / P,
    // then exponential; done when 5 cm remain.
    constexpr double kDoneM = 0.05;
    const double knee = std::min(length, p.winchRate / p.winchPosP);
    const double t = ((length - knee) / p.winchRate) + (std::log(std::max(knee, kDoneM) / kDoneM) / p.winchPosP);
    return std::ceil(t + 2.0);
}

double stopTimeS(const Stop &s, const Params &p)
{
    // vertical speeds: ArduCopter defaults (climb 2.5, descend 1.5, final landing 0.5 m/s)
    const double clearance = std::max(0.0, s.alt + p.altOffset - s.ground);
    const auto upDown = [](double h) { return (h / 1.5) + (h / 2.5); };
    switch (s.action) {
    case Action::Pass:
        return 0.0;
    case Action::AtWaypoint:
        return kSettleS + p.releaseWait;
    case Action::LowRelease:
        return (2.0 * kSettleS) + p.releaseWait + upDown(std::max(0.0, clearance - p.releaseHeight));
    case Action::Land:
        return kSettleS + 3.0 + (clearance / 0.5) + (clearance / 2.5);
    case Action::Winch:
        return (2.0 * kSettleS) + p.releaseWait + (2.0 * winchTimeS(p)) + upDown(std::max(0.0, clearance - p.winchHeight));
    }
    return 0.0;
}

std::vector<Command> buildRoute(const std::vector<Stop> &stops, const Params &p)
{
    std::vector<Command> cmds;
    if (!validate(stops, p).empty()) {
        return cmds;
    }

    auto add = [&cmds](CommandType type, int stop = -1, double alt = 0.0, double p1 = 0.0, double p2 = 0.0, double p3 = 0.0, double p4 = 0.0) {
        Command c{type};
        c.stop = stop;
        c.alt  = alt;
        c.p1   = p1;
        c.p2   = p2;
        c.p3   = p3;
        c.p4   = p4;
        cmds.push_back(c);
    };
    auto release = [&add]() { add(CommandType::Gripper, -1, 0.0, 1, kGripperRelease); };

    if (p.speed > 0.0) {
        add(CommandType::ChangeSpeed, -1, 0.0, p.speedIsAirspeed ? 0.0 : 1.0, p.speed);
    }
    if (p.formUp) {
        // own place in the formation, at its own height, then wait for "Jalankan formasi"
        add(CommandType::Waypoint, kAtHome, stops.front().alt + p.altOffset);
        add(CommandType::LoiterUnlimited, kAtHome, stops.front().alt + p.altOffset);
    }

    for (size_t n = 0; n < stops.size(); ++n) {
        const Stop &s     = stops[n];
        const int   i     = static_cast<int>(n);
        const bool  last  = (n + 1) == stops.size();
        const bool  drop  = isDelivery(s.action);
        const double alt  = s.alt + p.altOffset;

        add(CommandType::Waypoint, i, alt, drop ? kSettleS : 0.0);
        if (drop && p.vtolHover) {
            add(CommandType::VtolTransition, -1, 0.0, kVtolStateMc);
        }

        bool onGround = false;
        switch (s.action) {
        case Action::Pass:
            break;

        case Action::AtWaypoint:
            release();
            add(CommandType::LoiterTime, i, alt, p.releaseWait);
            break;

        case Action::LowRelease: {
            const double low = s.ground + p.releaseHeight;
            add(CommandType::Waypoint, i, low, kSettleS);
            release();
            add(CommandType::LoiterTime, i, low, p.releaseWait);
            add(CommandType::Waypoint, i, alt);
            break;
        }

        case Action::Land:
            if (last && (p.end == EndAction::Finish)) {
                add(CommandType::Land, i);
                onGround = true;
            } else {
                add(CommandType::PayloadPlace, i, alt, (alt - s.ground) + kPlaceMarginM);
            }
            break;

        case Action::Winch: {
            const double hover = s.ground + p.winchHeight;
            const double len   = winchLengthM(p);
            const double t     = winchTimeS(p);
            add(CommandType::Waypoint, i, hover, kSettleS);
            if (p.hook == Hook::SelfRelease) {
                release();   // airframe lock; the line carries the payload from here
            }
            add(CommandType::Winch, -1, 0.0, 1, kWinchRelativeLengthControl, len, p.winchRate);
            add(CommandType::LoiterTime, i, hover, t);
            if (p.hook == Hook::LineGripper) {
                release();
            }
            add(CommandType::LoiterTime, i, hover, p.releaseWait);
            add(CommandType::Winch, -1, 0.0, 1, kWinchRelativeLengthControl, -len, p.winchRate);
            add(CommandType::LoiterTime, i, hover, t);
            add(CommandType::Waypoint, i, alt);
            break;
        }
        }
        if (drop && p.vtolHover && !onGround && !(last && (p.end == EndAction::Finish))) {
            add(CommandType::VtolTransition, -1, 0.0, kVtolStateFw);
        }
        if (drop && p.formUp && !(last && (p.end == EndAction::Finish))) {
            // Drones at higher slots need longer to come down and climb back: without waiting for
            // each other the first one flies through the climb of the others (seen in SITL)
            add(CommandType::LoiterUnlimited, i, alt);
        }
    }

    if (p.end == EndAction::Return) {
        if (p.formUp) {
            // back to the gathering place in formation: RTL straight from the last stop makes the
            // drones cross on the way to their own launch points
            add(CommandType::Waypoint, kAtHome, stops.back().alt + p.altOffset);
        }
        add(CommandType::ReturnToLaunch);
    }
    return cmds;
}

/*---------------------------------------------------------------------------*/

std::vector<int> deliveryItems(const std::vector<ItemView> &items)
{
    std::vector<int> list;
    bool lineOut = false;
    bool hasReturn = false;
    int  landItem = -1;
    for (size_t n = 0; n < items.size(); ++n) {
        const ItemView &it = items[n];
        const int i = static_cast<int>(n);
        switch (it.command) {
        case kNavPayloadPlace:
            list.push_back(i);
            break;
        case kDoWinch:
            if (static_cast<int>(it.p2) != kWinchRelativeLengthControl) {
                break;
            }
            if (it.p3 > 0.0) {
                lineOut = true;
            } else if (lineOut) {
                lineOut = false;
                list.push_back(i);
            }
            break;
        case kDoGripper: {
            // a release right before or during a winch cycle belongs to that cycle
            const bool beforeWinch = ((n + 1) < items.size()) && (items[n + 1].command == kDoWinch);
            if ((static_cast<int>(it.p2) == kGripperRelease) && !lineOut && !beforeWinch) {
                list.push_back(i);
            }
            break;
        }
        case kNavRtl:
            hasReturn = true;
            break;
        case kNavLand:
            landItem = i;
            break;
        default:
            break;
        }
    }
    if (!hasReturn && (landItem >= 0)) {
        list.push_back(landItem);   // delivered by landing, mission ends there
    }
    return list;
}

Progress progressAt(const std::vector<ItemView> &items, int index)
{
    Progress pr;
    const std::vector<int> drops = deliveryItems(items);
    pr.total = static_cast<int>(drops.size());
    if ((index < 0) || (index >= static_cast<int>(items.size()))) {
        return pr;
    }
    // MISSION_CURRENT is a NAV item: DO items before it have run
    pr.delivered = static_cast<int>(std::count_if(drops.begin(), drops.end(), [index](int d) { return d < index; }));

    switch (items[static_cast<size_t>(index)].command) {
    case kNavTakeoff:
        pr.stage = Stage::Takeoff;
        break;
    case kNavLoiterUnlim:
        pr.stage = Stage::Gathering;
        break;
    case kNavPayloadPlace:
        pr.stage = Stage::Placing;
        break;
    case kNavLand:
        pr.stage = Stage::Landing;
        break;
    case kNavRtl:
        pr.stage = Stage::Returning;
        break;
    case kNavLoiterTime: {
        pr.stage = Stage::Released;   // hover after a release
        for (int i = index - 1; (i >= 0) && !isNav(items[static_cast<size_t>(i)].command); --i) {
            const ItemView &it = items[static_cast<size_t>(i)];
            if (it.command == kDoWinch) {
                pr.stage = (it.p3 > 0.0) ? Stage::Lowering : Stage::Winding;
                break;
            }
        }
        break;
    }
    case kNavWaypoint:
        pr.stage = ((pr.total > 0) && (pr.delivered >= pr.total)) ? Stage::Returning : Stage::Enroute;
        break;
    default:
        pr.stage = Stage::Idle;
        break;
    }
    return pr;
}

} // namespace cargo
