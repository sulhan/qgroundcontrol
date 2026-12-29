#include "ProfileManager.h"

#include "MissionModule.h"
#include "MissionVehicleStatus.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "QGCLoggingCategory.h"
#include "Vehicle.h"

#include <QtCore/QSettings>

QGC_LOGGING_CATEGORY(ProfileManagerLog, "Custom.Core.ProfileManager")

namespace {
constexpr const char *kSettingsGroup = "IteragriProfile";
constexpr const char *kSettingsKey   = "selected";
}

ProfileManager::ProfileManager(QObject *parent)
    : QObject(parent)
    , _modules(new QmlObjectListModel(this))
    , _selectedProfile(QLatin1String(kProfileAuto))
{
    QSettings settings;
    settings.beginGroup(QLatin1String(kSettingsGroup));
    _selectedProfile = settings.value(QLatin1String(kSettingsKey), _selectedProfile).toString();
    settings.endGroup();

    MultiVehicleManager *const mvm = MultiVehicleManager::instance();
    (void) connect(mvm, &MultiVehicleManager::activeVehicleChanged, this, &ProfileManager::_bump);
    // vehicle add/remove is signalled through each module (after its status object exists)
}

ProfileManager::~ProfileManager()
{
    // Modules are children of this object and are deleted with it.
    _modules->clear();
}

void ProfileManager::addModule(MissionModule *module)
{
    if (!module || _moduleList.contains(module)) {
        return;
    }
    module->setParent(this);
    (void) connect(module, &MissionModule::telemetryChanged, this, &ProfileManager::_bump);
    (void) connect(module, &MissionModule::vehiclesChanged,  this, &ProfileManager::_bump);
    _moduleList.append(module);
    _modules->append(module);
    module->start();
    emit modulesChanged();
    _bump();
}

void ProfileManager::setSelectedProfile(const QString &profile)
{
    const bool known = (profile == QLatin1String(kProfileAuto)) || (profile == QLatin1String(kProfileGeneral)) || module(profile);
    if (!known || (profile == _selectedProfile)) {
        return;
    }
    _selectedProfile = profile;

    QSettings settings;
    settings.beginGroup(QLatin1String(kSettingsGroup));
    settings.setValue(QLatin1String(kSettingsKey), _selectedProfile);
    settings.endGroup();

    qCDebug(ProfileManagerLog) << "selected profile" << _selectedProfile;
    emit selectedProfileChanged();
    _bump();
}

QStringList ProfileManager::profileIds() const
{
    QStringList ids;
    ids << QLatin1String(kProfileAuto);
    for (const MissionModule *m : _moduleList) {
        ids << m->moduleId();
    }
    ids << QLatin1String(kProfileGeneral);
    return ids;
}

QStringList ProfileManager::profileNames() const
{
    QStringList names;
    names << tr("Otomatis");
    for (const MissionModule *m : _moduleList) {
        names << m->name();
    }
    names << tr("Umum (QGC)");
    return names;
}

MissionModule *ProfileManager::moduleForVehicle(Vehicle *vehicle) const
{
    if (_selectedProfile == QLatin1String(kProfileGeneral)) {
        return nullptr;
    }
    if (_selectedProfile != QLatin1String(kProfileAuto)) {
        for (MissionModule *m : _moduleList) {
            if (m->moduleId() == _selectedProfile) {
                return m;
            }
        }
        return nullptr;
    }
    if (!vehicle) {
        return nullptr;
    }
    for (MissionModule *m : _moduleList) {
        if (m->telemetryActive(vehicle)) {
            return m;
        }
    }
    return nullptr;
}

MissionVehicleStatus *ProfileManager::statusForVehicle(Vehicle *vehicle) const
{
    MissionModule *const m = moduleForVehicle(vehicle);
    return (m && vehicle) ? m->status(vehicle) : nullptr;
}

QObject *ProfileManager::activeModule() const
{
    Vehicle *const active = MultiVehicleManager::instance()->activeVehicle();
    if (!active && (_selectedProfile != QLatin1String(kProfileAuto))) {
        return moduleForVehicle(nullptr);   // fixed profile is known without a vehicle
    }
    return moduleForVehicle(active);
}

