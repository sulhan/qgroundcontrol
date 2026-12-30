#include "PlanSignature.h"

#include <QtCore/QJsonValue>

#include <cmath>

namespace plansig {

bool sameMission(const std::vector<ItemKey> &uploaded, const std::vector<ItemKey> &onVehicle)
{
    if (uploaded.empty() || uploaded.size() != onVehicle.size()) {
        return false;
    }
    for (size_t i = 0; i < uploaded.size(); i++) {
        const ItemKey &a = uploaded[i];
        const ItemKey &b = onVehicle[i];
        if (a.command != b.command) {
            return false;
        }
        if (a.command == kCmdDoSprayer && std::fabs(a.param1 - b.param1) > 0.5) {
            return false;
        }
        if (i == 0) {
            continue;   // home: the drone reports its real home position
        }
        if (std::fabs(a.latitude - b.latitude) > kLatLonToleranceDeg
                || std::fabs(a.longitude - b.longitude) > kLatLonToleranceDeg
                || std::fabs(a.altitude - b.altitude) > kAltToleranceM) {
            return false;
        }
    }
    return true;
}

QJsonArray toJson(const std::vector<ItemKey> &items)
{
    QJsonArray array;
    for (const ItemKey &k : items) {
        array.append(QJsonArray{ k.command, k.param1, k.latitude, k.longitude, k.altitude });
    }
    return array;
}

std::vector<ItemKey> fromJson(const QJsonArray &array)
{
    std::vector<ItemKey> items;
    items.reserve(static_cast<size_t>(array.size()));
    for (const QJsonValue &v : array) {
        const QJsonArray a = v.toArray();
        if (a.size() != 5) {
            return {};
        }
        ItemKey k;
        k.command   = a.at(0).toInt();
        k.param1    = a.at(1).toDouble();
        k.latitude  = a.at(2).toDouble();
        k.longitude = a.at(3).toDouble();
        k.altitude  = a.at(4).toDouble();
        items.push_back(k);
    }
    return items;
}

} // namespace plansig
