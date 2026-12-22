#pragma once

#include "MissionModule.h"

class AgriVehicleStatus;
class Vehicle;

/// \brief Agri spraying module: spray pattern, refill/resume protocol, AG_* telemetry.
///
/// QML: QGroundControl.corePlugin.agri (also listed in corePlugin.profiles.modules).
class AgriManager : public MissionModule
{
    Q_OBJECT

    Q_PROPERTY(int readyCount READ readyCount NOTIFY readyCountChanged)

public:
    explicit AgriManager(QObject *parent = nullptr);

    // MissionModule
    QString moduleId() const final    { return QStringLiteral("agri"); }
    QString name() const final        { return tr("Semprot"); }
    QString iconSource() const final  { return QStringLiteral("/iteragri/icons/spray.svg"); }
    QString settingsQml() const final { return QStringLiteral("qrc:/qml/Agri/Controls/AgriSettingsPage.qml"); }
    QStringList complexItemNames() const final;
    ComplexMissionItem *createComplexItem(const QString &complexItemType,
                                          PlanMasterController *masterController,
                                          bool flyView,
                                          const QString &kmlOrShpFile) final;
    QList<PlanCreator *> planCreators(PlanMasterController *planMasterController) final;
    void handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message) final;

    int readyCount() const;

    /// Sends RESUME to every vehicle in state Ready. Returns how many were commanded.
    Q_INVOKABLE int resumeAllReady();

    /// Sends PAUSE to every vehicle with agri telemetry.
    Q_INVOKABLE int pauseAll();

    /// Positions flown with the sprayer on in the plan of a MissionController (e.g. the plan held by
    /// another drone, read through a static PlanMasterController): list of QGeoCoordinate, empty
    /// for a plan without DO_SPRAYER. Used by the Plan view to outline where the other drones
    /// will spray (agri::sprayedPositions).
    Q_INVOKABLE QVariantList sprayCoverage(QObject *missionController) const;

signals:
    void readyCountChanged();

protected:
    MissionVehicleStatus *createStatus(Vehicle *vehicle) final;

private:
    AgriVehicleStatus *_agriStatus(Vehicle *vehicle) const;
};
