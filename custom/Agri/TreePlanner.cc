#include "TreePlanner.h"

#include <algorithm>
#include <cmath>

namespace agri {

namespace {

double dist(const Vec2 &a, const Vec2 &b)
{
    return std::hypot(a.x - b.x, a.y - b.y);
}

} // namespace

int sprayDurationS(double doseL, double hoverFlowLpm)
{
    if ((doseL <= 0.0) || (hoverFlowLpm <= 0.0)) {
        return 0;
    }
    return std::max(1, static_cast<int>(std::lround(doseL / hoverFlowLpm * 60.0)));
}

TreePlan planTrees(const std::vector<Tree> &trees, const TreeParams &params)
{
    TreePlan plan;
    if (trees.empty()) {
        plan.error = TreePlanError::NoTrees;
        return plan;
    }
    if ((params.hoverFlowLpm <= 0.0) || (params.speed <= 0.0) || (params.tankLiters <= 0.0)) {
        plan.error = TreePlanError::ParamsInvalid;
        return plan;
    }
    for (const Tree &t : trees) {
        if (t.doseL < 0.0) {
            plan.error = TreePlanError::ParamsInvalid;
            return plan;
        }
    }

    plan.commands.push_back({ TreeCmdType::ChangeSpeed, -1, Vec2(), 0.0, 0 });
    plan.commands.push_back({ TreeCmdType::SprayerOff, -1, Vec2(), 0.0, 0 });

    double tank = params.tankLiters;
    Vec2 prev = params.hasStart ? params.start : trees.front().p;
    for (size_t i = 0; i < trees.size(); ++i) {
        const Tree &t = trees[i];
        const int idx = static_cast<int>(i);
        const int sec = sprayDurationS(t.doseL, params.hoverFlowLpm);
        const double liters = sec * params.hoverFlowLpm / 60.0;
        plan.sprayS.push_back(sec);
        plan.appliedL.push_back(liters);

        plan.distanceM += dist(prev, t.p);
        prev = t.p;

        plan.commands.push_back({ TreeCmdType::Waypoint, idx, t.p, t.flightAlt, 0 });
        if (sec > 0) {
            plan.commands.push_back({ TreeCmdType::SprayerOn, idx, t.p, t.flightAlt, 0 });
            plan.commands.push_back({ TreeCmdType::Hover, idx, t.p, t.flightAlt, sec });
            plan.commands.push_back({ TreeCmdType::SprayerOff, idx, t.p, t.flightAlt, 0 });
        }

        if ((liters > 0.0) && (liters > tank + 1e-9)) {
            // the FC script returns for a refill while on this tree, then resumes on it
            plan.refillBefore.push_back(idx);
            ++plan.refillsRequired;
            tank = params.tankLiters;
        }
        tank -= liters;
        plan.litersRequired += liters;
        plan.sprayTimeS += sec;
    }
    if (params.hasStart) {
        plan.distanceM += dist(prev, params.start);
    }
    plan.transitTimeS = plan.distanceM / params.speed + params.stopOverheadS * static_cast<double>(trees.size());
    return plan;
}

std::vector<int> orderTrees(const std::vector<Vec2> &points, bool hasStart, const Vec2 &start)
{
    const int n = static_cast<int>(points.size());
    std::vector<int> order;
    if (n == 0) {
        return order;
    }
    // nearest neighbour
    std::vector<bool> used(n, false);
    Vec2 cur = hasStart ? start : points[0];
    for (int k = 0; k < n; ++k) {
        int best = -1;
        double bestD = 0.0;
        for (int i = 0; i < n; ++i) {
            if (used[i]) {
                continue;
            }
            const double d = dist(cur, points[i]);
            if ((best < 0) || (d < bestD)) {
                best = i;
                bestD = d;
            }
        }
        used[best] = true;
        order.push_back(best);
        cur = points[best];
    }
    // 2-opt on the open path (start fixed when known)
    if (n >= 3) {
        const int maxPasses = 50;
        for (int pass = 0; pass < maxPasses; ++pass) {
            bool improved = false;
            for (int i = 0; i < n - 1; ++i) {
                for (int j = i + 1; j < n; ++j) {
                    const Vec2 &a = (i == 0) ? (hasStart ? start : points[order[0]]) : points[order[i - 1]];
                    const Vec2 &b = points[order[i]];
                    const Vec2 &c = points[order[j]];
                    const bool lastEdge = (j == n - 1);
                    // without a fixed start the first point can move too (i == 0 has no edge before it)
                    const double before = ((i == 0 && !hasStart) ? 0.0 : dist(a, b))
                                          + (lastEdge ? 0.0 : dist(c, points[order[j + 1]]));
                    const double after  = ((i == 0 && !hasStart) ? 0.0 : dist(a, c))
                                          + (lastEdge ? 0.0 : dist(b, points[order[j + 1]]));
                    if (after + 1e-9 < before) {
                        std::reverse(order.begin() + i, order.begin() + j + 1);
                        improved = true;
                    }
                }
            }
            if (!improved) {
                break;
            }
        }
    }
    return order;
}

std::string treePlanErrorText(TreePlanError error)
{
    switch (error) {
    case TreePlanError::None:          return std::string();
    case TreePlanError::NoTrees:       return "Belum ada pohon. Ketuk peta atau pakai Track untuk menambah pohon.";
    case TreePlanError::ParamsInvalid: return "Parameter tidak valid: debit, kecepatan dan tangki harus > 0, dosis tidak boleh negatif.";
    }
    return std::string();
}

} // namespace agri
