#include "TreeSprayComplexItem.h"

#include "JsonParsing.h"
#include "MissionController.h"
#include "PlanMasterController.h"
#include "QGCApplication.h"
#include "QGCGeo.h"
#include "QGCLoggingCategory.h"

#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QVariantMap>

#include <algorithm>
#include <cmath>

QGC_LOGGING_CATEGORY(TreeSprayLog, "Custom.Agri.TreeSprayComplexItem")

namespace {
constexpr int kRecalcDelayMs = 100;
}

TreeSprayComplexItem::TreeSprayComplexItem(PlanMasterController *masterController, bool flyView)
    : ComplexMissionItem(masterController, flyView)
    , _metaDataMap(FactMetaData::createMapFromJsonFile(QStringLiteral(":/json/AgriTree.SettingsGroup.json"), this))
    , _droneHeightFact (settingsGroup, _metaDataMap[QStringLiteral("DroneHeight")])
    , _defaultDoseFact (settingsGroup, _metaDataMap[QStringLiteral("DefaultDose")])
    , _hoverFlowFact   (settingsGroup, _metaDataMap[QStringLiteral("HoverFlow")])
    , _transitSpeedFact(settingsGroup, _metaDataMap[QStringLiteral("TransitSpeed")])
    , _tankCapacityFact(settingsGroup, _metaDataMap[QStringLiteral("TankCapacity")])
{
    _editorQml = QStringLiteral("qrc:/qml/Agri/Plan/TreeEditor.qml");

    _recalcTimer.setSingleShot(true);
    _recalcTimer.setInterval(kRecalcDelayMs);
    (void) connect(&_recalcTimer, &QTimer::timeout, this, &TreeSprayComplexItem::_recalcNow);

    // the default dose only applies to trees added later: no plan change
    const QList<Fact *> facts = { &_droneHeightFact, &_hoverFlowFact, &_transitSpeedFact, &_tankCapacityFact };
    for (Fact *fact : facts) {
        (void) connect(fact, &Fact::valueChanged, this, &TreeSprayComplexItem::_setDirty);
        (void) connect(fact, &Fact::valueChanged, this, &TreeSprayComplexItem::_changed);
    }
    (void) connect(&_defaultDoseFact, &Fact::valueChanged, this, &TreeSprayComplexItem::_setDirty);
    (void) connect(&_transitSpeedFact, &Fact::valueChanged, this, &TreeSprayComplexItem::specifiedFlightSpeedChanged);
    if (_missionController) {
        (void) connect(_missionController, &MissionController::plannedHomePositionChanged, this, &TreeSprayComplexItem::_changed);
    }
    setDirty(false);
}

/*---------------------------------------------------------------------------*/
// Dirty / recalculation

void TreeSprayComplexItem::setDirty(bool dirty)
{
    if (_dirty != dirty) {
        _dirty = dirty;
        emit dirtyChanged(_dirty);
    }
}

void TreeSprayComplexItem::_setDirty()
{
    setDirty(true);
}

void TreeSprayComplexItem::_changed()
{
    _planStale = true;
    ++_revision;
    emit treesChanged();
    _recalcTimer.start();
}

void TreeSprayComplexItem::_recalcNow()
{
    _recalcTimer.stop();
    _computePlan();
    ++_revision;
    emit planChanged();
    emit treesChanged();
    emit complexDistanceChanged();
    emit greatestDistanceToChanged();
    emit coordinateChanged(coordinate());
    emit exitCoordinateChanged(exitCoordinate());
    emit specifiesCoordinateChanged();
    emit lastSequenceNumberChanged(lastSequenceNumber());
    emit readyForSaveStateChanged();
    emit amslEntryAltChanged(amslEntryAlt());
    emit amslExitAltChanged(amslExitAlt());
    emit minAMSLAltitudeChanged();
    emit maxAMSLAltitudeChanged();
    emit additionalTimeDelayChanged();
}

void TreeSprayComplexItem::_ensurePlan() const
{
    if (_planStale) {
        _computePlan();
    }
}

QGeoCoordinate TreeSprayComplexItem::_home() const
{
    if (_missionController) {
        const QGeoCoordinate home = _missionController->plannedHomePosition();
        if (home.isValid()) {
            return home;
        }
    }
    return QGeoCoordinate();
}

double TreeSprayComplexItem::_homeAmsl() const
{
    const QGeoCoordinate home = _home();
    return (home.isValid() && !std::isnan(home.altitude())) ? home.altitude() : 0.0;
}

