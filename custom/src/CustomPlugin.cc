#include "CustomPlugin.h"

#include "AgriManager.h"
#include "AppSettings.h"
#include "CargoManager.h"
#include "Fact.h"
#include "FlyViewSettings.h"
#include "MissionVehicleStatus.h"
#include "MissionModule.h"
#include "NoFlyGuard.h"
#include "PlanStore.h"
#include "ProfileManager.h"
#include "QGCLoggingCategory.h"
#include "QGCMAVLink.h"
#include "QGCPalette.h"
#include "MissionManager.h"
#include "MultiVehicleManager.h"
#include "Vehicle.h"

#include <QtCore/QApplicationStatic>
#include <cmath>
#include <QtCore/QFile>
#include <QtCore/QPointer>
#include <QtCore/QTimer>
#include <QtQml/QQmlApplicationEngine>
#include <QtQml/QQmlEngine>

QGC_LOGGING_CATEGORY(CustomLog, "Custom.CustomPlugin")

Q_APPLICATION_STATIC(CustomPlugin, _customPluginInstance);

namespace {
// Default of Settings > General > UI Scaling (a value the user already changed is kept)
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
constexpr uint kDefaultUiScalePercent = 55;   // mobile platform base font is 14 pt; 55% fits RC / tablet screens
#else
constexpr uint kDefaultUiScalePercent = 100;
#endif
}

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
    , _planStore(new PlanStore(this))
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

QObject *CustomPlugin::planStore() const
{
    return _planStore;
}

QObject *CustomPlugin::cargo() const
{
    return _cargoManager;
}

QObject *CustomPlugin::profiles() const
{
    return _profileManager;
}

QObject *CustomPlugin::noFly() const
{
    return _noFlyGuard;
}

bool CustomPlugin::gotoLocationAtAltitude(QObject *vehicleObject, const QGeoCoordinate &coordinate, double relativeAltitudeM)
{
    Vehicle *const vehicle = qobject_cast<Vehicle *>(vehicleObject);
    if (!vehicle || !vehicle->apmFirmware() || !coordinate.isValid() || !std::isfinite(relativeAltitudeM)
            || std::isnan(vehicle->altitudeRelative()->rawValue().toDouble())) {
        return false;
    }
    // As QGC's ArduPilot plugin sends it (MAV_CMD_DO_REPOSITION, CHANGE_MODE -> GUIDED), but with the
    // chosen height above home instead of the current AMSL altitude. GUIDED keeps out of the no-fly
    // zones through path planning (GUID_OPTIONS bit 6, see NoFlyGuard).
    vehicle->sendMavCommandInt(vehicle->defaultComponentId(),
                               MAV_CMD_DO_REPOSITION,
                               MAV_FRAME_GLOBAL_RELATIVE_ALT,
                               true,                                         // show error if it fails
                               -1.0f,                                        // default speed
                               static_cast<float>(MAV_DO_REPOSITION_FLAGS_CHANGE_MODE),
                               0.0f,                                         // loiter radius (planes)
                               NAN,                                          // keep the yaw behaviour
                               coordinate.latitude(),
                               coordinate.longitude(),
                               static_cast<float>(relativeAltitudeM));
    qCDebug(CustomLog) << "goto" << coordinate << "at" << relativeAltitudeM << "m above home";
    return true;
}

QObject *CustomPlugin::vehicleFact(QObject *vehicle, const QString &name) const
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (!v) {
        return nullptr;
    }
    Fact *const fact = v->getFact(name);
    if (fact) {
        // Must be set before the pointer reaches QML: an explicit owner is never overridden by
        // the implicit JavaScript ownership QML applies to objects returned from Q_INVOKABLEs.
        QQmlEngine::setObjectOwnership(fact, QQmlEngine::CppOwnership);
    }
    return fact;
}

