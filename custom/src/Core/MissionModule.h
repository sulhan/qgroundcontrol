#pragma once

#include <QtCore/QHash>
#include <QtCore/QList>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QStringList>

#include "MAVLinkLib.h"
#include "QmlObjectListModel.h"

class ComplexMissionItem;
class MissionVehicleStatus;
class PlanCreator;
class PlanMasterController;
class Vehicle;

/// \brief One mission type of the app (agri spraying, cargo delivery, ...).
///
/// A module contributes:
///  - complex mission items and "new plan" templates for Plan view
///  - per-vehicle telemetry/status (MissionVehicleStatus) for Fly view
///  - a settings page for the settings drawer (settingsQml)
/// CustomPlugin asks every registered module; ProfileManager decides which module
/// is shown for each vehicle.
class MissionModule : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString             moduleId     READ moduleId     CONSTANT)
    Q_PROPERTY(QString             name         READ name         CONSTANT)
    Q_PROPERTY(QString             iconSource   READ iconSource   CONSTANT)
    Q_PROPERTY(QString             settingsQml  READ settingsQml  CONSTANT)
    Q_PROPERTY(QmlObjectListModel *statuses     READ statuses     CONSTANT)
    Q_PROPERTY(QObject            *activeStatus READ activeStatus NOTIFY activeStatusChanged)

public:
    explicit MissionModule(QObject *parent = nullptr);
    ~MissionModule() override;

    /// Starts tracking vehicles. Call once after construction (createStatus is virtual).
    void start();

    virtual QString moduleId() const = 0;
    virtual QString name() const = 0;
    virtual QString iconSource() const = 0;
    virtual QString settingsQml() const { return QString(); }

    /// Canonical names of the complex items this module adds to Plan view.
    virtual QStringList complexItemNames() const { return QStringList(); }
    /// Creates one of this module's complex items (nullptr if the type is not ours).
    virtual ComplexMissionItem *createComplexItem(const QString &complexItemType,
                                                  PlanMasterController *masterController,
                                                  bool flyView,
                                                  const QString &kmlOrShpFile);
    /// "New plan" templates.
    virtual QList<PlanCreator *> planCreators(PlanMasterController *planMasterController);
    /// Every MAVLink message of every vehicle.
    virtual void handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message);

    QmlObjectListModel   *statuses() const { return _statuses; }
    QObject              *activeStatus() const;
    MissionVehicleStatus *status(Vehicle *vehicle) const { return _byVehicle.value(vehicle, nullptr); }
    QList<MissionVehicleStatus *> statusList() const { return _byVehicle.values(); }
    /// True while this module receives its telemetry from the vehicle.
    bool telemetryActive(Vehicle *vehicle) const;

    Q_INVOKABLE QObject *statusFor(QObject *vehicle) const;

signals:
    void activeStatusChanged();
    /// Telemetry appeared/disappeared for some vehicle (profile auto-detection).
    void telemetryChanged();
    /// Any status of this module changed (state, values, actions).
    void anyStatusChanged();
    /// A status object was created or removed (vehicle connected / disconnected).
    void vehiclesChanged();

protected:
    virtual MissionVehicleStatus *createStatus(Vehicle *vehicle) = 0;

private slots:
    void _vehicleAdded(Vehicle *vehicle);
    void _vehicleRemoved(Vehicle *vehicle);

private:
    QmlObjectListModel                        *_statuses = nullptr;
    QHash<Vehicle *, MissionVehicleStatus *>   _byVehicle;
    bool                                       _started  = false;
};
