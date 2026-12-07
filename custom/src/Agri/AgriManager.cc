#include "AgriManager.h"

#include "AgriVehicleStatus.h"
#include "LinkConfiguration.h"
#include "LinkManager.h"
#include "MultiVehicleManager.h"
#include "QmlObjectListModel.h"
#include "TCPLink.h"
#include "UDPLink.h"
#include "Vehicle.h"

#include <QtCore/QByteArray>
#include <QtCore/QSettings>
#include <QtCore/QTimer>

namespace {
constexpr const char *kSettingsGroup   = "IteragriSitl";
constexpr const char *kSettingsHost    = "host";
constexpr const char *kSettingsTcpPort = "tcpPort";
constexpr const char *kSettingsUdpPort = "udpPort";
}

AgriManager::AgriManager(QObject *parent)
    : QObject(parent)
    , _statuses(new QmlObjectListModel(this))
{
    MultiVehicleManager *const mvm = MultiVehicleManager::instance();
    (void) connect(mvm, &MultiVehicleManager::vehicleAdded,         this, &AgriManager::_vehicleAdded);
    (void) connect(mvm, &MultiVehicleManager::vehicleRemoved,       this, &AgriManager::_vehicleRemoved);
    (void) connect(mvm, &MultiVehicleManager::activeVehicleChanged, this, &AgriManager::activeStatusChanged);

    // Vehicles that connected before we were created
    QmlObjectListModel *const vehicles = mvm->vehicles();
    for (int i = 0; i < vehicles->count(); ++i) {
        _vehicleAdded(vehicles->value<Vehicle *>(i));
    }

    QSettings settings;
    settings.beginGroup(QLatin1String(kSettingsGroup));
    _sitlHost    = settings.value(QLatin1String(kSettingsHost), _sitlHost).toString();
    _sitlTcpPort = settings.value(QLatin1String(kSettingsTcpPort), _sitlTcpPort).toInt();
    _sitlUdpPort = settings.value(QLatin1String(kSettingsUdpPort), _sitlUdpPort).toInt();
    settings.endGroup();

    // Saved link configurations are loaded later during app boot; add ours afterwards.
    QTimer::singleShot(0, this, &AgriManager::_ensureSitlLinks);
}

AgriManager::~AgriManager()
{
    // Status objects are children of this manager and are deleted with it.
    _statuses->clear();
}

QObject *AgriManager::activeStatus() const
{
    return _status(MultiVehicleManager::instance()->activeVehicle());
}

int AgriManager::readyCount() const
{
    int count = 0;
    for (AgriVehicleStatus *status : _byVehicle) {
        if (status->canResume()) {
            ++count;
        }
    }
    return count;
}

QObject *AgriManager::statusFor(QObject *vehicle) const
{
    return _status(qobject_cast<Vehicle *>(vehicle));
}

int AgriManager::resumeAllReady()
{
    int count = 0;
    for (AgriVehicleStatus *status : _byVehicle) {
        if (status->canResume()) {
            status->resume();
            ++count;
        }
    }
    return count;
}

int AgriManager::pauseAll()
{
    int count = 0;
    for (AgriVehicleStatus *status : _byVehicle) {
        if (status->telemetryAvailable()) {
            status->pause();
            ++count;
        }
    }
    return count;
}

void AgriManager::handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message)
{
    if (message.msgid != MAVLINK_MSG_ID_NAMED_VALUE_FLOAT) {
        return;
    }
    // Only accept agri telemetry from the autopilot component of this vehicle
    if (!vehicle || (message.compid != vehicle->defaultComponentId())) {
        return;
    }
    AgriVehicleStatus *const status = _status(vehicle);
    if (!status) {
        return;
    }

    mavlink_named_value_float_t nv{};
    mavlink_msg_named_value_float_decode(&message, &nv);
    const qsizetype len = qstrnlen(nv.name, MAVLINK_MSG_NAMED_VALUE_FLOAT_FIELD_NAME_LEN);
    const QString name = QString::fromLatin1(nv.name, len);
    if (!name.startsWith(QLatin1String("AG_"))) {
        return;
    }
    status->handleNamedValue(name, nv.value);
}

