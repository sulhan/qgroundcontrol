#pragma once

#include <QtCore/QHash>
#include <QtCore/QObject>

#include "MAVLinkLib.h"
#include "QmlObjectListModel.h"

class AgriVehicleStatus;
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

    /// Called from CustomPlugin::mavlinkMessage for every message of every vehicle.
    void handleMavlinkMessage(Vehicle *vehicle, const mavlink_message_t &message);

signals:
    void activeStatusChanged();
    void readyCountChanged();

private slots:
    void _vehicleAdded(Vehicle *vehicle);
    void _vehicleRemoved(Vehicle *vehicle);

private:
    AgriVehicleStatus *_status(Vehicle *vehicle) const { return _byVehicle.value(vehicle, nullptr); }

    QmlObjectListModel                     *_statuses = nullptr;
    QHash<Vehicle *, AgriVehicleStatus *>   _byVehicle;
};
