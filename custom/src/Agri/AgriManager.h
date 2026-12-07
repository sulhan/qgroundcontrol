#pragma once

#include <QtCore/QHash>
#include <QtCore/QObject>

#include "MAVLinkLib.h"
#include "QmlObjectListModel.h"

class AgriVehicleStatus;
class LinkConfiguration;
class Vehicle;

/// \brief Keeps one AgriVehicleStatus per connected vehicle and routes agri telemetry.
///
/// Exposed to QML as the singleton `AgriManager` (import Agri 1.0).
class AgriManager : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QmlObjectListModel *statuses     READ statuses     CONSTANT)
    Q_PROPERTY(QObject            *activeStatus READ activeStatus NOTIFY activeStatusChanged)
    Q_PROPERTY(int                 readyCount   READ readyCount   NOTIFY readyCountChanged)
    Q_PROPERTY(QString             sitlHost     READ sitlHost     NOTIFY sitlChanged)
    Q_PROPERTY(int                 sitlTcpPort  READ sitlTcpPort  NOTIFY sitlChanged)
    Q_PROPERTY(int                 sitlUdpPort  READ sitlUdpPort  NOTIFY sitlChanged)

public:
    explicit AgriManager(QObject *parent = nullptr);
    ~AgriManager() override;

    QmlObjectListModel *statuses() const { return _statuses; }
    QObject *activeStatus() const;
    int readyCount() const;

    /// Status object for a vehicle (nullptr if unknown). Typed QObject* for QML.
    Q_INVOKABLE QObject *statusFor(QObject *vehicle) const;

    /// Sends RESUME to every vehicle in state Ready. Returns how many were commanded.
    Q_INVOKABLE int resumeAllReady();

    /// Sends PAUSE to every vehicle with agri telemetry.
    Q_INVOKABLE int pauseAll();

    // ---- SITL / test connections ------------------------------------------------
    // ArduPilot SITL: without MAVProxy it listens on TCP 5760 (5762/5763 for extra GCS);
    // with MAVProxy (sim_vehicle.py) it sends UDP to 14550 (auto-connect) and 14551.
    QString sitlHost() const    { return _sitlHost; }
    int     sitlTcpPort() const { return _sitlTcpPort; }
    int     sitlUdpPort() const { return _sitlUdpPort; }

    /// Connects (creating/updating the "SITL TCP" link) to host:port. Returns false on bad input.
    Q_INVOKABLE bool connectSitlTcp(const QString &host, int port);
    /// Listens on a UDP port (creating/updating the "SITL UDP" link). Returns false on bad input.
    Q_INVOKABLE bool connectSitlUdp(int localPort);

    static constexpr const char *kSitlTcpLinkName = "SITL TCP";
    static constexpr const char *kSitlUdpLinkName = "SITL UDP";

    /// Called from CustomPlugin::mavlinkMessage for every message of every vehicle.
    void handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message);

signals:
    void activeStatusChanged();
    void readyCountChanged();
    void sitlChanged();

private slots:
    void _vehicleAdded(Vehicle *vehicle);
    void _vehicleRemoved(Vehicle *vehicle);
    void _ensureSitlLinks();

private:
    AgriVehicleStatus *_status(Vehicle *vehicle) const { return _byVehicle.value(vehicle, nullptr); }

    static LinkConfiguration *_findLinkConfig(const QString &name);
    void _saveSitlSettings();

    QmlObjectListModel                     *_statuses = nullptr;
    QHash<Vehicle *, AgriVehicleStatus *>   _byVehicle;
    QString                                 _sitlHost    = QStringLiteral("127.0.0.1");
    int                                     _sitlTcpPort = 5760;
    int                                     _sitlUdpPort = 14551;
};
