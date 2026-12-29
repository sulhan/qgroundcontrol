// ITERAGRI override of QGroundControl src/Toolbar/FlyViewToolBar.qml (base: Stable_V5.1 8229b89).
// Changes are marked "ITERAGRI:":
//  - left:   logo (tap = Home page) + Terbang/Rencana tabs + drone selector (replaces the
//            "Disconnected - Click to manually connect" text) + mission status pill + flight mode
//  - right:  GPS / Telemetri (signal bars) / Remote / Baterai / Pesan tiles, always visible ("-"
//            without data), then the remaining stock indicators (ESC, Remote ID, gimbal, ...). No
//            settings button (Setting page), no QGC multi-vehicle selector (drone selector, left).
//  - mode:   flight mode as a pill "⌄ GUIDED" (FlightModeIndicator override)
//  - below:  the long data strip (height, distance, speeds, flight time, tank, flow, ...), moved
//            up from the bottom telemetry bar. The toolbar height includes it, so the Fly view
//            widgets (tool strip, fleet panel, ...) start below it.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FlyView

// ITERAGRI: this copy lives outside the Toolbar module dir, so its sibling types
// (MainStatusIndicator, FlightModeIndicator, GPSIndicatorPage, ...) need an explicit import.
import QGroundControl.Toolbar
import Iteragri.UI
import Iteragri.Cargo

