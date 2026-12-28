import QtQuick

/// Iteragri: no "Flight Plan complete" dialog.
/// - The plan always stays on the drone (no "Remove plan from vehicle" / "Leave plan on vehicle" question).
/// - An unfinished mission is resumed from the fly view: the agri script offers LANJUT (RESUME) at the
///   saved breakpoint, and for other missions the big action button shows "Lanjut misi" (QGC resume).
Item {
    visible: false

    property var missionController
    property var geoFenceController
    property var rallyPointController
}
