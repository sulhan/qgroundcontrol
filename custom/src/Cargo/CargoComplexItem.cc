#include "CargoComplexItem.h"

#include "GeoJsonHelper.h"
#include "JsonParsing.h"
#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCApplication.h"
#include "QGCLoggingCategory.h"
#include "Vehicle.h"

#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QJsonValue>

#include <cmath>

QGC_LOGGING_CATEGORY(CargoComplexItemLog, "Custom.Cargo.CargoComplexItem")

CargoComplexItem::CargoComplexItem(PlanMasterController *masterController, bool flyView)
    : ComplexMissionItem(masterController, flyView)
    , _metaDataMap(FactMetaData::createMapFromJsonFile(QStringLiteral(":/json/CargoDelivery.SettingsGroup.json"), this))
    , _cruiseAltFact      (settingsGroup, _metaDataMap[QStringLiteral("CruiseAlt")])
    , _cruiseSpeedFact    (settingsGroup, _metaDataMap[QStringLiteral("CruiseSpeed")])
    , _methodFact         (settingsGroup, _metaDataMap[QStringLiteral("Method")])
    , _hoverAltFact       (settingsGroup, _metaDataMap[QStringLiteral("HoverAlt")])
    , _winchLengthFact    (settingsGroup, _metaDataMap[QStringLiteral("WinchLength")])
    , _winchRateFact      (settingsGroup, _metaDataMap[QStringLiteral("WinchRate")])
    , _releaseWaitFact    (settingsGroup, _metaDataMap[QStringLiteral("ReleaseWait")])
    , _placeMaxDescentFact(settingsGroup, _metaDataMap[QStringLiteral("PlaceMaxDescent")])
    , _vtolHoverFact      (settingsGroup, _metaDataMap[QStringLiteral("VtolHover")])
{
    _editorQml = QStringLiteral("qrc:/qml/Iteragri/Cargo/CargoEditor.qml");

    const QList<Fact *> facts = {
        &_cruiseAltFact, &_cruiseSpeedFact, &_methodFact, &_hoverAltFact, &_winchLengthFact,
        &_winchRateFact, &_releaseWaitFact, &_placeMaxDescentFact, &_vtolHoverFact,
    };
    for (Fact *fact : facts) {
        (void) connect(fact, &Fact::valueChanged, this, &CargoComplexItem::_setDirty);
        (void) connect(fact, &Fact::valueChanged, this, &CargoComplexItem::_paramsChanged);
    }
    (void) connect(&_cruiseAltFact, &Fact::valueChanged, this, [this]() {
        emit amslEntryAltChanged(amslEntryAlt());
        emit amslExitAltChanged(amslExitAlt());
        emit minAMSLAltitudeChanged();
        emit maxAMSLAltitudeChanged();
    });
    (void) connect(&_hoverAltFact, &Fact::valueChanged, this, &CargoComplexItem::minAMSLAltitudeChanged);
    (void) connect(&_cruiseSpeedFact, &Fact::valueChanged, this, &CargoComplexItem::specifiedFlightSpeedChanged);

    if (_missionController) {
        (void) connect(_missionController, &MissionController::plannedHomePositionChanged, this, [this]() {
            emit amslEntryAltChanged(amslEntryAlt());
            emit amslExitAltChanged(amslExitAlt());
            emit minAMSLAltitudeChanged();
            emit maxAMSLAltitudeChanged();
        });
    }

    setDirty(false);
}

CargoComplexItem::~CargoComplexItem() = default;

/*---------------------------------------------------------------------------*/

bool CargoComplexItem::isVtol() const
{
    return _controllerVehicle && _controllerVehicle->vtol();
}

cargo::Params CargoComplexItem::_params() const
{
    cargo::Params p;
    p.cruiseAlt       = _cruiseAltFact.rawValue().toDouble();
    p.cruiseSpeed     = _cruiseSpeedFact.rawValue().toDouble();
    p.speedIsAirspeed = _controllerVehicle && (_controllerVehicle->vtol() || _controllerVehicle->fixedWing());
    const int method  = _methodFact.rawValue().toInt();
    p.method          = (method == 0) ? cargo::Method::LandRelease : ((method == 2) ? cargo::Method::AirDrop : cargo::Method::Winch);
    p.hoverAlt        = _hoverAltFact.rawValue().toDouble();
    p.winchLength     = _winchLengthFact.rawValue().toDouble();
    p.winchRate       = _winchRateFact.rawValue().toDouble();
    p.releaseWait     = _releaseWaitFact.rawValue().toDouble();
    p.placeMaxDescent = _placeMaxDescentFact.rawValue().toDouble();
    p.vtolHover       = isVtol() && _vtolHoverFact.rawValue().toBool();
    return p;
}

