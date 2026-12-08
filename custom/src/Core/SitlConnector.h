#pragma once

#include <QtCore/QObject>
#include <QtCore/QString>

class LinkConfiguration;

/// \brief Ready-made links for ArduPilot SITL / test benches ("SITL TCP" and "SITL UDP").
///
/// ArduPilot SITL: without MAVProxy it listens on TCP 5760 (5762/5763 for extra GCS);
/// with MAVProxy (sim_vehicle.py) it sends UDP to 14550 (auto-connect) and 14551.
/// Exposed to QML as QGroundControl.corePlugin.sitl.
class SitlConnector : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString sitlHost    READ sitlHost    NOTIFY sitlChanged)
    Q_PROPERTY(int     sitlTcpPort READ sitlTcpPort NOTIFY sitlChanged)
    Q_PROPERTY(int     sitlUdpPort READ sitlUdpPort NOTIFY sitlChanged)

public:
    explicit SitlConnector(QObject *parent = nullptr);

    QString sitlHost() const    { return _sitlHost; }
    int     sitlTcpPort() const { return _sitlTcpPort; }
    int     sitlUdpPort() const { return _sitlUdpPort; }

    /// Connects (creating/updating the "SITL TCP" link) to host:port. Returns false on bad input.
    Q_INVOKABLE bool connectSitlTcp(const QString &host, int port);
    /// Listens on a UDP port (creating/updating the "SITL UDP" link). Returns false on bad input.
    Q_INVOKABLE bool connectSitlUdp(int localPort);

    static constexpr const char *kSitlTcpLinkName = "SITL TCP";
    static constexpr const char *kSitlUdpLinkName = "SITL UDP";

signals:
    void sitlChanged();

private slots:
    void _ensureSitlLinks();

private:
    static LinkConfiguration *_findLinkConfig(const QString &name);
    void _saveSitlSettings();

    QString _sitlHost    = QStringLiteral("127.0.0.1");
    int     _sitlTcpPort = 5760;
    int     _sitlUdpPort = 14551;
};