void CustomPlugin::_createModules()
{
    if (_profileManager) {
        return;
    }
    _profileManager = new ProfileManager(this);

    // Order matters for "auto" profile detection and the Plan view pattern list.
    _agriManager = new AgriManager();
    _profileManager->addModule(_agriManager);
    _cargoManager = new CargoManager();
    _profileManager->addModule(_cargoManager);
    // New mission types (window cleaning, survey variants, ...) are added here.

    // The mission is chosen on the Home page. Agriculture is the only mission page in this
    // stage, so its profile is fixed from start-up: Plan view then lists only the spray
    // patterns plus the QGC patterns (Survey, Corridor Scan, Structure Scan).
    _profileManager->setSelectedProfile(QStringLiteral("agri"));

    // No-fly zones on a drone's fence hold in every flight mode (FC parameters, restart notice)
    _noFlyGuard = new NoFlyGuard(this);

    // A different plan uploaded from the Plan view replaces the old one on the drone, with its
    // breakpoint / refill state (the same plan sent again changes nothing)
    (void) connect(_planStore, &PlanStore::uploadFinished, this, [this](int vehicleId, bool newPlan) {
        Vehicle *const vehicle = MultiVehicleManager::instance()->getVehicleById(vehicleId);
        _refreshPlannedArea(vehicle);
        if (!newPlan || !_profileManager) {
            return;
        }
        if (MissionVehicleStatus *const st = _profileManager->statusForVehicle(vehicle)) {
            st->planReplaced();
        }
    });

    // Luas cell: sprayed / spray area of the plan the drone holds (known from the stored upload
    // while the drone still holds its items); checked again whenever the drone's mission is read
    (void) connect(MultiVehicleManager::instance(), &MultiVehicleManager::vehicleAdded, this, [this](Vehicle *vehicle) {
        if (!vehicle || !vehicle->missionManager()) {
            return;
        }
        const QPointer<Vehicle> v(vehicle);
        (void) connect(vehicle->missionManager(), &PlanManager::newMissionItemsAvailable, this, [this, v]() {
            _refreshPlannedArea(v.data());
        });
        QTimer::singleShot(0, this, [this, v]() { _refreshPlannedArea(v.data()); });
    });
}

void CustomPlugin::_refreshPlannedArea(Vehicle *vehicle)
{
    if (!vehicle || !_profileManager || !_planStore) {
        return;
    }
    if (MissionVehicleStatus *const st = _profileManager->statusForVehicle(vehicle)) {
        // only the spray status has the method (cargo etc.: nothing happens)
        const int index = st->metaObject()->indexOfMethod("setPlannedArea(double)");
        if (index >= 0) {
            (void) QMetaObject::invokeMethod(st, "setPlannedArea", Q_ARG(double, _planStore->plannedAreaHa(vehicle)));
        }
    }
}

void CustomPlugin::adjustSettingMetaData(const QString &settingsGroup, FactMetaData &metaData, bool &userVisible)
{
    QGCCorePlugin::adjustSettingMetaData(settingsGroup, metaData, userVisible);

    if (settingsGroup == AppSettings::settingsGroup) {
        // Plans created without a connected vehicle are for ArduPilot. Vehicle type stays
        // selectable (multirotor sprayer, VTOL cargo, ...), default multirotor.
        if (metaData.name() == AppSettings::offlineEditingFirmwareClassName) {
            metaData.setRawDefaultValue(QGCMAVLink::FirmwareClassArduPilot);
            userVisible = false;
        } else if (metaData.name() == AppSettings::offlineEditingVehicleClassName) {
            metaData.setRawDefaultValue(QGCMAVLink::VehicleClassMultiRotor);
        } else if (metaData.name() == AppSettings::enableMultiVehiclePanelName) {
            // The Iteragri fleet panel (left side) replaces the stock multi-vehicle panel.
            metaData.setRawDefaultValue(false);
        } else if (metaData.name() == AppSettings::uiScalePercentName) {
            // Compact UI: fonts, icons, toolbars and menus all scale from this value, leaving
            // more room for the map. Still adjustable in Settings > General > UI Scaling.
            metaData.setRawDefaultValue(kDefaultUiScalePercent);
        }
    } else if (settingsGroup == FlyViewSettings::settingsGroup) {
        if (metaData.name() == FlyViewSettings::enableAutomaticMissionPopupsName) {
            // No automatic "Start Mission" confirmation: the big round button is the only way to
            // start / resume (during a refill it offers only "Lanjut semprot")
            metaData.setRawDefaultValue(false);
            userVisible = false;
        }
    }
}