agri::Vec2 TreeSprayComplexItem::_toLocal(const QGeoCoordinate &coord) const
{
    const QGeoCoordinate origin = _trees.isEmpty() ? coord : _trees.first().coord;
    double north = 0.0, east = 0.0, down = 0.0;
    QGCGeo::convertGeoToNed(QGeoCoordinate(coord.latitude(), coord.longitude()),
                            QGeoCoordinate(origin.latitude(), origin.longitude()), north, east, down);
    return { east, north };
}

void TreeSprayComplexItem::_computePlan() const
{
    _planStale = false;
    std::vector<agri::Tree> trees;
    for (const TreeEntry &t : _trees) {
        trees.push_back({ _toLocal(t.coord), _flightAltOf(t), t.dose });
    }
    agri::TreeParams prm;
    prm.hoverFlowLpm = _hoverFlowFact.rawValue().toDouble();
    prm.speed        = _transitSpeedFact.rawValue().toDouble();
    prm.tankLiters   = _tankCapacityFact.rawValue().toDouble();
    const QGeoCoordinate home = _home();
    if (home.isValid() && !_trees.isEmpty()) {
        prm.hasStart = true;
        prm.start    = _toLocal(home);
    }
    _plan = agri::planTrees(trees, prm);
}

/*---------------------------------------------------------------------------*/
// Trees

QVariantList TreeSprayComplexItem::trees() const
{
    QVariantList list;
    for (int i = 0; i < _trees.count(); ++i) {
        list.append(tree(i));
    }
    return list;
}

QVariantMap TreeSprayComplexItem::tree(int i) const
{
    QVariantMap m;
    if ((i < 0) || (i >= _trees.count())) {
        return m;
    }
    _ensurePlan();
    {
        const TreeEntry &t = _trees[i];
        m[QStringLiteral("coordinate")] = QVariant::fromValue(t.coord);
        m[QStringLiteral("alt")]        = _flightAltOf(t);
        m[QStringLiteral("altDefault")] = std::isnan(t.alt);
        m[QStringLiteral("flightAlt")]  = _flightAltOf(t);
        m[QStringLiteral("dose")]       = t.dose;
        m[QStringLiteral("applied")]    = (i < static_cast<int>(_plan.appliedL.size())) ? _plan.appliedL[i] : 0.0;
        m[QStringLiteral("seconds")]    = (i < static_cast<int>(_plan.sprayS.size())) ? _plan.sprayS[i] : 0;
        m[QStringLiteral("source")]     = t.source;
        m[QStringLiteral("refill")]     = std::find(_plan.refillBefore.cbegin(), _plan.refillBefore.cend(), i) != _plan.refillBefore.cend();
    }
    return m;
}

void TreeSprayComplexItem::setSelectedTree(int index)
{
    if ((index < -1) || (index >= _trees.count())) {
        index = -1;
    }
    if (index != _selectedTree) {
        _selectedTree = index;
        emit selectedTreeChanged(index);
    }
}

void TreeSprayComplexItem::setAddMode(bool on)
{
    if (on != _addMode) {
        _addMode = on;
        emit addModeChanged(on);
    }
}