void AgriManager::_vehicleAdded(Vehicle *vehicle)
{
    if (!vehicle || _byVehicle.contains(vehicle)) {
        return;
    }
    AgriVehicleStatus *const status = new AgriVehicleStatus(vehicle, this);
    (void) connect(status, &AgriVehicleStatus::stateChanged, this, &AgriManager::readyCountChanged);
    _byVehicle.insert(vehicle, status);
    _statuses->append(status);
    emit activeStatusChanged();
    emit readyCountChanged();
}

void AgriManager::_vehicleRemoved(Vehicle *vehicle)
{
    AgriVehicleStatus *const status = _byVehicle.take(vehicle);
    if (!status) {
        return;
    }
    (void) _statuses->removeOne(status);
    status->deleteLater();
    emit activeStatusChanged();
    emit readyCountChanged();
}

/*===========================================================================*/
// SITL / test connections

LinkConfiguration *AgriManager::_findLinkConfig(const QString &name)
{
    QmlObjectListModel *const configs =
        qobject_cast<QmlObjectListModel *>(LinkManager::instance()->property("linkConfigurations").value<QObject *>());
    if (!configs) {
        return nullptr;
    }
    for (int i = 0; i < configs->count(); ++i) {
        LinkConfiguration *const config = configs->value<LinkConfiguration *>(i);
        if (config && (config->name() == name)) {
            return config;
        }
    }
    return nullptr;
}

void AgriManager::_ensureSitlLinks()
{
    LinkManager *const linkManager = LinkManager::instance();
    bool added = false;

    if (!_findLinkConfig(QLatin1String(kSitlTcpLinkName))) {
        TCPConfiguration *const tcp = new TCPConfiguration(QLatin1String(kSitlTcpLinkName));
        tcp->setHost(_sitlHost);
        tcp->setPort(static_cast<quint16>(_sitlTcpPort));
        (void) linkManager->addConfiguration(tcp);
        added = true;
    }
    if (!_findLinkConfig(QLatin1String(kSitlUdpLinkName))) {
        UDPConfiguration *const udp = new UDPConfiguration(QLatin1String(kSitlUdpLinkName));
        udp->setLocalPort(static_cast<quint16>(_sitlUdpPort));
        (void) linkManager->addConfiguration(udp);
        added = true;
    }
    if (added) {
        linkManager->saveLinkConfigurationList();
    }
}

void AgriManager::_saveSitlSettings()
{
    QSettings settings;
    settings.beginGroup(QLatin1String(kSettingsGroup));
    settings.setValue(QLatin1String(kSettingsHost), _sitlHost);
    settings.setValue(QLatin1String(kSettingsTcpPort), _sitlTcpPort);
    settings.setValue(QLatin1String(kSettingsUdpPort), _sitlUdpPort);
    settings.endGroup();
    emit sitlChanged();
}

bool AgriManager::connectSitlTcp(const QString &host, int port)
{
    const QString cleanHost = host.trimmed();
    if (cleanHost.isEmpty() || (port < 1) || (port > 65535)) {
        return false;
    }
    _sitlHost = cleanHost;
    _sitlTcpPort = port;
    _saveSitlSettings();

    _ensureSitlLinks();
    TCPConfiguration *const tcp = qobject_cast<TCPConfiguration *>(_findLinkConfig(QLatin1String(kSitlTcpLinkName)));
    if (!tcp) {
        return false;
    }
    if (tcp->link()) {
        return true;   // already connected
    }
    tcp->setHost(_sitlHost);
    tcp->setPort(static_cast<quint16>(_sitlTcpPort));
    LinkManager::instance()->saveLinkConfigurationList();
    LinkManager::instance()->createConnectedLink(tcp);
    return true;
}

bool AgriManager::connectSitlUdp(int localPort)
{
    if ((localPort < 1) || (localPort > 65535)) {
        return false;
    }
    _sitlUdpPort = localPort;
    _saveSitlSettings();

    _ensureSitlLinks();
    UDPConfiguration *const udp = qobject_cast<UDPConfiguration *>(_findLinkConfig(QLatin1String(kSitlUdpLinkName)));
    if (!udp) {
        return false;
    }
    if (udp->link()) {
        return true;   // already listening
    }
    udp->setLocalPort(static_cast<quint16>(_sitlUdpPort));
    LinkManager::instance()->saveLinkConfigurationList();
    LinkManager::instance()->createConnectedLink(udp);
    return true;
}