/*===========================================================================*/
// Light blue theme (default "Outdoor"/light scheme) and a matching navy dark scheme

namespace {

struct PaletteEntry {
    const char *name;
    const char *lightDisabled;
    const char *lightEnabled;
    const char *darkDisabled;
    const char *darkEnabled;
};

constexpr PaletteEntry kPalette[] = {
    // name                   light disabled light enabled  dark disabled  dark enabled
    { "window",              "#eaf6fc",     "#eaf6fc",     "#0f2a3b",     "#0f2a3b" },
    { "windowTransparent",   "#cceaf6fc",   "#cceaf6fc",   "#cc0f2a3b",   "#cc0f2a3b" },
    { "windowShadeLight",    "#9bbfd0",     "#86b2c6",     "#4f7489",     "#5e8399" },
    { "windowShade",         "#d3ecf8",     "#d3ecf8",     "#17394e",     "#17394e" },
    { "windowShadeDark",     "#bfe2f2",     "#bfe2f2",     "#0b2232",     "#0b2232" },
    { "text",                "#8aa4b4",     "#0d3b53",     "#6f8c9e",     "#ffffff" },
    { "button",              "#ffffff",     "#ffffff",     "#3b5d72",     "#23506a" },
    { "buttonBorder",        "#9bbfd0",     "#2aa5d6",     "#4f7489",     "#4ec0e0" },
    { "buttonText",          "#8aa4b4",     "#0d3b53",     "#8fa9b9",     "#ffffff" },
    { "buttonHighlight",     "#dcf0f9",     "#2aa5d6",     "#1b3f55",     "#2aa5d6" },
    { "buttonHighlightText", "#2c2c2c",     "#ffffff",     "#2c2c2c",     "#ffffff" },
    { "primaryButton",       "#9bbfd0",     "#4ec0e0",     "#4f7489",     "#4ec0e0" },
    { "primaryButtonText",   "#2c2c2c",     "#0d3b53",     "#2c2c2c",     "#0d3b53" },
    { "toolbarBackground",   "#f2eaf6fc",   "#f2eaf6fc",   "#f20f2a3b",   "#f20f2a3b" },
    { "groupBorder",         "#b3ddf0",     "#4ec0e0",     "#4f7489",     "#4f7489" },
    { "missionItemEditor",   "#9bbfd0",     "#d6effa",     "#4f7489",     "#1e4a63" },
    { "toolStripHoverColor", "#9bbfd0",     "#9fd8ee",     "#4f7489",     "#2a5d7a" },
    { "brandingBlue",        "#4ec0e0",     "#4ec0e0",     "#4ec0e0",     "#4ec0e0" },
    { "brandingPurple",      "#2e8fb8",     "#2e8fb8",     "#2e8fb8",     "#2e8fb8" },
};

} // namespace

void CustomPlugin::paletteOverride(const QString &colorName, QGCPalette::PaletteColorInfo_t &colorInfo)
{
    for (const PaletteEntry &entry : kPalette) {
        if (colorName == QLatin1String(entry.name)) {
            colorInfo[QGCPalette::Light][QGCPalette::ColorGroupDisabled] = QColor::fromString(QLatin1StringView(entry.lightDisabled));
            colorInfo[QGCPalette::Light][QGCPalette::ColorGroupEnabled]  = QColor::fromString(QLatin1StringView(entry.lightEnabled));
            colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupDisabled]  = QColor::fromString(QLatin1StringView(entry.darkDisabled));
            colorInfo[QGCPalette::Dark][QGCPalette::ColorGroupEnabled]   = QColor::fromString(QLatin1StringView(entry.darkEnabled));
            return;
        }
    }
}

