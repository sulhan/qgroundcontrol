#include "NoFlyRules.h"

#include <QtCore/QStringList>

#include <algorithm>
#include <cmath>

namespace nofly {

bool sameRing(const Ring &a, const Ring &b, double tolDeg)
{
    if (a.size() != b.size()) {
        return false;
    }
    for (size_t i = 0; i < a.size(); ++i) {
        if ((std::fabs(a[i].lat - b[i].lat) > tolDeg) || (std::fabs(a[i].lon - b[i].lon) > tolDeg)) {
            return false;
        }
    }
    return true;
}

namespace {

bool containsRing(const std::vector<Ring> &rings, const Ring &ring)
{
    return std::any_of(rings.cbegin(), rings.cend(), [&ring](const Ring &r) { return sameRing(r, ring); });
}

} // namespace

FenceSync planFenceSync(const std::vector<FencePolygon> &fence,
                        const std::vector<Ring> &previousMirror,
                        const std::vector<Ring> &zones)
{
    std::vector<Ring> current;
    for (const Ring &z : zones) {
        if (z.size() >= 3) {
            current.push_back(z);
        }
    }

    FenceSync sync;
    std::vector<bool> kept(fence.size(), true);
    for (size_t i = 0; i < fence.size(); ++i) {
        const FencePolygon &p = fence[i];
        if (p.inclusion) {
            continue;
        }
        if (containsRing(previousMirror, p.ring) && !containsRing(current, p.ring)) {
            sync.removeIndices.push_back(static_cast<int>(i));
            kept[i] = false;
        }
    }
    for (const Ring &z : current) {
        bool present = false;
        for (size_t i = 0; i < fence.size(); ++i) {
            if (kept[i] && !fence[i].inclusion && sameRing(fence[i].ring, z)) {
                present = true;
                break;
            }
        }
        if (!present && !containsRing(sync.add, z)) {
            sync.add.push_back(z);
        }
    }
    return sync;
}

// ---------------------------------------------------------------------------------------------

ParamPlan planParams(const QMap<QString, int> &current)
{
    ParamPlan plan;
    auto has = [&current](const char *name) { return current.contains(QLatin1String(name)); };
    auto val = [&current](const char *name) { return current.value(QLatin1String(name)); };
    auto change = [&plan](const char *name, int from, int to) {
        if (from != to) {
            plan.changes.push_back({ QLatin1String(name), from, to });
        }
    };

    for (const char *name : { "FENCE_ENABLE", "FENCE_TYPE", "FENCE_ACTION", "OA_TYPE" }) {
        if (!has(name)) {
            plan.missing.append(QLatin1String(name));
        }
    }

    const bool fenceWasOn = has("FENCE_ENABLE") && (val("FENCE_ENABLE") == 1);
    if (has("FENCE_TYPE")) {
        const int type = val("FENCE_TYPE");
        const int to = fenceWasOn ? (type | kFencePolygon) : ((type & kFenceAltMax) | kFencePolygon);
        change("FENCE_TYPE", type, to);
    }
    if (has("FENCE_ACTION") && (val("FENCE_ACTION") == 0)) {
        change("FENCE_ACTION", 0, 1);
    }
    if (has("FENCE_ENABLE")) {
        change("FENCE_ENABLE", val("FENCE_ENABLE"), 1);
    }
    if (has("AVOID_ENABLE")) {
        change("AVOID_ENABLE", val("AVOID_ENABLE"), val("AVOID_ENABLE") | kAvoidUseFence);
    }
    if (has("GUID_OPTIONS")) {
        change("GUID_OPTIONS", val("GUID_OPTIONS"), val("GUID_OPTIONS") | kGuidedUseWpNav);
    }
    if (has("OA_TYPE")) {
        const int oa = val("OA_TYPE");
        const int to = (oa == 0) ? 2 : ((oa == 1) ? 3 : oa);
        if (to != oa) {
            change("OA_TYPE", oa, to);
            plan.rebootNeeded = true;
        }
    }
    return plan;
}

QString describe(const ParamPlan &plan)
{
    QStringList lines;
    for (const ParamChange &c : plan.changes) {
        lines.append(QStringLiteral("%1 %2 -> %3").arg(c.name).arg(c.from).arg(c.to));
    }
    return lines.join(QLatin1Char('\n'));
}

} // namespace nofly
