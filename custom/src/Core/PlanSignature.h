#pragma once

#include <QtCore/QJsonArray>

#include <vector>

/// \brief Compares the mission items uploaded to a drone with the items the drone holds now.
///
/// The Plan view keeps an editable copy of every uploaded plan (complex items such as the spray
/// area exist only in the editor; a drone gives back plain waypoints). The copy may be used again
/// only while the drone still holds that upload: the item list recorded after the upload must
/// match the drone's list. Positions come back from the drone as 1e-7 deg integers and altitudes
/// as centimetres, and the drone replaces item 0 (home) with its real home, so the comparison has
/// tolerances and skips the position of item 0.
namespace plansig {

struct ItemKey
{
    int    command   = 0;
    double param1    = 0;   ///< compared for DO_SPRAYER (on/off) only
    double latitude  = 0;   ///< param5
    double longitude = 0;   ///< param6
    double altitude  = 0;   ///< param7
};

constexpr int    kCmdDoSprayer        = 216;
constexpr double kLatLonToleranceDeg  = 1e-5;  ///< ~1.1 m
constexpr double kAltToleranceM       = 0.5;

/// true: same number of items, same commands, positions within tolerance (item 0 position skipped)
bool sameMission(const std::vector<ItemKey> &uploaded, const std::vector<ItemKey> &onVehicle);

QJsonArray toJson(const std::vector<ItemKey> &items);
std::vector<ItemKey> fromJson(const QJsonArray &array);

} // namespace plansig
