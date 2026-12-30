#include "PlanStore.h"

#include "AppSettings.h"
#include "MissionController.h"
#include "MissionItem.h"
#include "MissionManager.h"
#include "PlanManager.h"
#include "PlanMasterController.h"
#include "PlanSignature.h"
#include "QmlObjectListModel.h"
#include "QGCLoggingCategory.h"
#include "SettingsManager.h"
#include "Vehicle.h"

#include <QtCore/QCryptographicHash>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QFileInfo>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonDocument>
#include <QtCore/QPointer>
#include <QtCore/QSaveFile>
#include <QtCore/QStandardPaths>

QGC_LOGGING_CATEGORY(PlanStoreLog, "Custom.PlanStore")

namespace {

std::vector<plansig::ItemKey> vehicleItems(Vehicle *vehicle)
{
    std::vector<plansig::ItemKey> keys;
    if (!vehicle || !vehicle->missionManager()) {
        return keys;
    }
    const QList<MissionItem *> &items = vehicle->missionManager()->missionItems();
    keys.reserve(static_cast<size_t>(items.count()));
    for (const MissionItem *item : items) {
        plansig::ItemKey k;
        k.command   = static_cast<int>(item->command());
        k.param1    = item->param1();
        k.latitude  = item->param5();
        k.longitude = item->param6();
        k.altitude  = item->param7();
        keys.push_back(k);
    }
    return keys;
}

const QString kPlan = QStringLiteral("plan");
const QString kJson = QStringLiteral("json");

} // namespace

PlanStore::PlanStore(QObject *parent)
    : QObject(parent)
{
}

QString PlanStore::storeDir() const
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/plans");
    (void) QDir().mkpath(dir);
    return dir;
}

bool PlanStore::isStoreFile(const QString &path) const
{
    return !path.isEmpty() && QFileInfo(path).absolutePath() == QFileInfo(storeDir()).absoluteFilePath();
}

QString PlanStore::_path(int vehicleId, bool draft, const QString &suffix) const
{
    return QStringLiteral("%1/drone%2%3.%4").arg(storeDir()).arg(vehicleId)
            .arg(draft ? QStringLiteral("-draft") : QString(), suffix);
}

QJsonObject PlanStore::_readJson(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QJsonDocument::fromJson(file.readAll()).object();
}

bool PlanStore::_write(const QString &path, const QByteArray &bytes)
{
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        qCWarning(PlanStoreLog) << "cannot write" << path << file.errorString();
        return false;
    }
    if (file.write(bytes) != bytes.size()) {
        file.cancelWriting();
        return false;
    }
    return file.commit();
}

