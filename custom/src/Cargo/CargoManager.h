#pragma once

#include "MissionModule.h"

class CargoFleet;
class CargoLift;
class CargoVehicleStatus;
class Vehicle;

/// \brief Cargo delivery module: "Antar barang" pattern, gripper/winch commands, WINCH_STATUS,
/// the mode of the cargo page (Manual / AB / Waypoint) the formation (CargoFleet) and the
/// multi-lift (CargoLift).
///
/// QML: QGroundControl.corePlugin.cargo (also listed in corePlugin.profiles.modules).
class CargoManager : public MissionModule
{
    Q_OBJECT

    Q_PROPERTY(int      mode  READ mode  WRITE setMode NOTIFY modeChanged)
    Q_PROPERTY(QObject *fleet READ fleet CONSTANT)
    Q_PROPERTY(QObject *lift  READ lift  CONSTANT)

public:
    enum Mode { ModeManual = 0, ModeAB = 1, ModeWaypoint = 2 };
    Q_ENUM(Mode)

    explicit CargoManager(QObject *parent = nullptr);

    int      mode() const { return _mode; }
    void     setMode(int mode);
    QObject *fleet() const;
    QObject *lift() const;
    /// The drone carries a load together with others: no mission start of its own
    bool     inLift(int vehicleId) const;

    /// Parameter of the vehicle's autopilot, NaN when unknown
    static double vehicleParam(Vehicle *vehicle, const QString &name);
    Q_INVOKABLE double param(QObject *vehicle, const QString &name) const;
    /// false: the parameter does not exist on the vehicle
    Q_INVOKABLE bool   setParam(QObject *vehicle, const QString &name, double value) const;

    // MissionModule
    QString moduleId() const final    { return QStringLiteral("cargo"); }
    QString name() const final        { return tr("Cargo"); }
    QString iconSource() const final  { return QStringLiteral("/iteragri/icons/cargo.svg"); }
    QString settingsQml() const final { return QStringLiteral("qrc:/qml/Iteragri/Cargo/CargoSettingsPage.qml"); }
    QStringList complexItemNames() const final;
    ComplexMissionItem *createComplexItem(const QString &complexItemType,
                                          PlanMasterController *masterController,
                                          bool flyView,
                                          const QString &kmlOrShpFile) final;
    QList<PlanCreator *> planCreators(PlanMasterController *planMasterController) final;
    void handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message) final;

signals:
    void modeChanged();

protected:
    MissionVehicleStatus *createStatus(Vehicle *vehicle) final;

private:
    int         _mode  = ModeAB;
    CargoFleet *_fleet = nullptr;
    CargoLift  *_lift  = nullptr;
};
