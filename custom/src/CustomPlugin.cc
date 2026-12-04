#include "CustomPlugin.h"

#include "AgriManager.h"
#include "AppSettings.h"
#include "QGCLoggingCategory.h"
#include "QGCMAVLink.h"
#include "SprayComplexItem.h"
#include "SprayPlanCreator.h"

#include <QtCore/QApplicationStatic>
#include <QtCore/QFile>
#include <QtQml/QQmlApplicationEngine>

QGC_LOGGING_CATEGORY(CustomLog, "Custom.CustomPlugin")

Q_APPLICATION_STATIC(CustomPlugin, _customPluginInstance);

CustomOptions::CustomOptions(CustomPlugin *plugin, QObject *parent)
    : QGCOptions(parent)
    , _plugin(plugin)
{
    Q_CHECK_PTR(_plugin);
}

/*===========================================================================*/

CustomPlugin::CustomPlugin(QObject *parent)
    : QGCCorePlugin(parent)
    , _options(new CustomOptions(this, this))
{
    qCDebug(CustomLog) << this;
}

QGCCorePlugin *CustomPlugin::instance()
{
    return _customPluginInstance();
}

QObject *CustomPlugin::agri() const
{
    return _agriManager;
}

void CustomPlugin::adjustSettingMetaData(const QString &settingsGroup, FactMetaData &metaData, bool &userVisible)
{
    QGCCorePlugin::adjustSettingMetaData(settingsGroup, metaData, userVisible);

    if (settingsGroup == AppSettings::settingsGroup) {
        // Plans created without a connected vehicle are for an ArduPilot multirotor sprayer.
        if (metaData.name() == AppSettings::offlineEditingFirmwareClassName) {
            metaData.setRawDefaultValue(QGCMAVLink::FirmwareClassArduPilot);
            userVisible = false;
        } else if (metaData.name() == AppSettings::offlineEditingVehicleClassName) {
            metaData.setRawDefaultValue(QGCMAVLink::VehicleClassMultiRotor);
            userVisible = false;
        }
    }
}

QQmlApplicationEngine *CustomPlugin::createQmlApplicationEngine(QObject *parent)
{
    // Base adds "qrc:/qml" to the import path, which covers Agri.Plan and Agri.Controls.
    _qmlEngine = QGCCorePlugin::createQmlApplicationEngine(parent);

    // Created here: vehicle manager is up and QML has not been loaded yet.
    if (!_agriManager) {
        _agriManager = new AgriManager(this);
    }

    _urlInterceptor = new CustomOverrideInterceptor();
    _qmlEngine->addUrlInterceptor(_urlInterceptor);

    return _qmlEngine;
}

/*void CustomPlugin::destroyQmlApplicationEngine(QQmlApplicationEngine *qmlEngine)
{
    if (qmlEngine && (qmlEngine == _qmlEngine)) {
        qmlEngine->removeUrlInterceptor(_urlInterceptor);
        delete _urlInterceptor;
        _urlInterceptor = nullptr;
        _qmlEngine = nullptr;
    }

    QGCCorePlugin::destroyQmlApplicationEngine(qmlEngine);
}*/

void CustomPlugin::destroyQmlApplicationEngine(QQmlApplicationEngine *qmlEngine)
{
    if (qmlEngine && (qmlEngine == _qmlEngine)) {
        if (_urlInterceptor) {
            qmlEngine->removeUrlInterceptor(_urlInterceptor);
            delete _urlInterceptor;
            _urlInterceptor = nullptr;
        }

        _qmlEngine = nullptr;
    }
}

////

bool CustomPlugin::mavlinkMessage(Vehicle *vehicle, LinkInterface *link, const mavlink_message_t &message)
{
    if (_agriManager) {
        _agriManager->handleMavlinkMessage(vehicle, message);
    }
    // Never swallow messages: normal QGC processing continues.
    return QGCCorePlugin::mavlinkMessage(vehicle, link, message);
}

/*===========================================================================*/

QVariantList CustomPlugin::complexMissionItemNames(Vehicle *vehicle)
{
    QVariantList items = QGCCorePlugin::complexMissionItemNames(vehicle);

    QVariantMap entry;
    entry[QStringLiteral("canonicalName")]  = QString(SprayComplexItem::canonicalName);
    entry[QStringLiteral("translatedName")] = SprayComplexItem::tr(SprayComplexItem::canonicalName);
    items.prepend(entry);   // spraying first: it is what this build is for

    return items;
}

ComplexMissionItem *CustomPlugin::createComplexMissionItem(const QString &complexItemType,
                                                           PlanMasterController *masterController,
                                                           bool flyView,
                                                           const QString &kmlOrShpFile)
{
    if ((complexItemType == QLatin1String(SprayComplexItem::canonicalName))
        || (complexItemType == QLatin1String(SprayComplexItem::jsonComplexItemTypeValue))) {
        return new SprayComplexItem(masterController, flyView, kmlOrShpFile);
    }
    return QGCCorePlugin::createComplexMissionItem(complexItemType, masterController, flyView, kmlOrShpFile);
}

QList<PlanCreator *> CustomPlugin::planCreators(PlanMasterController *planMasterController)
{
    QList<PlanCreator *> creators = QGCCorePlugin::planCreators(planMasterController);
    creators.prepend(new SprayPlanCreator(planMasterController));
    return creators;
}

/*===========================================================================*/

QUrl CustomOverrideInterceptor::intercept(const QUrl &url, QQmlAbstractUrlInterceptor::DataType type)
{
    switch (type) {
    case QQmlAbstractUrlInterceptor::QmlFile:
    case QQmlAbstractUrlInterceptor::UrlString:
        if (url.scheme() == QStringLiteral("qrc")) {
            const QString overrideRes = QStringLiteral(":/Custom%1").arg(url.path());
            if (QFile::exists(overrideRes)) {
                QUrl result;
                result.setScheme(QStringLiteral("qrc"));
                result.setPath(QLatin1Char('/') + overrideRes.mid(2));
                return result;
            }
        }
        break;
    default:
        break;
    }
    return url;
}
