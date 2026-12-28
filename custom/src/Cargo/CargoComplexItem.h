#pragma once

#include <limits>

#include <QtCore/QMap>

#include "CargoPlanner.h"
#include "ComplexMissionItem.h"
#include "FactMetaData.h"
#include "MissionItem.h"
#include "SettingsFact.h"

class PlanMasterController;

/// \brief "Antar barang": fly to a drop point and deliver the payload.
///
/// Methods (see CargoPlanner.h for the exact command sequences):
///  - land & release : NAV_PAYLOAD_PLACE (gripper releases on touchdown)
///  - winch          : hover, DO_WINCH lower, DO_GRIPPER release, DO_WINCH wind back
///  - air drop       : hover low, DO_GRIPPER release
/// On VTOL vehicles the item can add DO_VTOL_TRANSITION to hover for the drop and back
/// to forward flight afterwards.
class CargoComplexItem : public ComplexMissionItem
{
    Q_OBJECT

public:
    CargoComplexItem(PlanMasterController *masterController, bool flyView);
    ~CargoComplexItem() override;

    Q_PROPERTY(Fact *cruiseAlt       READ cruiseAlt       CONSTANT)
    Q_PROPERTY(Fact *cruiseSpeed     READ cruiseSpeed     CONSTANT)
    Q_PROPERTY(Fact *method          READ method          CONSTANT)
    Q_PROPERTY(Fact *hoverAlt        READ hoverAlt        CONSTANT)
    Q_PROPERTY(Fact *winchLength     READ winchLength     CONSTANT)
    Q_PROPERTY(Fact *winchRate       READ winchRate       CONSTANT)
    Q_PROPERTY(Fact *releaseWait     READ releaseWait     CONSTANT)
    Q_PROPERTY(Fact *placeMaxDescent READ placeMaxDescent CONSTANT)
    Q_PROPERTY(Fact *vtolHover       READ vtolHover       CONSTANT)

    Q_PROPERTY(bool    isVtol           READ isVtol           CONSTANT)
    Q_PROPERTY(QString planError        READ planError        NOTIFY planChanged)
    Q_PROPERTY(QString planWarning      READ planWarning      NOTIFY planChanged)
    Q_PROPERTY(double  hoverTimeSec     READ hoverTimeSec     NOTIFY planChanged)
    Q_PROPERTY(int     missionItemCount READ missionItemCount NOTIFY planChanged)
    Q_PROPERTY(QString summaryText      READ summaryText      NOTIFY planChanged)

    Fact *cruiseAlt()       { return &_cruiseAltFact; }
    Fact *cruiseSpeed()     { return &_cruiseSpeedFact; }
    Fact *method()          { return &_methodFact; }
    Fact *hoverAlt()        { return &_hoverAltFact; }
    Fact *winchLength()     { return &_winchLengthFact; }
    Fact *winchRate()       { return &_winchRateFact; }
    Fact *releaseWait()     { return &_releaseWaitFact; }
    Fact *placeMaxDescent() { return &_placeMaxDescentFact; }
    Fact *vtolHover()       { return &_vtolHoverFact; }

    bool    isVtol() const;
    QString planError() const;
    QString planWarning() const;
    double  hoverTimeSec() const;
    int     missionItemCount() const;
    QString summaryText() const;

    static constexpr const char *canonicalName            = "Antar barang";
    static constexpr const char *jsonComplexItemTypeValue = "cargoDelivery";
    static constexpr const char *settingsGroup            = "CargoDelivery";

    // ComplexMissionItem overrides
    QString        patternName       () const final { return tr(canonicalName); }
    double         complexDistance   () const final { return 0.0; }
    double         minAMSLAltitude   () const final;
    double         maxAMSLAltitude   () const final { return amslEntryAlt(); }
    int            lastSequenceNumber() const final;
    bool           load              (const QJsonObject &complexObject, int sequenceNumber, QString &errorString) final;
    double         greatestDistanceTo(const QGeoCoordinate &other) const final;
    QString        mapVisualQML      () const final { return QStringLiteral("qrc:/qml/Iteragri/Cargo/CargoMapVisual.qml"); }