void TreeSprayComplexItem::_append(const TreeEntry &t)
{
    _trees.append(t);
    setSelectedTree(_trees.count() - 1);
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::addTreeAt(const QGeoCoordinate &coordinate)
{
    if (!coordinate.isValid()) {
        return;
    }
    TreeEntry t;
    t.coord  = QGeoCoordinate(coordinate.latitude(), coordinate.longitude());
    t.dose   = _defaultDoseFact.rawValue().toDouble();
    t.source = QStringLiteral("peta");
    _append(t);
}

void TreeSprayComplexItem::addTreeFromVehicle(const QGeoCoordinate &coordinate, double relAlt, double agl, bool flying)
{
    if (!coordinate.isValid()) {
        return;
    }
    TreeEntry t;
    t.coord = QGeoCoordinate(coordinate.latitude(), coordinate.longitude());
    t.dose  = _defaultDoseFact.rawValue().toDouble();
    Q_UNUSED(agl);
    if (!std::isfinite(relAlt)) {
        t.source = QStringLiteral("peta");          // no height from the drone: as a map tap
    } else if (flying) {
        t.alt    = relAlt;                          // the drone's height above the tree
        t.source = QStringLiteral("track");
    } else {
        t.alt    = relAlt + _droneHeightFact.rawValue().toDouble();   // carried to the trunk
        t.source = QStringLiteral("darat");
    }
    _append(t);
}

void TreeSprayComplexItem::removeTree(int index)
{
    if ((index < 0) || (index >= _trees.count())) {
        return;
    }
    _trees.removeAt(index);
    if (_selectedTree >= _trees.count()) {
        setSelectedTree(_trees.count() - 1);
    }
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::removeLastTree()
{
    removeTree(_trees.count() - 1);
}

void TreeSprayComplexItem::moveTree(int index, const QGeoCoordinate &coordinate)
{
    if ((index < 0) || (index >= _trees.count()) || !coordinate.isValid()) {
        return;
    }
    _trees[index].coord = QGeoCoordinate(coordinate.latitude(), coordinate.longitude());
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::setTreeDose(int index, double doseL)
{
    if ((index < 0) || (index >= _trees.count()) || !std::isfinite(doseL) || (doseL < 0.0)) {
        return;
    }
    _trees[index].dose = doseL;
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::setTreeAlt(int index, double altAboveHome)
{
    if ((index < 0) || (index >= _trees.count()) || !std::isfinite(altAboveHome)) {
        return;
    }
    _trees[index].alt    = altAboveHome;
    _trees[index].source = QStringLiteral("manual");
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::applyDoseToAll(double doseL)
{
    if (!std::isfinite(doseL) || (doseL < 0.0)) {
        return;
    }
    for (TreeEntry &t : _trees) {
        t.dose = doseL;
    }
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::optimizeOrder()
{
    if (_trees.count() < 2) {
        return;
    }
    std::vector<agri::Vec2> pts;
    for (const TreeEntry &t : _trees) {
        pts.push_back(_toLocal(t.coord));
    }
    const QGeoCoordinate home = _home();
    const std::vector<int> order = agri::orderTrees(pts, home.isValid(), home.isValid() ? _toLocal(home) : agri::Vec2());
    QList<TreeEntry> sorted;
    for (int i : order) {
        sorted.append(_trees[i]);
    }
    _trees = sorted;
    setSelectedTree(-1);
    _setDirty();
    _changed();
}

void TreeSprayComplexItem::clearTrees()
{
    if (_trees.isEmpty()) {
        return;
    }
    _trees.clear();
    setSelectedTree(-1);
    _setDirty();
    _changed();
}

/*---------------------------------------------------------------------------*/
// Map / summary

QVariantList TreeSprayComplexItem::routePath() const
{
    QVariantList list;
    const QGeoCoordinate home = _home();
    if (home.isValid() && !_trees.isEmpty()) {
        list.append(QVariant::fromValue(QGeoCoordinate(home.latitude(), home.longitude())));
    }
    for (const TreeEntry &t : _trees) {
        list.append(QVariant::fromValue(t.coord));
    }
    return list;
}

QVariantList TreeSprayComplexItem::refillPoints() const
{
    _ensurePlan();
    QVariantList list;
    for (int i : _plan.refillBefore) {
        if ((i >= 0) && (i < _trees.count())) {
            list.append(QVariant::fromValue(_trees[i].coord));
        }
    }
    return list;
}

QString TreeSprayComplexItem::planError() const
{
    _ensurePlan();
    return QString::fromStdString(agri::treePlanErrorText(_plan.error));
}

int TreeSprayComplexItem::missionItemCount() const
{
    _ensurePlan();
    return static_cast<int>(_plan.commands.size());
}

int TreeSprayComplexItem::lastSequenceNumber() const
{
    const int count = missionItemCount();
    return (count > 0) ? (_sequenceNumber + count - 1) : _sequenceNumber;
}

QGeoCoordinate TreeSprayComplexItem::coordinate() const
{
    return _trees.isEmpty() ? QGeoCoordinate() : _trees.first().coord;
}

QGeoCoordinate TreeSprayComplexItem::exitCoordinate() const
{
    return _trees.isEmpty() ? QGeoCoordinate() : _trees.last().coord;
}

double TreeSprayComplexItem::amslEntryAlt() const
{
    return _homeAmsl() + (_trees.isEmpty() ? _droneHeightFact.rawValue().toDouble() : _flightAltOf(_trees.first()));
}

double TreeSprayComplexItem::amslExitAlt() const
{
    return _homeAmsl() + (_trees.isEmpty() ? _droneHeightFact.rawValue().toDouble() : _flightAltOf(_trees.last()));
}

double TreeSprayComplexItem::minAMSLAltitude() const
{
    double v = amslEntryAlt();
    for (const TreeEntry &t : _trees) {
        v = qMin(v, _homeAmsl() + _flightAltOf(t));
    }
    return v;
}

double TreeSprayComplexItem::maxAMSLAltitude() const
{
    double v = amslEntryAlt();
    for (const TreeEntry &t : _trees) {
        v = qMax(v, _homeAmsl() + _flightAltOf(t));
    }
    return v;
}

double TreeSprayComplexItem::additionalTimeDelay() const
{
    return sprayTimeSec();
}

double TreeSprayComplexItem::greatestDistanceTo(const QGeoCoordinate &other) const
{
    double maxDist = 0.0;
    for (const TreeEntry &t : _trees) {
        maxDist = qMax(maxDist, t.coord.distanceTo(other));
    }
    return maxDist;
}

VisualMissionItem::ReadyForSaveState TreeSprayComplexItem::readyForSaveState() const
{
    _ensurePlan();
    return ((_plan.error == agri::TreePlanError::None) && !_plan.commands.empty()) ? ReadyForSave : NotReadyForSaveData;
}

void TreeSprayComplexItem::setSequenceNumber(int sequenceNumber)
{
    if (_sequenceNumber != sequenceNumber) {
        _sequenceNumber = sequenceNumber;
        emit sequenceNumberChanged(sequenceNumber);
        emit lastSequenceNumberChanged(lastSequenceNumber());
    }
}

void TreeSprayComplexItem::setCoordinate(const QGeoCoordinate &coord)
{
    // MissionController calls this with the map centre after creating the item: nothing to move
    // (trees are added by tapping or with Track)
    Q_UNUSED(coord);
}

void TreeSprayComplexItem::applyNewAltitude(double newAltitude)
{
    _droneHeightFact.setRawValue(newAltitude);
}

/*---------------------------------------------------------------------------*/
// Mission items

void TreeSprayComplexItem::appendMissionItems(QList<MissionItem *> &items, QObject *missionItemParent)
{
    _ensurePlan();
    constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
    int seqNum = _sequenceNumber;
    const double speed = _transitSpeedFact.rawValue().toDouble();

    for (const agri::TreeCommand &cmd : _plan.commands) {
        const QGeoCoordinate coord = ((cmd.tree >= 0) && (cmd.tree < _trees.count())) ? _trees[cmd.tree].coord : QGeoCoordinate();
        switch (cmd.type) {
        case agri::TreeCmdType::ChangeSpeed:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_CHANGE_SPEED, MAV_FRAME_MISSION,
                                         1, speed, -1, 0, 0, 0, 0, true, false, missionItemParent));
            break;
        case agri::TreeCmdType::SprayerOn:
        case agri::TreeCmdType::SprayerOff:
            items.append(new MissionItem(seqNum++, MAV_CMD_DO_SPRAYER, MAV_FRAME_MISSION,
                                         (cmd.type == agri::TreeCmdType::SprayerOn) ? 1.0 : 0.0, 0, 0, 0, 0, 0, 0,
                                         true, false, missionItemParent));
            break;
        case agri::TreeCmdType::Waypoint:
            items.append(new MissionItem(seqNum++, MAV_CMD_NAV_WAYPOINT, MAV_FRAME_GLOBAL_RELATIVE_ALT,
                                         0, 0.0, 0.0, kNaN,
                                         coord.latitude(), coord.longitude(), cmd.flightAlt,
                                         true, false, missionItemParent));
            break;
        case agri::TreeCmdType::Hover:
            // param1 = seconds (ArduPilot keeps whole seconds), param3 = radius (planes), param4 = 0
            items.append(new MissionItem(seqNum++, MAV_CMD_NAV_LOITER_TIME, MAV_FRAME_GLOBAL_RELATIVE_ALT,
                                         cmd.seconds, 0, 0, 0,
                                         coord.latitude(), coord.longitude(), cmd.flightAlt,
                                         true, false, missionItemParent));
            break;
        }
    }
}

/*---------------------------------------------------------------------------*/
// Save / load

void TreeSprayComplexItem::save(QJsonArray &missionItems)
{
    QJsonObject saveObject;
    saveObject[JsonParsing::jsonVersionKey]              = 2;
    saveObject[VisualMissionItem::jsonTypeKey]           = VisualMissionItem::jsonTypeComplexItemValue;
    saveObject[ComplexMissionItem::jsonComplexItemTypeKey] = jsonComplexItemTypeValue;
    saveObject[_jsonDroneHeightKey]  = _droneHeightFact.rawValue().toDouble();
    saveObject[_jsonDefaultDoseKey]  = _defaultDoseFact.rawValue().toDouble();
    saveObject[_jsonHoverFlowKey]    = _hoverFlowFact.rawValue().toDouble();
    saveObject[_jsonTransitSpeedKey] = _transitSpeedFact.rawValue().toDouble();
    saveObject[_jsonTankCapacityKey] = _tankCapacityFact.rawValue().toDouble();

    QJsonArray trees;
    for (const TreeEntry &t : _trees) {
        trees.append(QJsonArray {
            t.coord.latitude(), t.coord.longitude(),
            std::isnan(t.alt) ? QJsonValue() : QJsonValue(t.alt),
            t.dose, t.source });
    }
    saveObject[_jsonTreesKey] = trees;
    missionItems.append(saveObject);
}

bool TreeSprayComplexItem::load(const QJsonObject &complexObject, int sequenceNumber, QString &errorString)
{
    const QList<JsonParsing::KeyValidateInfo> keyInfoList = {
        { JsonParsing::jsonVersionKey,                  QJsonValue::Double, true },
        { VisualMissionItem::jsonTypeKey,               QJsonValue::String, true },
        { ComplexMissionItem::jsonComplexItemTypeKey,   QJsonValue::String, true },
        { _jsonDroneHeightKey,                          QJsonValue::Double, false },
        { _jsonSprayHeightKey,                          QJsonValue::Double, false },
        { _jsonTreeHeightKey,                           QJsonValue::Double, false },
        { _jsonDefaultDoseKey,                          QJsonValue::Double, true },
        { _jsonHoverFlowKey,                            QJsonValue::Double, true },
        { _jsonTransitSpeedKey,                         QJsonValue::Double, true },
        { _jsonTankCapacityKey,                         QJsonValue::Double, true },
        { _jsonTreesKey,                                QJsonValue::Array,  true },
    };
    if (!JsonParsing::validateKeys(complexObject, keyInfoList, errorString)) {
        return false;
    }
    if ((complexObject[VisualMissionItem::jsonTypeKey].toString() != VisualMissionItem::jsonTypeComplexItemValue)
        || (complexObject[ComplexMissionItem::jsonComplexItemTypeKey].toString() != jsonComplexItemTypeValue)) {
        errorString = tr("%1 does not support loading this complex mission item type").arg(qgcApp()->applicationName());
        return false;
    }
    const int version = complexObject[JsonParsing::jsonVersionKey].toInt();
    if ((version != 1) && (version != 2)) {
        errorString = tr("%1 version %2 not supported").arg(jsonComplexItemTypeValue).arg(complexObject[JsonParsing::jsonVersionKey].toInt());
        return false;
    }

    setSequenceNumber(sequenceNumber);
    // v1 had the height above the canopy and the tree height: drone height = their sum
    const double oldSpray = complexObject[_jsonSprayHeightKey].toDouble(2.5);
    const double oldTree  = complexObject[_jsonTreeHeightKey].toDouble(8.0);
    _droneHeightFact.setRawValue((version >= 2) ? complexObject[_jsonDroneHeightKey].toDouble(10.5) : oldSpray + oldTree);
    _defaultDoseFact.setRawValue (complexObject[_jsonDefaultDoseKey].toDouble());
    _hoverFlowFact.setRawValue   (complexObject[_jsonHoverFlowKey].toDouble());
    _transitSpeedFact.setRawValue(complexObject[_jsonTransitSpeedKey].toDouble());
    _tankCapacityFact.setRawValue(complexObject[_jsonTankCapacityKey].toDouble());

    _trees.clear();
    constexpr double kNaN = std::numeric_limits<double>::quiet_NaN();
    for (const QJsonValue &v : complexObject[_jsonTreesKey].toArray()) {
        const QJsonArray a = v.toArray();
        if (a.count() < ((version >= 2) ? 4 : 5)) {
            continue;
        }
        TreeEntry t;
        t.coord = QGeoCoordinate(a[0].toDouble(), a[1].toDouble());
        if (version >= 2) {
            t.alt    = a[2].isDouble() ? a[2].toDouble() : kNaN;
            t.dose   = a[3].toDouble();
            t.source = (a.count() > 4) ? a[4].toString() : QString();
        } else {
            // v1: flight height = canopy + height above the canopy; canopy = ground + tree height
            const double ground = a[2].isDouble() ? a[2].toDouble() : kNaN;
            const double canopy = a[3].isDouble() ? a[3].toDouble() : kNaN;
            if (!std::isnan(canopy)) {
                t.alt = canopy + oldSpray;
            } else if (!std::isnan(ground)) {
                t.alt = ground + oldTree + oldSpray;
            }
            t.dose   = a[4].toDouble();
            t.source = (a.count() > 5) ? a[5].toString() : QString();
            if ((t.source == QStringLiteral("radar")) || (t.source == QStringLiteral("tinggi"))) {
                t.source = QStringLiteral("track");
            }
        }
        if (t.coord.isValid()) {
            _trees.append(t);
        }
    }
    setSelectedTree(-1);
    _recalcNow();
    setDirty(false);
    return true;
}
