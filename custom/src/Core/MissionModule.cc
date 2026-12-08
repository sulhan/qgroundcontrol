#include "MissionModule.h"

#include "MissionVehicleStatus.h"
#include "MultiVehicleManager.h"
#include "Vehicle.h"

MissionModule::MissionModule(QObject *parent)
    : QObject(parent)
    , _statuses(new QmlObjectListModel(this))
{
}

MissionModule::~MissionModule()
{
    // Status objects are children of this module and are deleted with it.
    _statuses->clear();
}

void MissionModule::start()
{
    if (_started) {
        return;
    }
    _started = true;

    MultiVehicleManager *const mvm = MultiVehicleManager::instance();
    (void) connect(mvm, &MultiVehicleManager::vehicleAdded,         this, &MissionModule::_vehicleAdded);
    (void) connect(mvm, &MultiVehicleManager::vehicleRemoved,       this, &MissionModule::_vehicleRemoved);
    (void) connect(mvm, &MultiVehicleManager::activeVehicleChanged, this, &MissionModule::activeStatusChanged);

    // Vehicles that connected before we were started
    QmlObjectListModel *const vehicles = mvm->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        _vehicleAdded(vehicles->value<Vehicle *>(i));
    }
}

ComplexMissionItem *MissionModule::createComplexItem(const QString & /*complexItemType*/,
                                                     PlanMasterController * /*masterController*/,
                                                     bool /*flyView*/,
                                                     const QString & /*kmlOrShpFile*/)
{
    return nullptr;
}

QList<PlanCreator *> MissionModule::planCreators(PlanMasterController * /*planMasterController*/)
{
    return QList<PlanCreator *>();
}

void MissionModule::handleMavlinkMessage(Vehicle * /*vehicle*/, const mavlink_message_t & /*message*/)
{
}

QObject *MissionModule::activeStatus() const
{
    return status(MultiVehicleManager::instance()->activeVehicle());
}

bool MissionModule::telemetryActive(Vehicle *vehicle) const
{
    const MissionVehicleStatus *const st = status(vehicle);
    return st && st->telemetryAvailable();
}

QObject *MissionModule::statusFor(QObject *vehicle) const
{
    return status(qobject_cast<Vehicle *>(vehicle));
}

void MissionModule::_vehicleAdded(Vehicle *vehicle)
{
    if (!vehicle || _byVehicle.contains(vehicle)) {
        return;
    }
    MissionVehicleStatus *const st = createStatus(vehicle);
    if (!st) {
        return;
    }
    st->setParent(this);
    (void) connect(st, &MissionVehicleStatus::telemetryAvailableChanged, this, &MissionModule::telemetryChanged);
    (void) connect(st, &MissionVehicleStatus::statusChanged,             this, &MissionModule::anyStatusChanged);
    _byVehicle.insert(vehicle, st);
    _statuses->append(st);
    emit activeStatusChanged();
    emit anyStatusChanged();
    emit vehiclesChanged();
}

void MissionModule::_vehicleRemoved(Vehicle *vehicle)
{
    MissionVehicleStatus *const st = _byVehicle.take(vehicle);
    if (!st) {
        return;
    }
    (void) _statuses->removeOne(st);
    const bool hadTelemetry = st->telemetryAvailable();
    st->deleteLater();
    emit activeStatusChanged();
    emit anyStatusChanged();
    emit vehiclesChanged();
    if (hadTelemetry) {
        emit telemetryChanged();
    }
}
