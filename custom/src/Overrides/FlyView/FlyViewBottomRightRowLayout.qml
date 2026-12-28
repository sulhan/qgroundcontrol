// ITERAGRI override of QGroundControl src/FlyView/FlyViewBottomRightRowLayout.qml (base: Stable_V5.1 8229b89).
//
// ITERAGRI: empty. The telemetry values (height, distance, speeds, time, ...) moved to the long
// data strip under the Fly view toolbar (FlyDataStrip), and the instrument panel (compass) is not
// shown in the Fly view. FlyViewWidgetLayer still reads this item's size for its insets.

import QtQuick
import QtQuick.Layouts

import QGroundControl

RowLayout {
}
