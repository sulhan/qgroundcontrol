#include "SitlConnector.h"

#include "LinkConfiguration.h"
#include "LinkManager.h"
#include "QmlObjectListModel.h"
#include "TCPLink.h"
#include "UDPLink.h"

#include <QtCore/QSettings>
#include <QtCore/QTimer>

namespace {
constexpr const char *kSettingsGroup   = "IteragriSitl";
constexpr const char *kSettingsHost    = "host";
constexpr const char *kSettingsTcpPort = "tcpPort";
constexpr const char *kSettingsUdpPort = "udpPort";
}

SitlConnector::SitlConnector(QObject *parent)
    : QObject(parent)
{
    QSettings settings;
    settings.beginGroup(QLatin1String(kSettingsGroup));
    _sitlHost    = settings.value(QLatin1String(kSettingsHost), _sitlHost).toString();
    _sitlTcpPort = settings.value(QLatin1String(kSettingsTcpPort), _sitlTcpPort).toInt();
    _sitlUdpPort = settings.value(QLatin1String(kSettingsUdpPort), _sitlUdpPort).toInt();
    settings.endGroup();

    // Saved link configurations are loaded later during app boot; add ours afterwards.
    QTimer::singleShot(0, this, &SitlConnector::_ensureSitlLinks);
}

/*===========================================================================*/
// SITL / test connections

LinkConfiguration *SitlConnector::_findLinkConfig(const QString &name)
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

void SitlConnector::_ensureSitlLinks()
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

void SitlConnector::_saveSitlSettings()
{
    QSettings settings;
    settings.beginGroup(QLatin1String(kSettingsGroup));
    settings.setValue(QLatin1String(kSettingsHost), _sitlHost);
    settings.setValue(QLatin1String(kSettingsTcpPort), _sitlTcpPort);
    settings.setValue(QLatin1String(kSettingsUdpPort), _sitlUdpPort);
    settings.endGroup();
    emit sitlChanged();
}

bool SitlConnector::connectSitlTcp(const QString &host, int port)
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

bool SitlConnector::connectSitlUdp(int localPort)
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