QObject *ProfileManager::activeStatus() const
{
    return statusForVehicle(MultiVehicleManager::instance()->activeVehicle());
}

QObject *ProfileManager::moduleFor(QObject *vehicle) const
{
    return moduleForVehicle(qobject_cast<Vehicle *>(vehicle));
}

QObject *ProfileManager::statusFor(QObject *vehicle) const
{
    return statusForVehicle(qobject_cast<Vehicle *>(vehicle));
}

QObject *ProfileManager::module(const QString &moduleId) const
{
    for (MissionModule *m : _moduleList) {
        if (m->moduleId() == moduleId) {
            return m;
        }
    }
    return nullptr;
}

QString ProfileManager::profileNameFor(QObject *vehicle) const
{
    const MissionModule *const m = moduleForVehicle(qobject_cast<Vehicle *>(vehicle));
    return m ? m->name() : tr("Umum");
}

int ProfileManager::countActionEnabled(const QString &actionId) const
{
    int count = 0;
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        const MissionVehicleStatus *const st = statusForVehicle(vehicles->value<Vehicle *>(i));
        if (st && st->actionEnabled(actionId)) {
            ++count;
        }
    }
    return count;
}

int ProfileManager::triggerOnAll(const QString &actionId)
{
    int count = 0;
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        MissionVehicleStatus *const st = statusForVehicle(vehicles->value<Vehicle *>(i));
        if (st && st->actionEnabled(actionId) && st->triggerAction(actionId)) {
            ++count;
        }
    }
    return count;
}

int ProfileManager::pauseAll()
{
    int count = 0;
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const vehicle = vehicles->value<Vehicle *>(i);
        if (!vehicle) {
            continue;
        }
        MissionVehicleStatus *const st = statusForVehicle(vehicle);
        if (st && st->actionEnabled(QStringLiteral("pause"))) {
            if (st->triggerAction(QStringLiteral("pause"))) {
                ++count;
            }
        } else if (vehicle->armed() && vehicle->flying()) {
            vehicle->pauseVehicle();
            ++count;
        }
    }
    return count;
}

bool ProfileManager::canStartMission(Vehicle *vehicle) const
{
    if (!vehicle || vehicle->armed() || vehicle->flying() || !vehicle->missionManager()) {
        return false;
    }
    // ArduPilot keeps home as item 0: a plan needs at least one more item
    const int minItems = vehicle->apmFirmware() ? 2 : 1;
    if (vehicle->missionManager()->missionItems().count() < minItems) {
        return false;
    }
    const MissionVehicleStatus *const st = statusForVehicle(vehicle);
    return !st || (st->missionStartAllowed() && !st->actionEnabled(QStringLiteral("resume")));
}

QVariantMap ProfileManager::fleetGoCounts() const
{
    int resume = 0;
    int start = 0;
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const vehicle = vehicles->value<Vehicle *>(i);
        const MissionVehicleStatus *const st = statusForVehicle(vehicle);
        if (st && st->actionEnabled(QStringLiteral("resume"))) {
            ++resume;
        } else if (canStartMission(vehicle)) {
            ++start;
        }
    }
    return QVariantMap{
        { QStringLiteral("resume"), resume },
        { QStringLiteral("start"),  start },
        { QStringLiteral("total"),  resume + start },
    };
}

int ProfileManager::fleetGo()
{
    int count = 0;
    QmlObjectListModel *const vehicles = MultiVehicleManager::instance()->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        Vehicle *const vehicle = vehicles->value<Vehicle *>(i);
        MissionVehicleStatus *const st = statusForVehicle(vehicle);
        if (st && st->actionEnabled(QStringLiteral("resume"))) {
            if (st->triggerAction(QStringLiteral("resume"))) {
                ++count;
            }
        } else if (canStartMission(vehicle)) {
            qCDebug(ProfileManagerLog) << "fleet start mission, vehicle" << vehicle->id();
            vehicle->startMission();
            ++count;
        }
    }
    return count;
}

void ProfileManager::_bump()
{
    ++_revision;
    emit revisionChanged();
}
