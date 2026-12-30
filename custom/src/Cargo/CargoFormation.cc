#include "CargoFormation.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <limits>
#include <numeric>

namespace cargo {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kMinSpacingM    = 5.0;
constexpr double kMinHomeM       = 3.0;    ///< launch points closer than this are refused
constexpr double kMinHeightStepM = 2.0;    ///< a smaller step does not count as separation
constexpr double kMinPathM       = 4.0;    ///< paths to the places, when not separated in height

double dist(const NE &a, const NE &b)
{
    return std::hypot(a.n - b.n, a.e - b.e);
}

double pointSegment(const NE &p, const NE &a, const NE &b)
{
    const double dn = b.n - a.n;
    const double de = b.e - a.e;
    const double len2 = (dn * dn) + (de * de);
    double t = 0.0;
    if (len2 > 0.0) {
        t = std::clamp((((p.n - a.n) * dn) + ((p.e - a.e) * de)) / len2, 0.0, 1.0);
    }
    return dist(p, NE{ a.n + (t * dn), a.e + (t * de) });
}

double side(const NE &a, const NE &b, const NE &c)
{
    return ((b.n - a.n) * (c.e - a.e)) - ((b.e - a.e) * (c.n - a.n));
}

} // namespace

std::vector<NE> formationSlots(int count, double spacing, double headingDeg)
{
    // forward, right
    std::vector<NE> body = { { 0.0, 0.0 } };
    const double d = spacing;
    if (count == 2) {
        body.push_back({ 0.0, -d });
    } else if (count == 3) {
        const double back = -d * std::sqrt(3.0) / 2.0;
        body.push_back({ back, -d / 2.0 });
        body.push_back({ back, d / 2.0 });
    } else if (count >= 4) {
        body.push_back({ 0.0, -d });
        body.push_back({ -d, 0.0 });
        body.push_back({ -d, -d });
    }
    const double h = headingDeg * kPi / 180.0;
    std::vector<NE> out;
    for (const NE &b : body) {
        out.push_back({ (b.n * std::cos(h)) - (b.e * std::sin(h)), (b.n * std::sin(h)) + (b.e * std::cos(h)) });
    }
    return out;
}

std::vector<int> assignSlots(const std::vector<NE> &drones, const std::vector<NE> &places)
{
    std::vector<int> order(places.size());
    std::iota(order.begin(), order.end(), 0);
    if (drones.size() != places.size() || (drones.size() < 2)) {
        return order;
    }
    std::vector<int> best = order;
    double bestCost = std::numeric_limits<double>::infinity();
    do {
        double cost = 0.0;
        for (size_t i = 1; i < drones.size(); ++i) {
            const double d = dist(drones[i], places[static_cast<size_t>(order[i])]);
            cost += d * d;
        }
        if (cost < (bestCost - 1e-9)) {
            bestCost = cost;
            best = order;
        }
    } while (std::next_permutation(order.begin() + 1, order.end()));
    return best;
}

double segmentDistance(const NE &a1, const NE &a2, const NE &b1, const NE &b2)
{
    if (((side(a1, a2, b1) * side(a1, a2, b2)) < 0.0) && ((side(b1, b2, a1) * side(b1, b2, a2)) < 0.0)) {
        return 0.0;
    }
    return std::min({ pointSegment(a1, b1, b2), pointSegment(a2, b1, b2), pointSegment(b1, a1, a2), pointSegment(b2, a1, a2) });
}

std::string validateFormation(const FormationInput &in)
{
    const int n = static_cast<int>(in.homes.size());
    if ((n < 2) || (n > kMaxFormation)) {
        return "Formasi butuh 2 sampai 4 drone.";
    }
    if (!std::isfinite(in.spacing) || (in.spacing < kMinSpacingM)) {
        return "Jarak antar drone minimal 5 m.";
    }
    if (!std::isfinite(in.heightStep) || (in.heightStep < 0.0)) {
        return "Beda tinggi tidak valid.";
    }
    const std::vector<NE> places = formationSlots(n, in.spacing, in.headingDeg);
    const std::vector<int> slotOf = assignSlots(in.homes, places);
    for (int a = 0; a < n; ++a) {
        for (int b = a + 1; b < n; ++b) {
            const NE &ha = in.homes[static_cast<size_t>(a)];
            const NE &hb = in.homes[static_cast<size_t>(b)];
            if (dist(ha, hb) < kMinHomeM) {
                return "Titik lepas landas dua drone berjarak kurang dari 3 m.";
            }
            if (in.heightStep >= kMinHeightStepM) {
                continue;
            }
            const NE &sa = places[static_cast<size_t>(slotOf[static_cast<size_t>(a)])];
            const NE &sb = places[static_cast<size_t>(slotOf[static_cast<size_t>(b)])];
            if (segmentDistance(ha, sa, hb, sb) < kMinPathM) {
                return "Jalur drone ke posisi formasi berpotongan pada tinggi yang hampir sama. Isi beda tinggi minimal 2 m.";
            }
        }
    }
    return std::string();
}