QQmlApplicationEngine *CustomPlugin::createQmlApplicationEngine(QObject *parent)
{
    // Base adds "qrc:/qml" to the import path, which covers Agri.Plan and Agri.Controls.
    _qmlEngine = QGCCorePlugin::createQmlApplicationEngine(parent);

    // Created here: vehicle manager is up and QML has not been loaded yet.
    _createModules();

    _urlInterceptor = new CustomOverrideInterceptor();
    _qmlEngine->addUrlInterceptor(_urlInterceptor);

    return _qmlEngine;
}

void CustomPlugin::createRootWindow(QQmlApplicationEngine *qmlEngine)
{
    // Loaded directly (not through the URL interceptor): the shell is our own file.
    qmlEngine->load(QUrl(QStringLiteral("qrc:/qml/Iteragri/Shell/IteragriMainWindow.qml")));
}

void CustomPlugin::destroyQmlApplicationEngine(QQmlApplicationEngine *qmlEngine)
{
    if (qmlEngine && (qmlEngine == _qmlEngine)) {
        qmlEngine->removeUrlInterceptor(_urlInterceptor);
        delete _urlInterceptor;
        _urlInterceptor = nullptr;
        _qmlEngine = nullptr;
    }

    QGCCorePlugin::destroyQmlApplicationEngine(qmlEngine);
}

bool CustomPlugin::mavlinkMessage(Vehicle *vehicle, LinkInterface *link, const mavlink_message_t &message)
{
    if (_profileManager) {
        for (MissionModule *module : _profileManager->moduleList()) {
            module->handleMavlinkMessage(vehicle, message);
        }
    }
    // Never swallow messages: normal QGC processing continues.
    return QGCCorePlugin::mavlinkMessage(vehicle, link, message);
}

/*===========================================================================*/

QList<MissionModule *> CustomPlugin::_orderedModules() const
{
    const QList<MissionModule *> modules = _profileManager ? _profileManager->moduleList() : QList<MissionModule *>();
    if (_profileManager) {
        // A mission page (fixed profile) only offers its own patterns, so the spray page
        // never lists cargo items and vice versa.
        const QString selected = _profileManager->selectedProfile();
        for (MissionModule *module : modules) {
            if (module->moduleId() == selected) {
                return { module };
            }
        }
    }
    return modules;
}

QVariantList CustomPlugin::complexMissionItemNames(Vehicle *vehicle)
{
    QVariantList items;
    for (const MissionModule *module : _orderedModules()) {
        for (const QString &name : module->complexItemNames()) {
            QVariantMap entry;
            entry[QStringLiteral("canonicalName")]  = name;
            entry[QStringLiteral("translatedName")] = name;   // names are already Indonesian
            items.append(entry);
        }
    }
    // QGC patterns (Survey, Corridor Scan, Structure Scan) stay available after ours
    items.append(QGCCorePlugin::complexMissionItemNames(vehicle));
    return items;
}

ComplexMissionItem *CustomPlugin::createComplexMissionItem(const QString &complexItemType,
                                                           PlanMasterController *masterController,
                                                           bool flyView,
                                                           const QString &kmlOrShpFile)
{
    if (_profileManager) {
        for (MissionModule *module : _profileManager->moduleList()) {
            ComplexMissionItem *const item = module->createComplexItem(complexItemType, masterController, flyView, kmlOrShpFile);
            if (item) {
                return item;
            }
        }
    }
    return QGCCorePlugin::createComplexMissionItem(complexItemType, masterController, flyView, kmlOrShpFile);
}

QList<PlanCreator *> CustomPlugin::planCreators(PlanMasterController *planMasterController)
{
    // The creators of ALL mission pages: PlanMasterController builds this list once (when the Plan view
    // starts) and not again when another page is opened, so a list of only the current page would miss
    // the creators of the other pages. Each menu picks its own creator by name.
    QList<PlanCreator *> creators;
    const QList<MissionModule *> modules = _profileManager ? _profileManager->moduleList() : QList<MissionModule *>();
    for (MissionModule *module : modules) {
        creators.append(module->planCreators(planMasterController));
    }
    creators.append(QGCCorePlugin::planCreators(planMasterController));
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