    // VisualMissionItem overrides
    bool              dirty                    () const final { return _dirty; }
    bool              isSimpleItem             () const final { return false; }
    bool              isStandaloneCoordinate   () const final { return false; }
    bool              specifiesCoordinate      () const final { return _dropCoordinate.isValid(); }
    bool              specifiesAltitudeOnly    () const final { return false; }
    QString           commandDescription       () const final { return tr("Antar barang ke titik tujuan"); }
    QString           commandName              () const final { return tr("Antar barang"); }
    QString           abbreviation             () const final { return QStringLiteral("C"); }
    QGeoCoordinate    coordinate               () const final { return _dropCoordinate; }
    QGeoCoordinate    entryCoordinate          () const final { return _dropCoordinate; }
    QGeoCoordinate    exitCoordinate           () const final { return _dropCoordinate; }
    bool              exitCoordinateSameAsEntry() const final { return true; }
    double            editableAlt              () const final { return _cruiseAltFact.rawValue().toDouble(); }
    double            amslEntryAlt             () const final;
    double            amslExitAlt              () const final { return amslEntryAlt(); }
    int               sequenceNumber           () const final { return _sequenceNumber; }
    double            specifiedFlightSpeed     () final;
    double            specifiedGimbalYaw       () final { return std::numeric_limits<double>::quiet_NaN(); }
    double            specifiedGimbalPitch     () final { return std::numeric_limits<double>::quiet_NaN(); }
    void              appendMissionItems       (QList<MissionItem *> &items, QObject *missionItemParent) final;
    void              setMissionFlightStatus   (MissionFlightStatus_t &missionFlightStatus) final;
    void              applyNewAltitude         (double newAltitude) final;
    double            additionalTimeDelay      () const final { return hoverTimeSec(); }
    ReadyForSaveState readyForSaveState        () const final;
    void              setDirty                 (bool dirty) final;
    void              setCoordinate            (const QGeoCoordinate &coord) final;
    void              setSequenceNumber        (int sequenceNumber) final;
    void              save                     (QJsonArray &missionItems) final;

signals:
    void planChanged();

private slots:
    void _setDirty();
    void _paramsChanged();

private:
    cargo::Params _params() const;
    double        _homeAlt() const;

    int                           _sequenceNumber = 0;
    QGeoCoordinate                _dropCoordinate;
    QMap<QString, FactMetaData *> _metaDataMap;
    SettingsFact                  _cruiseAltFact;
    SettingsFact                  _cruiseSpeedFact;
    SettingsFact                  _methodFact;
    SettingsFact                  _hoverAltFact;
    SettingsFact                  _winchLengthFact;
    SettingsFact                  _winchRateFact;
    SettingsFact                  _releaseWaitFact;
    SettingsFact                  _placeMaxDescentFact;
    SettingsFact                  _vtolHoverFact;

    static constexpr const char *_jsonCruiseAltKey       = "cruiseAlt";
    static constexpr const char *_jsonCruiseSpeedKey     = "cruiseSpeed";
    static constexpr const char *_jsonMethodKey          = "method";
    static constexpr const char *_jsonHoverAltKey        = "hoverAlt";
    static constexpr const char *_jsonWinchLengthKey     = "winchLength";
    static constexpr const char *_jsonWinchRateKey       = "winchRate";
    static constexpr const char *_jsonReleaseWaitKey     = "releaseWait";
    static constexpr const char *_jsonPlaceMaxDescentKey = "placeMaxDescent";
    static constexpr const char *_jsonVtolHoverKey       = "vtolHover";
    static constexpr const char *_jsonDropPointKey       = "dropPoint";
};
