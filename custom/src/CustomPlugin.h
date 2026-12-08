#pragma once

#include <QtCore/QLoggingCategory>
#include <QtQml/QQmlAbstractUrlInterceptor>

#include "QGCCorePlugin.h"
#include "QGCOptions.h"

class AgriManager;
class CargoManager;
class ComplexMissionItem;
class CustomPlugin;
class MissionModule;
class PlanCreator;
class ProfileManager;
class QQmlApplicationEngine;
class SitlConnector;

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

    /// QML: QGroundControl.corePlugin.agri / .cargo / .profiles / .sitl
    Q_PROPERTY(QObject *agri     READ agri     CONSTANT)
    Q_PROPERTY(QObject *cargo    READ cargo    CONSTANT)
    Q_PROPERTY(QObject *profiles READ profiles CONSTANT)
    Q_PROPERTY(QObject *sitl     READ sitl     CONSTANT)

public:
    explicit CustomPlugin(QObject *parent = nullptr);

    static QGCCorePlugin *instance();

    QObject *agri() const;
    QObject *cargo() const;
    QObject *profiles() const;
    QObject *sitl() const;

    // Overrides from QGCCorePlugin
    QGCOptions *options() final { return _options; }
    void adjustSettingMetaData(const QString &settingsGroup, FactMetaData &metaData, bool &userVisible) final;
    void paletteOverride(const QString &colorName, QGCPalette::PaletteColorInfo_t &colorInfo) final;
    QQmlApplicationEngine *createQmlApplicationEngine(QObject *parent) final;
    void destroyQmlApplicationEngine(QQmlApplicationEngine *qmlEngine) final;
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
    SitlConnector *_sitlConnector = nullptr;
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