QString PlanStore::_sha1OfFile(const QString &path)
{
    QFile file(path);
    if (path.isEmpty() || !file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromLatin1(QCryptographicHash::hash(file.readAll(), QCryptographicHash::Sha1).toHex());
}

/// The user's plan file, when the editor content is saved in it unchanged
QJsonObject PlanStore::_fileInfo(PlanMasterController *pmc) const
{
    QJsonObject info;
    const QString file = pmc->currentPlanFile();
    if (!file.isEmpty() && !pmc->dirtyForSave() && !isStoreFile(file)) {
        info[QStringLiteral("planFile")] = file;
        info[QStringLiteral("fileSha1")] = _sha1OfFile(file);
    }
    return info;
}

/// The recorded user file if it still holds the same bytes, else empty
QString PlanStore::_unchangedFile(const QJsonObject &meta)
{
    const QString file = meta.value(QStringLiteral("planFile")).toString();
    const QString sha1 = meta.value(QStringLiteral("fileSha1")).toString();
    if (file.isEmpty() || sha1.isEmpty() || _sha1OfFile(file) != sha1) {
        return {};
    }
    return file;
}

void PlanStore::prepareUpload(QObject *planMasterController, QObject *vehicle)
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (!pmc || !v || v->isOfflineEditingVehicle() || !v->missionManager()) {
        return;
    }
    const int id = v->id();
    (void) disconnect(_pendingUploads.take(id));

    const QByteArray plan = pmc->saveToJson().toJson();
    QJsonObject fileInfo = _fileInfo(pmc);
    // spray area of the plan (patterns with coveredAreaHa: spray fields), for the Luas cell
    double area = 0.0;
    bool hasArea = false;
    if (QmlObjectListModel *const items = pmc->missionController() ? pmc->missionController()->visualItems() : nullptr) {
        for (int i = 0; i < items->count(); ++i) {
            const QVariant a = items->get(i)->property("coveredAreaHa");
            if (a.isValid()) {
                area += a.toDouble();
                hasArea = true;
            }
        }
    }
    if (hasArea) {
        fileInfo[QStringLiteral("plannedAreaHa")] = area;
    }
    const QJsonArray itemsBefore = plansig::toJson(vehicleItems(v));   // the plan the drone held
    const QPointer<Vehicle> vehiclePtr(v);
    // MissionManager replaces its item list with the written items before sendComplete(false)
    _pendingUploads.insert(id, connect(v->missionManager(), &PlanManager::sendComplete, this,
                                       [this, id, vehiclePtr, plan, fileInfo, itemsBefore](bool error) {
        (void) disconnect(_pendingUploads.take(id));
        _finishUpload(vehiclePtr.data(), id, plan, fileInfo, itemsBefore, error);
    }));
}

void PlanStore::_finishUpload(Vehicle *vehicle, int vehicleId, const QByteArray &plan, const QJsonObject &fileInfo,
                              const QJsonArray &itemsBefore, bool error)
{
    if (error) {
        qCDebug(PlanStoreLog) << "upload to drone" << vehicleId << "failed, not stored";
        return;
    }
    const std::vector<plansig::ItemKey> items = vehicleItems(vehicle);
    const bool newPlan = !plansig::sameMission(plansig::fromJson(itemsBefore), items);
    qCDebug(PlanStoreLog) << "upload to drone" << vehicleId << "done, new plan:" << newPlan;
    emit uploadFinished(vehicleId, newPlan);
    if (items.empty()) {
        return;
    }
    QJsonObject meta = fileInfo;
    meta[QStringLiteral("version")]    = 1;
    meta[QStringLiteral("items")]      = plansig::toJson(items);
    meta[QStringLiteral("uploadedAt")] = QDateTime::currentDateTime().toString(Qt::ISODate);

    const bool ok = _write(_path(vehicleId, false, kPlan), plan)
            && _write(_path(vehicleId, false, kJson), QJsonDocument(meta).toJson());
    clearDraft(vehicleId);
    qCDebug(PlanStoreLog) << "upload to drone" << vehicleId << "stored:" << items.size() << "items" << ok;
    if (ok) {
        emit uploadRemembered(vehicleId);
    }
}

/// Stored upload of the drone: the user's file when it still holds that content, else the copy
QString PlanStore::_uploadFile(int vehicleId) const
{
    const QString copy = _path(vehicleId, false, kPlan);
    if (vehicleId <= 0 || !QFileInfo::exists(copy)) {
        return {};
    }
    const QString userFile = _unchangedFile(_readJson(_path(vehicleId, false, kJson)));
    return userFile.isEmpty() ? copy : userFile;
}

QString PlanStore::uploadedPlanFile(QObject *vehicle) const
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (!v || v->isOfflineEditingVehicle()) {
        return {};
    }
    const QString file = _uploadFile(v->id());
    if (file.isEmpty()) {
        return {};
    }
    const QJsonObject meta = _readJson(_path(v->id(), false, kJson));
    if (!plansig::sameMission(plansig::fromJson(meta.value(QStringLiteral("items")).toArray()), vehicleItems(v))) {
        return {};
    }
    return file;
}