QString CargoComplexItem::planError() const
{
    if (!_dropCoordinate.isValid()) {
        return tr("Titik antar belum ditentukan.");
    }
    return QString::fromStdString(cargo::validate(_params()));
}

QString CargoComplexItem::planWarning() const
{
    return QString::fromStdString(cargo::warning(_params()));
}

double CargoComplexItem::hoverTimeSec() const
{
    return cargo::hoverTimeS(_params());
}

int CargoComplexItem::missionItemCount() const
{
    return static_cast<int>(cargo::buildDelivery(_params()).size());
}

QString CargoComplexItem::summaryText() const
{
    const cargo::Params p = _params();
    switch (p.method) {
    case cargo::Method::LandRelease:
        return tr("Turun sampai menyentuh tanah (maks %1 m), lepas, naik lagi").arg(p.placeMaxDescent, 0, 'f', 0);
    case cargo::Method::Winch:
        return tr("Hover %1 m, ulur tali %2 m, lepas, gulung").arg(p.hoverAlt, 0, 'f', 1).arg(p.winchLength, 0, 'f', 1);
    case cargo::Method::AirDrop:
        return tr("Hover %1 m lalu lepas gripper").arg(p.hoverAlt, 0, 'f', 1);
    }
    return QString();
}

double CargoComplexItem::_homeAlt() const
{
    if (_missionController) {
        const double alt = _missionController->plannedHomePosition().altitude();
        if (!std::isnan(alt)) {
            return alt;
        }
    }
    return 0.0;
}

double CargoComplexItem::amslEntryAlt() const
{
    return _cruiseAltFact.rawValue().toDouble() + _homeAlt();
}

double CargoComplexItem::minAMSLAltitude() const
{
    const cargo::Params p = _params();
    const double low = (p.method == cargo::Method::LandRelease) ? 0.0 : qMin(p.hoverAlt, p.cruiseAlt);
    return low + _homeAlt();
}

double CargoComplexItem::specifiedFlightSpeed()
{
    const double speed = _cruiseSpeedFact.rawValue().toDouble();
    return (speed > 0.0) ? speed : std::numeric_limits<double>::quiet_NaN();
}

/*---------------------------------------------------------------------------*/
// Dirty / changes

void CargoComplexItem::setDirty(bool dirty)
{
    if (_dirty != dirty) {
        _dirty = dirty;
        emit dirtyChanged(_dirty);
    }
}

void CargoComplexItem::_setDirty()
{
    setDirty(true);
}

void CargoComplexItem::_paramsChanged()
{
    emit planChanged();
    emit lastSequenceNumberChanged(lastSequenceNumber());
    emit readyForSaveStateChanged();
    emit additionalTimeDelayChanged();
}

int CargoComplexItem::lastSequenceNumber() const
{
    const int count = missionItemCount();
    return (count > 0) ? (_sequenceNumber + count - 1) : _sequenceNumber;
}

VisualMissionItem::ReadyForSaveState CargoComplexItem::readyForSaveState() const
{
    return planError().isEmpty() ? ReadyForSave : NotReadyForSaveData;
}

double CargoComplexItem::greatestDistanceTo(const QGeoCoordinate &other) const
{
    return _dropCoordinate.isValid() ? _dropCoordinate.distanceTo(other) : 0.0;
}

void CargoComplexItem::setSequenceNumber(int sequenceNumber)
{
    if (_sequenceNumber != sequenceNumber) {
        _sequenceNumber = sequenceNumber;
        emit sequenceNumberChanged(sequenceNumber);
        emit lastSequenceNumberChanged(lastSequenceNumber());
    }
}

