// Prints a mission made by CargoPlanner as "command p1 p2 p3 p4 stop alt" lines, for cargo_sitl.py.
// dump_route <end 0|1> <hook 0|1> <formUp 0|1> <altOffset> <winchRate> [action alt ground]...
#include "CargoPlanner.h"
#include <cstdio>
#include <cstdlib>

int main(int argc, char **argv)
{
    if (argc < 9) return 2;
    cargo::Params p;
    p.end       = static_cast<cargo::EndAction>(std::atoi(argv[1]));
    p.hook      = static_cast<cargo::Hook>(std::atoi(argv[2]));
    p.formUp    = std::atoi(argv[3]) != 0;
    p.altOffset = std::atof(argv[4]);
    p.winchRate = std::atof(argv[5]);
    std::vector<cargo::Stop> stops;
    for (int i = 6; i + 2 < argc; i += 3) {
        cargo::Stop s;
        s.action = static_cast<cargo::Action>(std::atoi(argv[i]));
        s.alt    = std::atof(argv[i + 1]);
        s.ground = std::atof(argv[i + 2]);
        stops.push_back(s);
    }
    const std::string err = cargo::validate(stops, p);
    if (!err.empty()) { std::fprintf(stderr, "%s\n", err.c_str()); return 1; }
    for (const cargo::Command &c : cargo::buildRoute(stops, p)) {
        int id = 0;
        switch (c.type) {
        case cargo::CommandType::ChangeSpeed:     id = 178; break;
        case cargo::CommandType::Waypoint:        id = 16; break;
        case cargo::CommandType::LoiterTime:      id = 19; break;
        case cargo::CommandType::LoiterUnlimited: id = 17; break;
        case cargo::CommandType::PayloadPlace:    id = 94; break;
        case cargo::CommandType::Land:            id = 21; break;
        case cargo::CommandType::ReturnToLaunch:  id = 20; break;
        case cargo::CommandType::Winch:           id = 42600; break;
        case cargo::CommandType::Gripper:         id = 211; break;
        case cargo::CommandType::VtolTransition:  id = 3000; break;
        }
        std::printf("%d %g %g %g %g %d %g\n", id, c.p1, c.p2, c.p3, c.p4, c.stop, c.alt);
    }
    return 0;
}
