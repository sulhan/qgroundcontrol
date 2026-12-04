#include "AgriManager.h"

#include "AgriVehicleStatus.h"
#include "MultiVehicleManager.h"
#include "QmlObjectListModel.h"
#include "Vehicle.h"

#include <QtCore/QByteArray>

AgriManager::AgriManager(QObject *parent)
    : QObject(parent)
    , _statuses(new QmlObjectListModel(this))
{
    MultiVehicleManager *const mvm = MultiVehicleManager::instance();
    (void) connect(mvm, &MultiVehicleManager::vehicleAdded,         this, &AgriManager::_vehicleAdded);
    (void) connect(mvm, &MultiVehicleManager::vehicleRemoved,       this, &AgriManager::_vehicleRemoved);
    (void) connect(mvm, &MultiVehicleManager::activeVehicleChanged, this, &AgriManager::activeStatusChanged);

    // Vehicles that connected before we were created
    QmlObjectListModel *const vehicles = mvm->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        _vehicleAdded(vehicles->value<Vehicle *>(i));
    }
}

AgriManager::~AgriManager()
{
    // Status objects are children of this manager and are deleted with it.
    _statuses->clear();
}

QObject *AgriManager::activeStatus() const
{
    return _status(MultiVehicleManager::instance()->activeVehicle());
}

int AgriManager::readyCount() const
{
    int count = 0;
    for (AgriVehicleStatus *status : _byVehicle) {
        if (status->canResume()) {
            ++count;
        }
    }
    return count;
}

QObject *AgriManager::statusFor(QObject *vehicle) const
{
    return _status(qobject_cast<Vehicle *>(vehicle));
}

int AgriManager::resumeAllReady()
{
    int count = 0;
    for (AgriVehicleStatus *status : _byVehicle) {
        if (status->canResume()) {
            status->resume();
            ++count;
        }
    }
    return count;
}

int AgriManager::pauseAll()
{
    int count = 0;
    for (AgriVehicleStatus *status : _byVehicle) {
        if (status->telemetryAvailable()) {
            status->pause();
            ++count;
        }
    }
    return count;
}

void AgriManager::handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message)
{
    if (message.msgid != MAVLINK_MSG_ID_NAMED_VALUE_FLOAT) {
        return;
    }
    // Only accept agri telemetry from the autopilot component of this vehicle
    if (!vehicle || (message.compid != vehicle->defaultComponentId())) {
        return;
    }
    AgriVehicleStatus *const status = _status(vehicle);
    if (!status) {
        return;
    }

    mavlink_named_value_float_t nv{};
    mavlink_msg_named_value_float_decode(&message, &nv);
    const qsizetype len = qstrnlen(nv.name, MAVLINK_MSG_NAMED_VALUE_FLOAT_FIELD_NAME_LEN);
    const QString name = QString::fromLatin1(nv.name, len);
    if (!name.startsWith(QLatin1String("AG_"))) {
        return;
    }
    status->handleNamedValue(name, nv.value);
}

void AgriManager::_vehicleAdded(Vehicle *vehicle)
{
    if (!vehicle || _byVehicle.contains(vehicle)) {
        return;
    }
    AgriVehicleStatus *const status = new AgriVehicleStatus(vehicle, this);
    (void) connect(status, &AgriVehicleStatus::stateChanged, this, &AgriManager::readyCountChanged);
    _byVehicle.insert(vehicle, status);
    _statuses->append(status);
    emit activeStatusChanged();
    emit readyCountChanged();
}

void AgriManager::_vehicleRemoved(Vehicle *vehicle)
{
    AgriVehicleStatus *const status = _byVehicle.take(vehicle);
    if (!status) {
        return;
    }
    (void) _statuses->removeOne(status);
    status->deleteLater();
    emit activeStatusChanged();
    emit readyCountChanged();
}