void CargoComplexItem::setCoordinate(const QGeoCoordinate &coord)
{
    const QGeoCoordinate flat(coord.latitude(), coord.longitude());
    if (!flat.isValid() || (flat == _dropCoordinate)) {
        return;
    }
    const bool wasValid = _dropCoordinate.isValid();
    _dropCoordinate = flat;
    emit coordinateChanged(_dropCoordinate);
    emit entryCoordinateChanged(_dropCoordinate);
    emit exitCoordinateChanged(_dropCoordinate);
    emit greatestDistanceToChanged();
    if (!wasValid) {
        emit specifiesCoordinateChanged();
    }
    _paramsChanged();
    _setDirty();
}

void CargoComplexItem::applyNewAltitude(double newAltitude)
{
    _cruiseAltFact.setRawValue(newAltitude);
}

void CargoComplexItem::setMissionFlightStatus(MissionFlightStatus_t &missionFlightStatus)
{
    ComplexMissionItem::setMissionFlightStatus(missionFlightStatus);
}

/*---------------------------------------------------------------------------*/
// Mission items

void CargoComplexItem::appendMissionItems(QList<MissionItem *> &items, QObject *missionItemParent)
{
    constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
    const std::vector<cargo::Command> cmds = cargo::buildDelivery(_params());
    if (cmds.empty() || !_dropCoordinate.isValid()) {
        qCWarning(CargoComplexItemLog) << "no mission items:" << planError();
        return;
    }

    int seqNum = _sequenceNumber;
    const double lat = _dropCoordinate.latitude();
    const double lon = _dropCoordinate.longitude();
    const MAV_FRAME navFrame = MAV_FRAME_GLOBAL_RELATIVE_ALT;

    for (const cargo::Command &c : cmds) {
        switch (c.type) {
        case cargo::CommandType::ChangeSpeed:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_CHANGE_SPEED, MAV_FRAME_MISSION,
                                         c.p1, c.p2, -1, 0, 0, 0, 0,
                                         true, false, missionItemParent));
            break;
        case cargo::CommandType::Waypoint:
            items.append(new MissionItem(seqNum++, MAV_CMD_NAV_WAYPOINT, navFrame,
                                         0, 0, 0, kNaN, lat, lon, c.alt,
                                         true, false, missionItemParent));
            break;
        case cargo::CommandType::LoiterTime:
            items.append(new MissionItem(seqNum++, MAV_CMD_NAV_LOITER_TIME, navFrame,
                                         c.p1, 0, 0, 0, lat, lon, c.alt,
                                         true, false, missionItemParent));
            break;
        case cargo::CommandType::PayloadPlace:
            items.append(new MissionItem(seqNum++, MAV_CMD_NAV_PAYLOAD_PLACE, navFrame,
                                         c.p1, 0, 0, 0, lat, lon, c.alt,
                                         true, false, missionItemParent));
            break;
        case cargo::CommandType::Winch:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_WINCH, MAV_FRAME_MISSION,
                                         c.p1, c.p2, c.p3, c.p4, 0, 0, 0,
                                         true, false, missionItemParent));
            break;
        case cargo::CommandType::Gripper:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_GRIPPER, MAV_FRAME_MISSION,
                                         c.p1, c.p2, 0, 0, 0, 0, 0,
                                         true, false, missionItemParent));
            break;
        case cargo::CommandType::VtolTransition:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_VTOL_TRANSITION, MAV_FRAME_MISSION,
                                         c.p1, 0, 0, 0, 0, 0, 0,
                                         true, false, missionItemParent));
            break;
        }
    }
}

/*---------------------------------------------------------------------------*/
// Save / load (.plan file)