double PlanStore::plannedAreaHa(QObject *vehicle) const
{
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (!v || v->isOfflineEditingVehicle()) {
        return -1.0;
    }
    const QJsonObject meta = _readJson(_path(v->id(), false, kJson));
    if (!meta.contains(QStringLiteral("plannedAreaHa"))) {
        return -1.0;
    }
    if (!plansig::sameMission(plansig::fromJson(meta.value(QStringLiteral("items")).toArray()), vehicleItems(v))) {
        return -1.0;
    }
    return meta.value(QStringLiteral("plannedAreaHa")).toDouble();
}

bool PlanStore::editorIsUploadOf(QObject *planMasterController, int vehicleId) const
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    if (!pmc || pmc->dirtyForSave() || pmc->currentPlanFile().isEmpty()) {
        return false;
    }
    const QString file = _uploadFile(vehicleId);
    return !file.isEmpty() && QFileInfo(file) == QFileInfo(pmc->currentPlanFile());
}

bool PlanStore::editorMatchesVehicle(QObject *planMasterController) const
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    if (!pmc || pmc->offline() || !pmc->containsItems()) {
        return false;
    }
    if (!pmc->dirtyForUpload()) {
        return true;
    }
    // A stored plan opened with loadFromFile is "dirty for upload" for PlanMasterController even
    // when it is exactly what the drone holds
    if (pmc->dirtyForSave() || pmc->currentPlanFile().isEmpty()) {
        return false;
    }
    const QString file = uploadedPlanFile(pmc->managerVehicle());
    return !file.isEmpty() && QFileInfo(file) == QFileInfo(pmc->currentPlanFile());
}

void PlanStore::takeOverInitialPlan(QObject *planMasterController, QObject *vehicle) const
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    Vehicle *const v = qobject_cast<Vehicle *>(vehicle);
    if (pmc && v) {
        (void) QObject::disconnect(v, &Vehicle::initialPlanRequestCompleteChanged, pmc, nullptr);
    }
}

bool PlanStore::saveDraft(QObject *planMasterController, int vehicleId)
{
    PlanMasterController *const pmc = qobject_cast<PlanMasterController *>(planMasterController);
    if (!pmc || vehicleId <= 0) {
        return false;
    }
    QJsonObject meta = _fileInfo(pmc);
    meta[QStringLiteral("version")] = 1;
    return _write(_path(vehicleId, true, kPlan), pmc->saveToJson().toJson())
            && _write(_path(vehicleId, true, kJson), QJsonDocument(meta).toJson());
}

QString PlanStore::draftFile(int vehicleId) const
{
    const QString copy = _path(vehicleId, true, kPlan);
    if (vehicleId <= 0 || !QFileInfo::exists(copy)) {
        return {};
    }
    const QString userFile = _unchangedFile(_readJson(_path(vehicleId, true, kJson)));
    return userFile.isEmpty() ? copy : userFile;
}

void PlanStore::clearDraft(int vehicleId)
{
    if (vehicleId <= 0) {
        return;
    }
    (void) QFile::remove(_path(vehicleId, true, kPlan));
    (void) QFile::remove(_path(vehicleId, true, kJson));
}

QVariantList PlanStore::savedPlans() const
{
    QVariantList list;
    const QString dir = SettingsManager::instance()->appSettings()->missionSavePath();
    if (dir.isEmpty()) {
        return list;
    }
    const QFileInfoList files = QDir(dir).entryInfoList({ QStringLiteral("*.") + QString::fromLatin1(AppSettings::planFileExtension) },
                                                        QDir::Files | QDir::Readable, QDir::Time);
    for (const QFileInfo &fi : files) {
        if (list.count() >= 50) {
            break;
        }
        list.append(QVariantMap{
            { QStringLiteral("name"),     fi.completeBaseName() },
            { QStringLiteral("path"),     fi.absoluteFilePath() },
            { QStringLiteral("modified"), fi.lastModified().toString(QStringLiteral("dd/MM/yyyy HH:mm")) },
        });
    }
    return list;
}
