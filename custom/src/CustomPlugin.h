#pragma once

#include <QtCore/QLoggingCategory>
#include <QtQml/QQmlAbstractUrlInterceptor>

#include "QGCCorePlugin.h"
#include "QGCOptions.h"

class AgriManager;
class ComplexMissionItem;
class CustomPlugin;
class PlanCreator;
class QQmlApplicationEngine;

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

/// \brief Core plugin of the agricultural build of QGroundControl.
///
/// Adds the "Penyemprotan" spray pattern to Plan view, the agri status/fleet panels
/// to Fly view (via FlyViewCustomLayer.qml override) and routes the agri telemetry.
class CustomPlugin : public QGCCorePlugin
{
    Q_OBJECT

    /// Agri manager for QML: QGroundControl.corePlugin.agri
    Q_PROPERTY(QObject *agri READ agri CONSTANT)

public:
    explicit CustomPlugin(QObject *parent = nullptr);

    static QGCCorePlugin *instance();

    QObject *agri() const;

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
    CustomOptions *_options = nullptr;
    AgriManager *_agriManager = nullptr;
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
