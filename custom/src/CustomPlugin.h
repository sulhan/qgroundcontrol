#pragma once

#include <QtPositioning/QGeoCoordinate>

#include <QtCore/QLoggingCategory>
#include <QtQml/QQmlAbstractUrlInterceptor>

#include "QGCCorePlugin.h"
#include "QGCOptions.h"

class AgriManager;
class PlanStore;
class CargoManager;
class ComplexMissionItem;
class CustomPlugin;
class MissionModule;
class PlanCreator;
class ProfileManager;
class QQmlApplicationEngine;
class Vehicle;

Q_DECLARE_LOGGING_CATEGORY(CustomLog)

/*===========================================================================*/

class CustomOptions : public QGCOptions
{
    Q_OBJECT

public:
    explicit CustomOptions(CustomPlugin *plugin, QObject *parent = nullptr);

private:
    CustomPlugin *_plugin = nullptr;
};

/*===========================================================================*/

/// \brief Core plugin of Iteragri (QGroundControl custom build).
///
/// Mission types are MissionModule objects (agri spraying, cargo delivery, ...) kept by
/// ProfileManager. Every module adds its patterns/templates to Plan view and its status
/// to the profile-agnostic Fly view (toolbar pill, bottom strip, fleet panel).
class CustomPlugin : public QGCCorePlugin
{
    Q_OBJECT

    /// QML: QGroundControl.corePlugin.agri / .cargo / .profiles
    Q_PROPERTY(QObject *agri     READ agri     CONSTANT)
    Q_PROPERTY(QObject *cargo    READ cargo    CONSTANT)
    Q_PROPERTY(QObject *profiles READ profiles CONSTANT)
    /// QML: QGroundControl.corePlugin.planStore (plans per drone for the Plan view)
    Q_PROPERTY(QObject *planStore READ planStore CONSTANT)
    /// QML: QGroundControl.corePlugin.noFly (no-fly zones in force on each drone)
    Q_PROPERTY(QObject *noFly READ noFly CONSTANT)

public:
    explicit CustomPlugin(QObject *parent = nullptr);

    static QGCCorePlugin *instance();

    QObject *agri() const;
    QObject *planStore() const;
    QObject *cargo() const;
    QObject *profiles() const;
    QObject *noFly() const;

    /// QML-safe replacement for vehicle.getFact(name). FactGroup::getFact() leaves the returned
    /// Fact without an owner, so QML takes JavaScript ownership and its garbage collector deletes
    /// the Fact once QML drops the reference (e.g. after switching the active drone). Facts such
    /// as Vehicle::flightTime are members of Vehicle, so that delete crashes the app. This helper
    /// marks the Fact C++-owned before handing it to QML.
    Q_INVOKABLE QObject *vehicleFact(QObject *vehicle, const QString &name) const;
    /// Go to location at a chosen height above home (ArduPilot: MAV_CMD_DO_REPOSITION, frame
    /// GLOBAL_RELATIVE_ALT, switches to GUIDED). false: not possible, QML falls back to QGC's own
    /// Go to location, which keeps the current height.
    Q_INVOKABLE bool gotoLocationAtAltitude(QObject *vehicle, const QGeoCoordinate &coordinate, double relativeAltitudeM);

    // Overrides from QGCCorePlugin
    QGCOptions *options() final { return _options; }
    void adjustSettingMetaData(const QString &settingsGroup, FactMetaData &metaData, bool &userVisible) final;
    void paletteOverride(const QString &colorName, QGCPalette::PaletteColorInfo_t &colorInfo) final;
    QQmlApplicationEngine *createQmlApplicationEngine(QObject *parent) final;
    void destroyQmlApplicationEngine(QQmlApplicationEngine *qmlEngine) final;
    /// Loads the Iteragri shell (login, home, mission pages) instead of the stock MainWindow.qml
    void createRootWindow(QQmlApplicationEngine *qmlEngine) final;
    /// No update check against the QGroundControl release feed
    QString stableVersionCheckFileUrl() const final { return QString(); }
    bool mavlinkMessage(Vehicle *vehicle, LinkInterface *link, const mavlink_message_t &message) final;

    QVariantList complexMissionItemNames(Vehicle *vehicle) final;
    ComplexMissionItem *createComplexMissionItem(const QString &complexItemType,
                                                 PlanMasterController *masterController,
                                                 bool flyView,
                                                 const QString &kmlOrShpFile = QString()) final;
    QList<PlanCreator *> planCreators(PlanMasterController *planMasterController) final;

private:
    void _createModules();
    QList<MissionModule *> _orderedModules() const;

    CustomOptions *_options = nullptr;
    ProfileManager *_profileManager = nullptr;
    AgriManager *_agriManager = nullptr;
    CargoManager *_cargoManager = nullptr;
    PlanStore *_planStore = nullptr;
    void _refreshPlannedArea(Vehicle *vehicle);
    class NoFlyGuard *_noFlyGuard = nullptr;
    QQmlApplicationEngine *_qmlEngine = nullptr;
    class CustomOverrideInterceptor *_urlInterceptor = nullptr;
};

/*===========================================================================*/

/// Redirects qrc:/qml/... loads to qrc:/Custom/qml/... when an override exists.
class CustomOverrideInterceptor : public QQmlAbstractUrlInterceptor
{
public:
    CustomOverrideInterceptor() = default;

    QUrl intercept(const QUrl &url, QQmlAbstractUrlInterceptor::DataType type) final;
};