double liftRopeHeight(double rope, double radius)
{
    return std::sqrt(std::max(0.0, (rope * rope) - (radius * radius)));
}

std::string validateLiftPlaces(const std::vector<NE> &drones, double rope, double minDistance)
{
    const size_t n = drones.size();
    if ((n < 2) || (n > static_cast<size_t>(kMaxFormation))) {
        return "Multi-lift butuh 2 sampai 4 drone.";
    }
    char text[160];
    NE mid;
    double closest = std::numeric_limits<double>::infinity();
    for (size_t i = 0; i < n; ++i) {
        mid.n += drones[i].n / static_cast<double>(n);
        mid.e += drones[i].e / static_cast<double>(n);
        for (size_t k = i + 1; k < n; ++k) {
            closest = std::min(closest, dist(drones[i], drones[k]));
        }
    }
    if (closest < (1.6 * minDistance)) {
        (void) std::snprintf(text, sizeof(text), "Dua drone berjarak %.1f m. Untuk multi-lift minimal %.1f m.", closest, 1.6 * minDistance);
        return text;
    }
    double rMin = std::numeric_limits<double>::infinity();
    double rMax = 0.0;
    for (const NE &d : drones) {
        rMin = std::min(rMin, dist(mid, d));
        rMax = std::max(rMax, dist(mid, d));
    }
    if (rMax > (1.25 * rMin)) {
        return "Drone tidak sama jauh dari muatan. Susun melingkar dengan muatan di tengah.";
    }
    if (rMax > (0.7 * rope)) {
        (void) std::snprintf(text, sizeof(text), "Drone berdiri %.1f m dari muatan: tali minimal %.1f m.", rMax, rMax / 0.7);
        return text;
    }
    return std::string();
}

PathConflict pathConflict(const std::vector<PathPoint> &a, const std::vector<PathPoint> &b,
                          double minHorizontal, double minVertical, double ignoreM)
{
    PathConflict best;
    if ((a.size() < 2) || (b.size() < 2)) {
        return best;
    }
    double total = 0.0;
    for (size_t i = 1; i < a.size(); ++i) {
        total += std::hypot(a[i].n - a[i - 1].n, a[i].e - a[i - 1].e, a[i].h - a[i - 1].h);
    }
    const double step = std::max(1.0, total / 2000.0);
    for (size_t i = 1; i < a.size(); ++i) {
        const PathPoint &p = a[i - 1];
        const PathPoint &q = a[i];
        const int parts = std::max(1, static_cast<int>(std::ceil(std::hypot(q.n - p.n, q.e - p.e, q.h - p.h) / step)));
        for (int s = 0; s <= parts; ++s) {
            const double t = static_cast<double>(s) / parts;
            const PathPoint x{ p.n + ((q.n - p.n) * t), p.e + ((q.e - p.e) * t), p.h + ((q.h - p.h) * t) };
            if (std::hypot(x.n - a.front().n, x.e - a.front().e) < ignoreM) {
                continue;
            }
            for (size_t k = 1; k < b.size(); ++k) {
                const double dn = b[k].n - b[k - 1].n;
                const double de = b[k].e - b[k - 1].e;
                const double len2 = (dn * dn) + (de * de);
                double u = 0.0;
                double h = b[k].h;
                if (len2 > 1e-6) {
                    u = std::clamp((((x.n - b[k - 1].n) * dn) + ((x.e - b[k - 1].e) * de)) / len2, 0.0, 1.0);
                    h = b[k - 1].h + ((b[k].h - b[k - 1].h) * u);
                } else {
                    // straight up or down: the height of that leg nearest to x
                    h = std::clamp(x.h, std::min(b[k - 1].h, b[k].h), std::max(b[k - 1].h, b[k].h));
                }
                const double d = std::hypot(x.n - (b[k - 1].n + (dn * u)), x.e - (b[k - 1].e + (de * u)));
                if ((d < minHorizontal) && (std::fabs(x.h - h) < minVertical) && (!best.found || (d < best.distance))) {
                    best = { true, d, x.h, h };
                }
            }
        }
    }
    return best;
}

} // namespace cargo
