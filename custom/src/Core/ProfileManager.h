#pragma once

#include <QtCore/QList>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QStringList>

#include "QmlObjectListModel.h"

class MissionModule;
class MissionVehicleStatus;
class Vehicle;

/// \brief Registry of mission modules and the "mission profile" shown per vehicle.
///
/// selectedProfile:
///   "auto"     - per vehicle: the first module that receives its telemetry from it
///                (agri Lua script, winch status, ...); nothing heard -> general
///   <moduleId> - always that module (e.g. "agri", "cargo")
///   "general"  - plain QGroundControl behaviour, no profile panels
/// Exposed to QML as QGroundControl.corePlugin.profiles.
class ProfileManager : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QmlObjectListModel *modules         READ modules         CONSTANT)
    Q_PROPERTY(QString             selectedProfile READ selectedProfile WRITE setSelectedProfile NOTIFY selectedProfileChanged)
    Q_PROPERTY(QStringList         profileIds      READ profileIds      NOTIFY modulesChanged)
    Q_PROPERTY(QStringList         profileNames    READ profileNames    NOTIFY modulesChanged)
    /// Changes whenever the module of any vehicle may have changed (use in QML bindings).
    Q_PROPERTY(int                 revision        READ revision        NOTIFY revisionChanged)
    Q_PROPERTY(QObject            *activeModule    READ activeModule    NOTIFY revisionChanged)
    Q_PROPERTY(QObject            *activeStatus    READ activeStatus    NOTIFY revisionChanged)

public:
    explicit ProfileManager(QObject *parent = nullptr);
    ~ProfileManager() override;

    static constexpr const char *kProfileAuto    = "auto";
    static constexpr const char *kProfileGeneral = "general";

    /// Takes ownership and starts the module.
    void addModule(MissionModule *module);
    QList<MissionModule *> moduleList() const { return _moduleList; }

    QmlObjectListModel *modules() const { return _modules; }
    QString     selectedProfile() const { return _selectedProfile; }
    void        setSelectedProfile(const QString &profile);
    QStringList profileIds() const;
    QStringList profileNames() const;
    int         revision() const { return _revision; }
    QObject    *activeModule() const;
    QObject    *activeStatus() const;

    MissionModule        *moduleForVehicle(Vehicle *vehicle) const;
    MissionVehicleStatus *statusForVehicle(Vehicle *vehicle) const;
    /// Vehicle may start its mission from the first item now (fleet "Mulai / lanjut")
    bool canStartMission(Vehicle *vehicle) const;

    Q_INVOKABLE QObject *moduleFor(QObject *vehicle) const;
    Q_INVOKABLE QObject *statusFor(QObject *vehicle) const;
    Q_INVOKABLE QObject *module(const QString &moduleId) const;
    /// Display name of the profile used for a vehicle ("Umum" if none).
    Q_INVOKABLE QString  profileNameFor(QObject *vehicle) const;

    /// Number of vehicles whose profile action is enabled now (e.g. "resume").
    Q_INVOKABLE int countActionEnabled(const QString &actionId) const;
    /// Runs a profile action on every vehicle where it is enabled. Returns the count.
    Q_INVOKABLE int triggerOnAll(const QString &actionId);
    /// Pauses every flying vehicle: profile "pause" action if it has one, else QGC pause.
    Q_INVOKABLE int pauseAll();

    /// Fleet "Mulai / lanjut": { resume: n, start: m, total: n + m }.
    ///  resume = profile "resume" enabled (agri: Siap lanjut after a refill)
    ///  start  = on the ground, disarmed, a mission on the vehicle and the profile allows a
    ///           start from the first item (agri: Siaga, no breakpoint)
    Q_INVOKABLE QVariantMap fleetGoCounts() const;
    /// Resumes every ready vehicle and starts the mission of every idle one. Returns the count.
    Q_INVOKABLE int fleetGo();

signals:
    void selectedProfileChanged();
    void modulesChanged();
    void revisionChanged();

private slots:
    void _bump();

private:
    QmlObjectListModel      *_modules = nullptr;
    QList<MissionModule *>   _moduleList;
    QString                  _selectedProfile;
    int                      _revision = 0;
};
