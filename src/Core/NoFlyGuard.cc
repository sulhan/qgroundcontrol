#include "NoFlyGuard.h"

#include "Fact.h"
#include "GeoFenceManager.h"
#include "MultiVehicleManager.h"
#include "NoFlyRules.h"
#include "ParameterManager.h"
#include "QGCApplication.h"
#include "QGCFenceCircle.h"
#include "QGCFencePolygon.h"
#include "QGCLoggingCategory.h"
#include "QmlObjectListModel.h"
#include "Vehicle.h"
#include "VehicleLinkManager.h"

QGC_LOGGING_CATEGORY(NoFlyGuardLog, "Custom.Core.NoFlyGuard")

namespace {
constexpr const char *kParamNames[] = {
    "FENCE_ENABLE", "FENCE_TYPE", "FENCE_ACTION", "AVOID_ENABLE", "GUID_OPTIONS", "OA_TYPE",
};
}

NoFlyGuard::NoFlyGuard(QObject *parent)
    : QObject(parent)
{
    MultiVehicleManager *const mvm = MultiVehicleManager::instance();
    (void) connect(mvm, &MultiVehicleManager::vehicleAdded,   this, &NoFlyGuard::_vehicleAdded);
    (void) connect(mvm, &MultiVehicleManager::vehicleRemoved, this, &NoFlyGuard::_vehicleRemoved);
    for (int i = 0; i < mvm->vehicles()->count(); ++i) {
        _vehicleAdded(mvm->vehicles()->value<Vehicle *>(i));
    }
}

void NoFlyGuard::_bump()
{
    ++_revision;
    emit changed();
}

void NoFlyGuard::_vehicleAdded(Vehicle *vehicle)
{
    if (!vehicle) {
        return;
    }
    State st;
    st.vehicle = vehicle;
    _states.insert(vehicle->id(), st);

    // Fence read from the FC after connecting, or a plan (mission + fence) just uploaded
    (void) connect(vehicle->geoFenceManager(), &GeoFenceManager::loadComplete, this, [this, vehicle]() {
        _evaluate(vehicle);
    });
    (void) connect(vehicle->geoFenceManager(), &GeoFenceManager::sendComplete, this, [this, vehicle](bool error) {
        if (!error) {
            _evaluate(vehicle);
        }
    });
    (void) connect(vehicle->parameterManager(), &ParameterManager::parametersReadyChanged, this, [this, vehicle](bool ready) {
        if (ready) {
            _evaluate(vehicle);
        }
    });
    // Changes wait while the drone is armed
    (void) connect(vehicle, &Vehicle::armedChanged, this, [this, vehicle](bool armed) {
        if (!armed) {
            _evaluate(vehicle);
        } else {
            _bump();
        }
    });
    // FC restart: the link drops and comes back
    (void) connect(vehicle->vehicleLinkManager(), &VehicleLinkManager::communicationLostChanged, this, [this, vehicle](bool lost) {
        auto it = _states.find(vehicle->id());
        if ((it != _states.end()) && !lost && it->rebootRequested) {
            it->rebootRequested = false;
            it->rebootPending   = false;
            qCDebug(NoFlyGuardLog) << "vehicle" << vehicle->id() << "back after restart";
            _evaluate(vehicle);
            _bump();
        }
    });

    _evaluate(vehicle);
}

void NoFlyGuard::_vehicleRemoved(Vehicle *vehicle)
{
    if (vehicle && _states.remove(vehicle->id())) {
        _bump();
    }
}

void NoFlyGuard::_evaluate(Vehicle *vehicle)
{
    auto it = _states.find(vehicle ? vehicle->id() : -1);
    if (it == _states.end()) {
        return;
    }
    State &st = *it;

    GeoFenceManager *const fence = vehicle->geoFenceManager();
    st.zones = fence->polygons().count() + fence->circles().count();
    if ((st.zones == 0) || !vehicle->parameterManager()->parametersReady()) {
        st.waitingForLanding = false;
        _bump();
        return;
    }

    QMap<QString, int> current;
    ParameterManager *const pm = vehicle->parameterManager();
    for (const char *name : kParamNames) {
        const QString paramName = QLatin1String(name);
        if (pm->parameterExists(ParameterManager::defaultComponentId, paramName)) {
            current.insert(paramName, pm->getParameter(ParameterManager::defaultComponentId, paramName)->rawValue().toInt());
        }
    }
    const nofly::ParamPlan plan = nofly::planParams(current);
    st.noPathPlanner = plan.missing.contains(QStringLiteral("OA_TYPE"));

    if (plan.changes.empty()) {
        st.waitingForLanding = false;
        _bump();
        return;
    }
    if (vehicle->armed()) {
        // Never switch fence / path planning on in the air: done after landing (armedChanged)
        st.waitingForLanding = true;
        _bump();
        return;
    }

    st.waitingForLanding = false;
    for (const nofly::ParamChange &c : plan.changes) {
        pm->getParameter(ParameterManager::defaultComponentId, c.name)->setRawValue(c.to);
    }
    if (plan.rebootNeeded) {
        st.rebootPending = true;
    }
    qCDebug(NoFlyGuardLog) << "vehicle" << vehicle->id() << "zones" << st.zones << nofly::describe(plan);

    QString text = tr("Drone %1 punya %2 zona larangan. Parameter FC diatur agar zona berlaku di semua mode terbang:\n\n%3")
                       .arg(vehicle->id()).arg(st.zones).arg(nofly::describe(plan));
    if (plan.rebootNeeded) {
        text += tr("\n\nRestart FC (tombol di halaman Terbang) agar AUTO, RTL dan GUIDED menghindari zona. "
                   "Sebelum restart, FC menolak arming.");
    }
    qgcApp()->showAppMessage(text, tr("Zona larangan"));
    _bump();
}

const NoFlyGuard::State *NoFlyGuard::_stateFor(QObject *vehicle) const
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (!v) {
        return nullptr;
    }
    auto it = _states.constFind(v->id());
    return (it == _states.cend()) ? nullptr : &(*it);
}

int NoFlyGuard::zoneCount(QObject *vehicle) const
{
    const State *st = _stateFor(vehicle);
    return st ? st->zones : 0;
}

bool NoFlyGuard::rebootPending(QObject *vehicle) const
{
    const State *st = _stateFor(vehicle);
    return st && (st->zones > 0) && st->rebootPending;
}

QString NoFlyGuard::notice(QObject *vehicle) const
{
    const State *st = _stateFor(vehicle);
    if (!st || (st->zones == 0)) {
        return QString();
    }
    if (st->rebootRequested) {
        return tr("FC sedang restart...");
    }
    if (st->rebootPending) {
        return tr("Zona larangan: restart FC agar jalur otomatis menghindari zona");
    }
    if (st->waitingForLanding) {
        return tr("Zona larangan belum aktif penuh: diatur setelah drone mendarat");
    }
    if (st->noPathPlanner) {
        return tr("Firmware tanpa OA_TYPE: AUTO / RTL tidak memutari zona, hanya berhenti saat masuk");
    }
    return QString();
}

void NoFlyGuard::rebootVehicle(QObject *vehicle)
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    auto it = _states.find(v ? v->id() : -1);
    if ((it == _states.end()) || v->armed()) {
        return;
    }
    it->rebootRequested = true;
    v->rebootVehicle();
    _bump();
}
