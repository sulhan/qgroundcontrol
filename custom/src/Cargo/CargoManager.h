#pragma once

#include "MissionModule.h"

class CargoVehicleStatus;
class Vehicle;

/// \brief Cargo delivery module: "Antar barang" pattern, gripper/winch commands, WINCH_STATUS.
///
/// QML: QGroundControl.corePlugin.cargo (also listed in corePlugin.profiles.modules).
class CargoManager : public MissionModule
{
    Q_OBJECT

public:
    explicit CargoManager(QObject *parent = nullptr);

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

protected:
    MissionVehicleStatus *createStatus(Vehicle *vehicle) final;
};
