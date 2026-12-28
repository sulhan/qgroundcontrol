#include "CargoPlanner.h"

#include <cmath>

namespace cargo {

namespace {

bool finitePositive(double v)
{
    return std::isfinite(v) && (v > 0.0);
}

} // namespace

std::string validate(const Params &p)
{
    if (!finitePositive(p.cruiseAlt)) {
        return "Tinggi jelajah harus lebih dari 0 m.";
    }
    if (!std::isfinite(p.cruiseSpeed) || (p.cruiseSpeed < 0.0)) {
        return "Kecepatan jelajah tidak valid.";
    }
    if (!std::isfinite(p.releaseWait) || (p.releaseWait < 0.0)) {
        return "Waktu tunggu lepas tidak valid.";
    }
    switch (p.method) {
    case Method::LandRelease:
        if (!finitePositive(p.placeMaxDescent)) {
            return "Batas turun harus lebih dari 0 m.";
        }
        break;
    case Method::Winch:
        if (!finitePositive(p.hoverAlt)) {
            return "Tinggi hover harus lebih dari 0 m.";
        }
        if (p.hoverAlt > p.cruiseAlt) {
            return "Tinggi hover tidak boleh lebih tinggi dari tinggi jelajah.";
        }
        if (!finitePositive(p.winchLength)) {
            return "Panjang tali winch harus lebih dari 0 m.";
        }
        if (!finitePositive(p.winchRate)) {
            return "Kecepatan winch harus lebih dari 0 m/s.";
        }
        if (p.winchLength >= p.hoverAlt) {
            return "Panjang tali winch harus lebih pendek dari tinggi hover (muatan tidak boleh terseret).";
        }
        break;
    case Method::AirDrop:
        if (!finitePositive(p.hoverAlt)) {
            return "Tinggi lepas harus lebih dari 0 m.";
        }
        if (p.hoverAlt > p.cruiseAlt) {
            return "Tinggi lepas tidak boleh lebih tinggi dari tinggi jelajah.";
        }
        break;
    }
    return std::string();
}

std::string warning(const Params &p)
{
    if ((p.method == Method::LandRelease) && (p.placeMaxDescent < p.cruiseAlt)) {
        return "Batas turun lebih kecil dari tinggi jelajah: muatan bisa tidak sampai tanah dan tidak dilepas.";
    }
    if ((p.method == Method::Winch) && ((p.hoverAlt - p.winchLength) > 3.0)) {
        return "Muatan masih menggantung lebih dari 3 m di atas tanah saat dilepas (tinggi hover - panjang tali).";
    }
    return std::string();
}

double winchTimeS(const Params &p)
{
    if (!finitePositive(p.winchRate) || !finitePositive(p.winchLength)) {
        return 0.0;
    }
    return std::ceil(p.winchLength / p.winchRate + kWinchMarginS);
}

double hoverTimeS(const Params &p)
{
    switch (p.method) {
    case Method::Winch:
        return (2.0 * winchTimeS(p)) + p.releaseWait;
    case Method::AirDrop:
        return p.releaseWait;
    case Method::LandRelease:
        return 0.0;   // descent time depends on the ground, not estimated
    }
    return 0.0;
}

std::vector<Command> buildDelivery(const Params &p)
{
    std::vector<Command> cmds;
    if (!validate(p).empty()) {
        return cmds;
    }

    auto add = [&cmds](CommandType type, double p1 = 0.0, double p2 = 0.0, double p3 = 0.0, double p4 = 0.0, double alt = 0.0) {
        Command c{type};
        c.p1 = p1;
        c.p2 = p2;
        c.p3 = p3;
        c.p4 = p4;
        c.alt = alt;
        cmds.push_back(c);
    };

    if (p.cruiseSpeed > 0.0) {
        add(CommandType::ChangeSpeed, p.speedIsAirspeed ? 0.0 : 1.0, p.cruiseSpeed);
    }

    // Approach at cruise altitude
    add(CommandType::Waypoint, 0, 0, 0, 0, p.cruiseAlt);
    if (p.vtolHover) {
        add(CommandType::VtolTransition, kVtolStateMc);
    }

    switch (p.method) {
    case Method::LandRelease:
        add(CommandType::PayloadPlace, p.placeMaxDescent, 0, 0, 0, p.cruiseAlt);
        break;

    case Method::Winch: {
        const double t = winchTimeS(p);
        add(CommandType::Waypoint, 0, 0, 0, 0, p.hoverAlt);
        add(CommandType::Winch, p.winchId, kWinchRelativeLengthControl, p.winchLength, p.winchRate);
        add(CommandType::LoiterTime, t, 0, 0, 0, p.hoverAlt);
        add(CommandType::Gripper, p.gripperId, kGripperRelease);
        add(CommandType::LoiterTime, p.releaseWait, 0, 0, 0, p.hoverAlt);
        add(CommandType::Winch, p.winchId, kWinchRelativeLengthControl, -p.winchLength, p.winchRate);
        add(CommandType::LoiterTime, t, 0, 0, 0, p.hoverAlt);
        break;
    }

    case Method::AirDrop:
        add(CommandType::Waypoint, 0, 0, 0, 0, p.hoverAlt);
        add(CommandType::Gripper, p.gripperId, kGripperRelease);
        add(CommandType::LoiterTime, p.releaseWait, 0, 0, 0, p.hoverAlt);
        break;
    }

    // Climb back over the drop point
    add(CommandType::Waypoint, 0, 0, 0, 0, p.cruiseAlt);
    if (p.vtolHover) {
        add(CommandType::VtolTransition, kVtolStateFw);
    }
    return cmds;
}

} // namespace cargo
