// ITERAGRI override of QGroundControl src/FlyView/FlyViewBottomRightRowLayout.qml (base: Stable_V5.1 8229b89).
//
// The telemetry values (height, distance, speeds, time, ...) moved to the long data strip
// under the Fly view toolbar (FlyViewToolBar override / Iteragri.UI FlyDataStrip), so only the
// instrument panel (compass) stays in the bottom-right corner. ITERAGRI: TelemetryValuesBar removed.

import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlyView

RowLayout {
    FlyViewInstrumentPanel {
        id:                 instrumentPanel
        Layout.alignment:   Qt.AlignBottom
        visible:            QGroundControl.corePlugin.options.flyView.showInstrumentPanel && _showSingleVehicleUI
    }
}
