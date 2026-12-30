#pragma once

#include <QtCore/QHash>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QVariantList>

class PlanMasterController;
class Vehicle;

/// \brief Plans per drone for the Plan view, so selecting another drone needs no question and a
/// plan already on a drone stays editable.
///
/// A drone gives back plain waypoints; the spray area, its parameters and other complex items
/// exist only in the editor. The store therefore keeps, per drone id, in <AppData>/plans:
///   - drone<N>.plan / drone<N>.json: the editor content of the last successful upload and the
///     mission items it produced. Offered again while the drone still holds those items.
///   - drone<N>-draft.plan / -draft.json: editor content not yet uploaded, kept when another drone
///     is selected and restored when this drone is selected again.
/// When the content was saved unchanged in a plan file of the user, that file is offered instead
/// of the copy (so Simpan keeps writing to it). The Plan view loads the returned file with
/// PlanMasterController::loadFromFile; a file inside storeDir is the store's copy, not a user file.
///
/// QML: QGroundControl.corePlugin.planStore
class PlanStore : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString storeDir READ storeDir CONSTANT)

public:
    explicit PlanStore(QObject *parent = nullptr);

    QString storeDir() const;

    /// Call right before PlanMasterController::sendToVehicle. Captures the editor content; when the
    /// drone reports the mission written without error, the content and the drone's items are
    /// stored and the drone's draft is dropped (signal uploadRemembered).
    Q_INVOKABLE void prepareUpload(QObject *planMasterController, QObject *vehicle);

    /// true: editor content is the plan the drone holds now (not edited since upload / restore)
    Q_INVOKABLE bool editorMatchesVehicle(QObject *planMasterController) const;
    /// true: editor content is the stored upload of drone vehicleId, unedited (no check of the drone)
    Q_INVOKABLE bool editorIsUploadOf(QObject *planMasterController, int vehicleId) const;

    /// Editable plan that the drone holds now (user file or store copy), empty if none
    Q_INVOKABLE QString uploadedPlanFile(QObject *vehicle) const;
    /// Spray area of the plan the drone holds now [ha] (sum of the patterns' coveredAreaHa when it
    /// was uploaded), -1 when unknown (no stored upload, or the drone holds other items)
    Q_INVOKABLE double plannedAreaHa(QObject *vehicle) const;

    /// The Plan view (DronePlanSwitcher) decides what the editor shows when the first download from a
    /// drone is complete: without this PlanMasterController puts the drone's plan in the editor by
    /// itself, also over a plan that was started during the download
    Q_INVOKABLE void takeOverInitialPlan(QObject *planMasterController, QObject *vehicle) const;

    Q_INVOKABLE bool saveDraft(QObject *planMasterController, int vehicleId);
    /// Draft of the drone (user file when the draft was saved there unchanged, else the copy), empty if none
    Q_INVOKABLE QString draftFile(int vehicleId) const;
    Q_INVOKABLE void clearDraft(int vehicleId);

    /// true for the store's own copies (not a plan file of the user)
    Q_INVOKABLE bool isStoreFile(const QString &path) const;

    /// .plan files in the mission folder, newest first: [{ name, path, modified }]
    Q_INVOKABLE QVariantList savedPlans() const;

signals:
    void uploadRemembered(int vehicleId);
    /// The drone reported the upload written without error. newPlan: its mission items differ
    /// from the ones it held before (another plan, not the same plan sent again).
    void uploadFinished(int vehicleId, bool newPlan);

private:
    void _finishUpload(Vehicle *vehicle, int vehicleId, const QByteArray &plan, const QJsonObject &fileInfo,
                       const QJsonArray &itemsBefore, bool error);
    QString _uploadFile(int vehicleId) const;
    QString _path(int vehicleId, bool draft, const QString &suffix) const;
    QJsonObject _fileInfo(PlanMasterController *pmc) const;
    static QJsonObject _readJson(const QString &path);
    static bool _write(const QString &path, const QByteArray &bytes);
    static QString _sha1OfFile(const QString &path);
    static QString _unchangedFile(const QJsonObject &meta);

    QHash<int, QMetaObject::Connection> _pendingUploads;
};