Item {
    required property var guidedValueSlider

    id:     control
    width:  parent.width
    height: _barHeight + dataStrip.height + _stripMargin * 2   // ITERAGRI: + data strip

    property var    _activeVehicle:     QGroundControl.multiVehicleManager.activeVehicle
    property bool   _communicationLost: _activeVehicle ? _activeVehicle.vehicleLinkManager.communicationLost : false
    property color  _mainStatusBGColor: qgcPal.brandingPurple
    property real   _leftRightMargin:   ScreenTools.defaultFontPixelWidth * 0.75
    property var    _guidedController:  globals.guidedControllerFlyView
    // ITERAGRI:
    property real   _barHeight:         ScreenTools.toolbarHeight
    property real   _stripMargin:       ScreenTools.defaultFontPixelWidth * 0.75
    property var    _profiles:          QGroundControl.corePlugin.profiles
    property var    _profileStatus:     _profiles ? _profiles.activeStatus : null
    property real   _margins:           ScreenTools.defaultFontPixelWidth * 0.5

    function dropMainStatusIndicatorTool() {
        mainStatusIndicator.dropMainStatusIndicator();
    }

    QGCPalette { id: qgcPal }

    // ITERAGRI: toolbar background only behind the bar row (the strip floats over the map)
    Rectangle {
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        height:         control._barHeight
        color:          IteragriTheme.card

        Rectangle {
            anchors.left:   parent.left
            anchors.right:  parent.right
            anchors.bottom: parent.bottom
            height:         1
            color:          IteragriTheme.border
        }
    }

    QGCFlickable {
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        height:             control._barHeight
        contentWidth:       toolBarLayout.width
        flickableDirection: Flickable.HorizontalFlick

        Row {
            id:         toolBarLayout
            height:     parent.height
            spacing:    0

            Item {
                id:     leftPanel
                width:  leftPanelLayout.implicitWidth + control._leftRightMargin
                height: parent.height

                RowLayout {
                    id:                 leftPanelLayout
                    x:                  control._leftRightMargin * 0.5
                    height:             parent.height
                    spacing:            ScreenTools.defaultFontPixelWidth

                    // ITERAGRI: logo (tap = Home) + view tabs
                    ToolbarLogo {
                        objectName:         "toolbar_qgcLogo"
                        Layout.fillHeight:  true
                    }

                    ViewTabs {
                        Layout.alignment:   Qt.AlignVCenter
                        planActive:         false
                    }

                    // ITERAGRI: drone list / active drone (replaces the main status text)
                    DroneSelector {
                        Layout.alignment:           Qt.AlignVCenter
                        onVehicleStatusRequested:   mainStatusIndicator.dropMainStatusIndicator()
                    }

                    QGCButton {
                        id:         disconnectButton
                        text:       qsTr("Disconnect")
                        onClicked:  _activeVehicle.closeVehicle()
                        visible:    _activeVehicle && _communicationLost
                    }

                    // ITERAGRI: cargo page: Manual / AB / Waypoint
                    CargoModeSelector {
                        Layout.alignment:   Qt.AlignVCenter
                        visible:            mainWindow.currentMission === "cargo"
                    }

                    // ITERAGRI: mission status (Menyemprot, Kembali refill, Siap lanjut, ...)
                    StatusPill {
                        Layout.alignment:   Qt.AlignVCenter
                        status:             control._profileStatus
                        visible:            control._profileStatus !== null && control._profileStatus !== undefined
                        onClicked:          mainStatusIndicator.dropMainStatusIndicator()
                    }

                    FlightModeIndicator {
                        objectName:         "toolbar_flightModeIndicator"
                        Layout.fillHeight:  true
                        visible:            _activeVehicle
                    }

                    // ITERAGRI: flight mode placeholder while no drone is connected (same pill)
                    Rectangle {
                        Layout.alignment:       Qt.AlignVCenter
                        Layout.preferredWidth:  modeRow.implicitWidth + ScreenTools.defaultFontPixelWidth * 2.4
                        Layout.preferredHeight: ScreenTools.defaultFontPixelHeight * 2.1
                        radius:                 ScreenTools.defaultFontPixelHeight * 0.45
                        color:                  IteragriTheme.card
                        border.width:           1
                        border.color:           IteragriTheme.border
                        visible:                !_activeVehicle

                        Row {
                            id:                 modeRow
                            anchors.centerIn:   parent
                            spacing:            ScreenTools.defaultFontPixelWidth * 0.7

                            QGCColoredImage {
                                anchors.verticalCenter: parent.verticalCenter
                                width:          ScreenTools.defaultFontPixelHeight * 0.95
                                height:         width
                                source:         "/iteragri/icons/chev-down.svg"
                                color:          IteragriTheme.grey
                                mipmap:         true
                            }
                            QGCLabel {
                                text:           qsTr("MODE  -")
                                font.bold:      true
                                font.pointSize: ScreenTools.mediumFontPointSize
                                color:          IteragriTheme.grey
                            }
                        }
                    }
                }
            }

            Item {
                id:     centerPanel
                // center panel takes up all remaining space in toolbar between left and right panels
                width:  control.width - (leftPanel.width + rightPanel.width)
                height: parent.height

                // ITERAGRI: kept for GuidedActionsController (it holds the pending action), but never
                // shown: the big round button (BigActionButton) shows and confirms the action
                GuidedActionConfirm {
                    id:                         guidedActionConfirm
                    height:                     parent.height
                    anchors.horizontalCenter:   parent.horizontalCenter
                    guidedController:           control._guidedController
                    guidedValueSlider:          control.guidedValueSlider
                    messageDisplay:             guidedActionMessageDisplay
                    opacity:                    0
                    enabled:                    false
                }
            }

            Item {
                id:     rightPanel
                width:  rightRow.implicitWidth + control._leftRightMargin
                height: parent.height

                // ITERAGRI: fixed data tiles + remaining stock indicators
                Row {
                    id:         rightRow
                    height:     parent.height
                    spacing:    ScreenTools.defaultFontPixelWidth * 0.5

                    IndicatorTile {
                        id:             gpsTile
                        iconSource:     "/iteragri/icons/gps.svg"
                        available:      _activeVehicle ? _activeVehicle.gps.telemetryAvailable : false
                        value:          available ? control._gpsLockText(_activeVehicle.gps.lock.rawValue) : qsTr("GPS")
                        caption:        available ? qsTr("%1 satelit").arg(_activeVehicle.gps.count.valueString) : "-"
                        onClicked:      if (_activeVehicle) mainWindow.showIndicatorDrawer(gpsIndicatorPage, gpsTile)
                    }

                    IndicatorTile {
                        property var  _radio:      _activeVehicle ? _activeVehicle.radioStatus : null
                        property bool _hasRadio:   _radio ? _radio.lrssi.rawValue !== 0 : false
                        property int  _linkPct:    _activeVehicle ? Math.max(0, Math.round(100 - _activeVehicle.mavlinkLossPercent)) : 0

                        iconSource:     "/iteragri/icons/telem.svg"
                        bars:           !available ? 0 : (_hasRadio ? control._barsForDbm(_radio.lrssi.rawValue) : control._barsForPercent(_linkPct))
                        available:      _activeVehicle !== null && _activeVehicle !== undefined
                        value:          qsTr("Telemetri")
                        caption:        !available ? "-"
                                                   : (_hasRadio ? qsTr("%1 dBm").arg(_radio.lrssi.rawValue)
                                                                : qsTr("Link %1%").arg(_linkPct))
                    }

                    IndicatorTile {
                        property int _rssi: _activeVehicle ? _activeVehicle.rcRSSI.rawValue : 0

                        iconSource:     "/iteragri/icons/rc.svg"
                        available:      _rssi > 0 && _rssi <= 100
                        value:          qsTr("Remote")
                        caption:        available ? control._rcText(_rssi) : "-"
                    }

                    IndicatorTile {
                        property var  _battery:    (_activeVehicle && _activeVehicle.batteries.count > 0) ? _activeVehicle.batteries.get(0) : null
                        property real _pct:        _battery ? _battery.percentRemaining.rawValue : NaN
                        property real _volt:       _battery ? _battery.voltage.rawValue : NaN

                        iconSource:     "/iteragri/icons/battery.svg"
                        available:      _battery !== null && !isNaN(_volt)
                        accent:         isNaN(_pct) ? IteragriTheme.navy : (_pct < 20 ? IteragriTheme.red : (_pct < 35 ? IteragriTheme.amberDark : IteragriTheme.greenDark))
                        value:          isNaN(_pct) ? qsTr("Baterai") : Math.round(_pct) + "%"
                        caption:        isNaN(_volt) ? "-" : control._decimal(_volt, 1) + " V"
                    }

                    // Remaining stock indicators (ESC, Remote ID, gimbal, GPS resilience, ...)
                    Repeater {
                        model: QGroundControl.corePlugin.toolBarIndicators
                        Loader {
                            anchors.top:    parent.top
                            anchors.bottom: parent.bottom
                            source:         modelData
                            visible:        item ? item.showIndicator : false
                        }
                    }
                    Repeater {
                        model: _activeVehicle ? control._extraIndicators(_activeVehicle.toolIndicators) : []
                        Loader {
                            anchors.top:    parent.top
                            anchors.bottom: parent.bottom
                            source:         modelData
                            visible:        item ? item.showIndicator : false
                        }
                    }

                    // Messages + arming / health (stock main status page)
                    IndicatorTile {
                        id:             bellTile
                        iconSource:     "/iteragri/icons/bell.svg"
                        available:      true
                        value:          ""
                        caption:        ""
                        badge:          _activeVehicle ? _activeVehicle.messageCount : 0
                        accent:         (_activeVehicle && _activeVehicle.messageTypeError) ? IteragriTheme.red
                                            : ((_activeVehicle && _activeVehicle.messageTypeWarning) ? IteragriTheme.amberDark : IteragriTheme.navy)
                        onClicked:      mainStatusIndicator.dropMainStatusIndicator()

                        // Stock status indicator: kept (hidden) for its drop-down pages
                        // (arm/disarm, health checks, vehicle messages, manual connect).
                        MainStatusIndicator {
                            id:                 mainStatusIndicator
                            objectName:         "toolbar_mainStatusIndicator"
                            anchors.centerIn:   parent
                            height:             parent.height
                            opacity:            0
                            enabled:            false
                        }
                    }
                }
            }
        }
    }

    // ITERAGRI: long data strip under the toolbar
    FlyDataStrip {
        id:                 dataStrip
        anchors.left:       parent.left
        anchors.right:      parent.right
        anchors.top:        parent.top
        anchors.topMargin:  control._barHeight + control._stripMargin
        anchors.leftMargin: control._stripMargin
        anchors.rightMargin: control._stripMargin
    }

    Component {
        id: gpsIndicatorPage

        GPSIndicatorPage { }
    }

    // ITERAGRI: helpers
    function _gpsLockText(lock) {
        switch (lock) {
        case 6:  return qsTr("RTK Fix")
        case 5:  return qsTr("RTK Float")
        case 4:  return qsTr("DGPS")
        case 3:  return qsTr("3D Fix")
        case 2:  return qsTr("2D Fix")
        default: return qsTr("No Fix")
        }
    }

    /// 12.6 -> "12,6" (Indonesian decimal comma)
    function _decimal(value, decimals) {
        return Number(value).toLocaleString(Qt.locale("id_ID"), "f", decimals)
    }

    function _barsForPercent(pct) {
        if (pct >= 90) return 4
        if (pct >= 70) return 3
        if (pct >= 40) return 2
        return pct > 0 ? 1 : 0
    }

    function _barsForDbm(dbm) {
        if (dbm > -70) return 4
        if (dbm > -80) return 3
        if (dbm > -90) return 2
        return 1
    }

    function _rcText(rssi) {
        if (rssi >= 70) return qsTr("Sinyal baik")
        if (rssi >= 40) return qsTr("Sinyal sedang")
        return qsTr("Sinyal lemah")
    }

    /// Stock vehicle indicators minus the ones shown as fixed tiles above
    function _extraIndicators(urls) {
        // + MultiVehicleSelector ("✈ Vehicle 2"): the drone selector on the left does that
        const replaced = [ "VehicleGPSIndicator.qml", "TelemetryRSSIIndicator.qml", "RCRSSIIndicator.qml", "BatteryIndicator.qml",
                           "MultiVehicleSelector.qml" ]
        let list = []
        for (let i = 0; i < urls.length; i++) {
            const u = urls[i].toString()
            if (!replaced.some(name => u.endsWith(name))) {
                list.push(urls[i])
            }
        }
        return list
    }

    // The guided action message display is outside of the GuidedActionConfirm control so that it doesn't end up as
    // part of the Flickable
    Rectangle {
        id:                         guidedActionMessageDisplay
        anchors.top:                control.bottom
        anchors.topMargin:          _margins
        x:                          control.mapFromItem(guidedActionConfirm.parent, guidedActionConfirm.x, 0).x + (guidedActionConfirm.width - guidedActionMessageDisplay.width) / 2
        width:                      messageLabel.contentWidth + (_margins * 2)
        height:                     messageLabel.contentHeight + (_margins * 2)
        color:                      qgcPal.windowTransparent
        radius:                     ScreenTools.defaultBorderRadius
        visible:                    false       // ITERAGRI: the big round button shows what the action does

        QGCLabel {
            id:         messageLabel
            x:          _margins
            y:          _margins
            width:      ScreenTools.defaultFontPixelWidth * 30
            wrapMode:   Text.WordWrap
            text:       guidedActionConfirm.message
        }

        PropertyAnimation {
            id:         messageOpacityAnimation
            target:     guidedActionMessageDisplay
            property:   "opacity"
            from:       1
            to:         0
            duration:   500
        }

        Timer {
            id:             messageFadeTimer
            interval:       4000
            onTriggered:    messageOpacityAnimation.start()
        }
    }

    ParameterDownloadProgress {
        anchors.left:   parent.left
        anchors.right:  parent.right
        anchors.top:    parent.top
        height:         control._barHeight
    }
}
