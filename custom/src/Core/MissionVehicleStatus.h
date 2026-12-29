#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QTimer>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>

#include "MAVLinkLib.h"

class Vehicle;

/// \brief Mission-profile status of one vehicle (base class for agri, cargo, ...).
///
/// The Fly view is profile-agnostic: it only reads the properties below.
///  - stateText / stateKind : status pill in the toolbar and fleet cards
///  - cells                 : values in the bottom telemetry strip and fleet cards
///  - actions               : profile buttons (big action button, tool strip, settings drawer)
/// A new mission type (window cleaning, survey, ...) derives from this class and
/// fills those properties; no QML change is needed for the common parts.
class MissionVehicleStatus : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QObject      *vehicle            READ vehicleObject      CONSTANT)
    Q_PROPERTY(int           vehicleId          READ vehicleId          CONSTANT)
    Q_PROPERTY(QString       moduleId           READ moduleId           CONSTANT)
    Q_PROPERTY(bool          telemetryAvailable READ telemetryAvailable NOTIFY telemetryAvailableChanged)
    Q_PROPERTY(QString       stateText          READ stateText          NOTIFY statusChanged)
    Q_PROPERTY(int           stateKind          READ stateKind          NOTIFY statusChanged)
    Q_PROPERTY(bool          needsAttention     READ needsAttention     NOTIFY statusChanged)
    Q_PROPERTY(double        progress           READ progress           NOTIFY statusChanged)   ///< 0..1, < 0 = unknown
    Q_PROPERTY(QString       progressText       READ progressText       NOTIFY statusChanged)
    Q_PROPERTY(QVariantList  cells              READ cells              NOTIFY statusChanged)
    Q_PROPERTY(QVariantList  actions            READ actions            NOTIFY statusChanged)
    Q_PROPERTY(QString       primaryActionId    READ primaryActionId    NOTIFY statusChanged)
    Q_PROPERTY(bool          missionStartAllowed READ missionStartAllowed NOTIFY statusChanged)
    Q_PROPERTY(QString       waitText           READ waitText           NOTIFY statusChanged)

public:
    /// Colour class of the status pill.
    enum StateKind {
        KindNeutral = 0,   ///< idle / no data
        KindActive  = 1,   ///< working (spraying, delivering)
        KindWarning = 2,   ///< paused, returning, needs the operator soon
        KindReady   = 3,   ///< waiting for the operator to continue
        KindFault   = 4,
        KindDone    = 5,
    };
    Q_ENUM(StateKind)

    /// How a profile action is confirmed in the UI.
    enum Confirm {
        ConfirmNone   = 0,
        ConfirmDialog = 1,   ///< Yes / Cancel dialog
        ConfirmHold   = 2,   ///< press and hold
    };
    Q_ENUM(Confirm)

    /// Severity of a telemetry cell value.
    enum Level {
        LevelNormal  = 0,
        LevelGood    = 1,
        LevelWarning = 2,
        LevelDanger  = 3,
    };
    Q_ENUM(Level)

    MissionVehicleStatus(const QString &moduleId, Vehicle *vehicle, int telemetryTimeoutMs, QObject *parent = nullptr);
    ~MissionVehicleStatus() override;

    Vehicle *vehicle() const;
    QObject *vehicleObject() const;
    int      vehicleId() const { return _vehicleId; }
    QString  moduleId() const { return _moduleId; }
    bool     telemetryAvailable() const { return _telemetryAvailable; }

    virtual QString      stateText() const = 0;
    virtual int          stateKind() const = 0;
    virtual bool         needsAttention() const { return false; }
    virtual double       progress() const { return -1.0; }
    virtual QString      progressText() const { return QString(); }
    virtual QVariantList cells() const = 0;
    virtual QVariantList actions() const { return QVariantList(); }
    /// Action shown on the big round button; empty = use the standard mission actions.
    virtual QString      primaryActionId() const { return QString(); }
    /// false while the profile holds an unfinished plan on the vehicle (refill, breakpoint,
    /// finished mission): the standard "Mulai misi" (start from the first item) is not offered,
    /// only the profile's own continuation.
    virtual bool         missionStartAllowed() const { return true; }
    /// What the big round button shows, greyed, when there is nothing to do now (e.g. waiting
    /// for the refill). Empty = nothing.
    virtual QString      waitText() const { return QString(); }
    /// A different plan was uploaded to the vehicle from the Plan view: forget whatever belonged
    /// to the old plan (agri: breakpoint and refill state, also on the FC).
    virtual void         planReplaced() {}

    /// Runs a profile action by id. Returns false if unknown or not allowed now.
    Q_INVOKABLE virtual bool triggerAction(const QString &actionId);
    /// True if the action exists and is enabled now.
    Q_INVOKABLE bool actionEnabled(const QString &actionId) const;

    /// One telemetry cell. meter: -1 = no bar, else 0..1.
    static QVariantMap makeCell(const QString &label, const QString &value, const QString &unit,
                                int level = LevelNormal, double meter = -1.0);
    /// One action. icon is a qrc path; toolStrip = also offered in the left tool strip.
    static QVariantMap makeAction(const QString &id, const QString &text, const QString &icon, bool enabled,
                                  int confirm = ConfirmNone, const QString &confirmText = QString(),
                                  bool toolStrip = false);

    /// Formats a number with a comma decimal separator (Indonesian style).
    static QString num(double value, int decimals);

signals:
    void telemetryAvailableChanged(bool available);
    void statusChanged();

protected:
    /// Call for every profile telemetry message received from the vehicle.
    void noteTelemetry();
    /// COMMAND_LONG to the autopilot component.
    void sendCommand(MAV_CMD command, float param1 = 0.0f, float param2 = 0.0f, float param3 = 0.0f,
                     float param4 = 0.0f, float param5 = 0.0f, float param6 = 0.0f, float param7 = 0.0f);

private slots:
    void _checkTimeout();

private:
    QString           _moduleId;
    QPointer<Vehicle> _vehicle;
    int               _vehicleId          = 0;
    int               _timeoutMs          = 3000;
    bool              _telemetryAvailable = false;
    QElapsedTimer     _lastRx;
    QTimer            _timeoutTimer;
};