void CargoComplexItem::save(QJsonArray &missionItems)
{
    QJsonObject saveObject;
    saveObject[JsonParsing::jsonVersionKey]                = 1;
    saveObject[VisualMissionItem::jsonTypeKey]             = VisualMissionItem::jsonTypeComplexItemValue;
    saveObject[ComplexMissionItem::jsonComplexItemTypeKey] = jsonComplexItemTypeValue;
    saveObject[_jsonCruiseAltKey]       = _cruiseAltFact.rawValue().toDouble();
    saveObject[_jsonCruiseSpeedKey]     = _cruiseSpeedFact.rawValue().toDouble();
    saveObject[_jsonMethodKey]          = _methodFact.rawValue().toInt();
    saveObject[_jsonHoverAltKey]        = _hoverAltFact.rawValue().toDouble();
    saveObject[_jsonWinchLengthKey]     = _winchLengthFact.rawValue().toDouble();
    saveObject[_jsonWinchRateKey]       = _winchRateFact.rawValue().toDouble();
    saveObject[_jsonReleaseWaitKey]     = _releaseWaitFact.rawValue().toDouble();
    saveObject[_jsonPlaceMaxDescentKey] = _placeMaxDescentFact.rawValue().toDouble();
    saveObject[_jsonVtolHoverKey]       = _vtolHoverFact.rawValue().toBool();

    QJsonValue dropValue;
    GeoJsonHelper::saveGeoCoordinate(_dropCoordinate, false /* writeAltitude */, dropValue);
    saveObject[_jsonDropPointKey] = dropValue;

    missionItems.append(saveObject);
}

bool CargoComplexItem::load(const QJsonObject &complexObject, int sequenceNumber, QString &errorString)
{
    const QList<JsonParsing::KeyValidateInfo> keyInfoList = {
        { JsonParsing::jsonVersionKey,                QJsonValue::Double, true },
        { VisualMissionItem::jsonTypeKey,             QJsonValue::String, true },
        { ComplexMissionItem::jsonComplexItemTypeKey, QJsonValue::String, true },
        { _jsonCruiseAltKey,                          QJsonValue::Double, true },
        { _jsonCruiseSpeedKey,                        QJsonValue::Double, true },
        { _jsonMethodKey,                             QJsonValue::Double, true },
        { _jsonHoverAltKey,                           QJsonValue::Double, true },
        { _jsonWinchLengthKey,                        QJsonValue::Double, true },
        { _jsonWinchRateKey,                          QJsonValue::Double, true },
        { _jsonReleaseWaitKey,                        QJsonValue::Double, true },
        { _jsonPlaceMaxDescentKey,                    QJsonValue::Double, true },
        { _jsonVtolHoverKey,                          QJsonValue::Bool,   false },
        { _jsonDropPointKey,                          QJsonValue::Array,  true },
    };
    if (!JsonParsing::validateKeys(complexObject, keyInfoList, errorString)) {
        return false;
    }

    const QString itemType    = complexObject[VisualMissionItem::jsonTypeKey].toString();
    const QString complexType = complexObject[ComplexMissionItem::jsonComplexItemTypeKey].toString();
    if ((itemType != VisualMissionItem::jsonTypeComplexItemValue) || (complexType != jsonComplexItemTypeValue)) {
        errorString = tr("%1 does not support loading this complex mission item type: %2:%3")
                          .arg(qgcApp()->applicationName(), itemType, complexType);
        return false;
    }
    const int version = complexObject[JsonParsing::jsonVersionKey].toInt();
    if (version != 1) {
        errorString = tr("%1 version %2 not supported").arg(jsonComplexItemTypeValue).arg(version);
        return false;
    }

    QGeoCoordinate drop;
    if (!GeoJsonHelper::loadGeoCoordinate(complexObject[_jsonDropPointKey], false /* altitudeRequired */, drop, errorString)) {
        return false;
    }

    setSequenceNumber(sequenceNumber);
    _cruiseAltFact.setRawValue      (complexObject[_jsonCruiseAltKey].toDouble());
    _cruiseSpeedFact.setRawValue    (complexObject[_jsonCruiseSpeedKey].toDouble());
    _methodFact.setRawValue         (complexObject[_jsonMethodKey].toInt());
    _hoverAltFact.setRawValue       (complexObject[_jsonHoverAltKey].toDouble());
    _winchLengthFact.setRawValue    (complexObject[_jsonWinchLengthKey].toDouble());
    _winchRateFact.setRawValue      (complexObject[_jsonWinchRateKey].toDouble());
    _releaseWaitFact.setRawValue    (complexObject[_jsonReleaseWaitKey].toDouble());
    _placeMaxDescentFact.setRawValue(complexObject[_jsonPlaceMaxDescentKey].toDouble());
    _vtolHoverFact.setRawValue      (complexObject[_jsonVtolHoverKey].toBool(true));
    setCoordinate(drop);

    _paramsChanged();
    setDirty(false);
    return true;
}
