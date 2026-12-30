import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls
import QGroundControl.FactControls

import Iteragri.UI

/// Editor of CargoComplexItem in the cargo menu: points A / B or the waypoint list, the action of
/// each point, route height and speed, the settings of the actions in use, and what happens after
/// the last point.
ColumnLayout {
    id:      _root
    spacing: _pad

    required property var  missionItem
    required property real availableWidth

    readonly property int _modeAB: 1

    property real _pad:         ScreenTools.defaultFontPixelWidth
    property int  _rev:         missionItem.pointsRevision
    property bool _ab:          missionItem.routeMode === _modeAB
    property bool _lift:        missionItem.team === 2      ///< multi-lift: the load is set down at the last point
    property int  _count:       missionItem.pointCount
    property var  _mc:          missionItem.masterController ? missionItem.masterController.missionController : null
    property var  _vehicle:     QGroundControl.multiVehicleManager.activeVehicle
    property bool _droneHere:   !!_vehicle && !!_vehicle.coordinate && _vehicle.coordinate.isValid

    readonly property var _deliveries: [
        { value: 1, text: qsTr("Lepas di waypoint"), icon: "release" },
        { value: 2, text: qsTr("Turun lalu lepas"),  icon: "winch-down" },
        { value: 3, text: qsTr("Mendarat"),          icon: "land" },
        { value: 4, text: qsTr("Winch"),             icon: "cargo" }
    ]
    readonly property var _pass: [ { value: 0, text: qsTr("Lewat"), icon: "waypoint" } ]

    function _num(v, d) {
        return (typeof v === "number" && isFinite(v)) ? v.toLocaleString(Qt.locale("id_ID"), "f", d) : "-"
    }
    function _parse(text) {
        // comma or point as decimal separator
        return Number(text.trim().replace(",", "."))
    }
    function _uses(action) { _rev; return !_lift && missionItem.usesAction(action) }
    function _actionText(action) {
        const a = _pass.concat(_deliveries).find(x => x.value === action)
        return a ? a.text : "-"
    }
    function _actionInfo(action) {
        switch (action) {
        case 0: return qsTr("Drone melewati titik ini tanpa berhenti lama.")
        case 1: return qsTr("Hover di tinggi terbang, gripper membuka, muatan jatuh dari situ.")
        case 2: return qsTr("Turun sampai %1 m di atas tanah titik, gripper membuka, naik lagi.").arg(_num(missionItem.releaseHeight.rawValue, 1))
        case 3: return qsTr("Turun sampai menyentuh tanah, gripper membuka, lalu naik lagi. Bila ini titik terakhir dan pilihannya Selesai: drone mendarat dan motor mati, gripper dibuka aplikasi.")
        case 4: return qsTr("Hover %1 m di atas tanah, tali diulur %2 m, muatan lepas, tali digulung, naik lagi.")
                       .arg(_num(missionItem.winchHeight.rawValue, 1)).arg(_num(missionItem.winchLengthM, 1))
        }
        return ""
    }

    component Card: Rectangle {
        default property alias content: cardColumn.data
        property string title
        Layout.fillWidth:       true
        Layout.preferredHeight: cardColumn.implicitHeight + _root._pad * 2
        radius:                 ScreenTools.defaultFontPixelHeight * 0.5
        color:                  IteragriTheme.card
        border.width:           1
        border.color:           IteragriTheme.border

        ColumnLayout {
            id:                 cardColumn
            anchors.left:       parent.left
            anchors.right:      parent.right
            anchors.top:        parent.top
            anchors.margins:    _root._pad
            spacing:            _root._pad * 0.8

            QGCLabel {
                text:       parent.parent.title
                visible:    text !== ""
                font.bold:  true
                color:      IteragriTheme.navy
            }
        }
    }

    component Info: QGCLabel {
        Layout.fillWidth:   true
        wrapMode:           Text.WordWrap
        font.pointSize:     ScreenTools.smallFontPointSize
        color:              IteragriTheme.textMuted
    }

    component Badge: Rectangle {
        property string text
        property bool   strong: true
        implicitWidth:  Math.max(ScreenTools.defaultFontPixelHeight * 1.7, badgeLabel.implicitWidth + 8)
        implicitHeight: ScreenTools.defaultFontPixelHeight * 1.7
        radius:         height / 2
        color:          strong ? IteragriTheme.primary : IteragriTheme.grey
        QGCLabel { id: badgeLabel; anchors.centerIn: parent; text: parent.text; color: "white"; font.bold: true }
    }

    /// number field with unit for one value of a point
    component PointField: RowLayout {
        id: pf
        property string label
        property real   value
        property real   minimum: -1000
        signal entered(real v)
        Layout.fillWidth: true
        QGCLabel { Layout.fillWidth: true; text: pf.label; wrapMode: Text.WordWrap; color: IteragriTheme.navy }
        QGCTextField {
            id:                     field
            Layout.preferredWidth:  ScreenTools.defaultFontPixelWidth * 14
            text:                   _root._num(pf.value, 1)
            inputMethodHints:       Qt.ImhFormattedNumbersOnly
            horizontalAlignment:    TextInput.AlignHCenter
            onEditingFinished: {
                const v = _root._parse(text)
                if (isFinite(v) && v >= pf.minimum) {
                    if (Math.abs(v - pf.value) > 0.04) {
                        pf.entered(v)
                    }
                }
                text = Qt.binding(() => _root._num(pf.value, 1))
            }
        }
        QGCLabel { text: "m"; color: IteragriTheme.textMuted }
    }

    // ================================================================ A and B
    Card {
        visible: _root._ab
        title:   qsTr("Titik A dan B")

        RowLayout {
            Layout.fillWidth: true
            spacing:          _root._pad
            Badge { text: "A" }
            QGCLabel {
                Layout.fillWidth: true
                wrapMode:         Text.WordWrap
                color:            IteragriTheme.navy
                text: {
                    const h = _root._mc ? _root._mc.plannedHomePosition : null
                    return h && h.isValid ? qsTr("Lepas landas: %1, %2").arg(h.latitude.toFixed(6)).arg(h.longitude.toFixed(6)) : qsTr("Belum ada posisi lepas landas")
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing:          _root._pad
            Badge { text: "B"; strong: _root._count > 0 }
            QGCLabel {
                Layout.fillWidth: true
                wrapMode:         Text.WordWrap
                color:            IteragriTheme.navy
                text: {
                    _root._rev
                    if (_root._count === 0) {
                        return missionItem.addMode ? qsTr("Ketuk peta untuk menaruh B") : qsTr("B belum ditentukan")
                    }
                    const c = missionItem.point(0).coordinate
                    return qsTr("Antar ke: %1, %2").arg(c.latitude.toFixed(6)).arg(c.longitude.toFixed(6))
                }
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing:          _root._pad * 0.6
            ShellButton {
                text:       missionItem.addMode ? qsTr("Ketuk peta…") : qsTr("Pilih B di peta")
                iconSource: "/iteragri/icons/map.svg"
                variant:    missionItem.addMode ? "primary" : "secondary"
                onClicked:  missionItem.addMode = !missionItem.addMode
            }
            ShellButton {
                text:       qsTr("B = posisi drone")
                iconSource: "/iteragri/icons/drone.svg"
                variant:    "secondary"
                enabled:    _root._droneHere
                onClicked:  missionItem.addPoint(_root._vehicle.coordinate)
            }
            ShellButton {
                text:       qsTr("Tukar A dan B")
                iconSource: "/iteragri/icons/refresh.svg"
                variant:    "secondary"
                enabled:    _root._count > 0
                onClicked:  missionItem.swapAB()
            }
        }
        Info {
            text: qsTr("A mengikuti tempat drone lepas landas. Setelah drone selesai di B, Tukar A dan B menyiapkan perjalanan kembali.")
        }
    }

    // ================================================================ waypoint list
    Card {
        visible: !_root._ab
        title:   qsTr("Titik rute (%1)").arg(_root._count)

        Info {
            visible: _root._count === 0
            text:    qsTr("Ketuk peta untuk menambah titik. Titik terakhir otomatis menjadi titik antar; aksi tiap titik bisa diubah.")
        }

        Repeater {
            model: _root._ab ? 0 : _root._count

            Rectangle {
                id: row
                required property int index
                property var  pt:   { _root._rev; return missionItem.point(index) }
                property bool _sel: index === missionItem.selectedPoint
                property bool _drop: _root._lift ? index === _root._count - 1 : pt.action > 0
                Layout.fillWidth:       true
                Layout.preferredHeight: rowColumn.implicitHeight + _root._pad * 1.2
                radius:                 ScreenTools.defaultFontPixelHeight * 0.4
                color:                  _sel ? "#e3f3fb" : IteragriTheme.pageBackground
                border.width:           _sel ? 1 : 0
                border.color:           IteragriTheme.brand

                QGCMouseArea {
                    anchors.fill:   parent
                    onClicked:      missionItem.selectedPoint = row._sel ? -1 : row.index
                }

                ColumnLayout {
                    id:                 rowColumn
                    anchors.left:       parent.left
                    anchors.right:      parent.right
                    anchors.top:        parent.top
                    anchors.margins:    _root._pad * 0.6
                    spacing:            _root._pad * 0.7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing:          _root._pad
                        Badge { text: row.index + 1; strong: row._drop }
                        QGCLabel {
                            Layout.fillWidth: true
                            text:             !_root._lift ? _root._actionText(row.pt.action) : (row._drop ? qsTr("Turunkan muatan") : qsTr("Lewat"))
                            font.bold:        row._drop
                            color:            IteragriTheme.navy
                            elide:            Text.ElideRight
                        }
                        QGCLabel { text: qsTr("%1 m").arg(_root._num(row.pt.alt, 0)); color: IteragriTheme.textMuted }
                        QGCColoredImage {
                            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight
                            Layout.preferredHeight: Layout.preferredWidth
                            source:                 row._sel ? "/iteragri/icons/chev-down.svg" : "/iteragri/icons/chev-right.svg"
                            color:                  IteragriTheme.textMuted
                        }
                    }

                    Loader {
                        Layout.fillWidth: true
                        active:           row._sel
                        visible:          active
                        sourceComponent:  ColumnLayout {
                            spacing: _root._pad * 0.7
                            CargoChoice {
                                visible:          !_root._lift
                                Layout.fillWidth: true
                                columns:          5
                                model:            _root._pass.concat(_root._deliveries)
                                current:          row.pt.action
                                onPicked:         (value) => missionItem.setPointAction(row.index, value)
                            }
                            Info { visible: !_root._lift; text: _root._actionInfo(row.pt.action) }
                            PointField {
                                label:     row.pt.altDefault ? qsTr("Tinggi (ikut Tinggi terbang)") : qsTr("Tinggi titik ini")
                                value:     row.pt.alt
                                minimum:   1
                                onEntered: (v) => missionItem.setPointAlt(row.index, v)
                            }
                            PointField {
                                label:     row.pt.groundSource === "terrain" ? qsTr("Tanah terhadap A (terrain)") : qsTr("Tanah terhadap A")
                                value:     row.pt.ground
                                onEntered: (v) => missionItem.setPointGround(row.index, v)
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing:          _root._pad * 0.6
                                ShellButton { text: qsTr("Lebih dulu");  variant: "secondary"; enabled: row.index > 0;                 onClicked: missionItem.shiftPoint(row.index, -1) }
                                ShellButton { text: qsTr("Lebih akhir"); variant: "secondary"; enabled: row.index < _root._count - 1;  onClicked: missionItem.shiftPoint(row.index, 1) }
                                ShellButton {
                                    text:       qsTr("Ikut Tinggi terbang")
                                    variant:    "secondary"
                                    visible:    !row.pt.altDefault
                                    onClicked:  missionItem.setPointAlt(row.index, NaN)
                                }
                                ShellButton { text: qsTr("Hapus"); variant: "danger"; iconSource: "/iteragri/icons/trash.svg"; onClicked: missionItem.removePoint(row.index) }
                            }
                        }
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing:          _root._pad * 0.6
            ShellButton {
                text:       missionItem.addMode ? qsTr("Selesai menambah") : qsTr("Tambah di peta")
                iconSource: missionItem.addMode ? "/iteragri/icons/check.svg" : "/iteragri/icons/plus.svg"
                variant:    missionItem.addMode ? "primary" : "secondary"
                onClicked:  missionItem.addMode = !missionItem.addMode
            }
            ShellButton {
                text:       qsTr("Tambah posisi drone")
                iconSource: "/iteragri/icons/drone.svg"
                variant:    "secondary"
                enabled:    _root._droneHere
                onClicked:  missionItem.addPoint(_root._vehicle.coordinate)
            }
        }
    }

    // ================================================================ delivery (AB)
    Card {
        id:      abCard
        visible: _root._ab && _root._count > 0
        title:   qsTr("Cara antar di B")
        property var pt: { _root._rev; return _root._count > 0 ? missionItem.point(0) : ({ action: 2, ground: 0, groundSource: "" }) }

        CargoChoice {
            visible:          !_root._lift
            Layout.fillWidth: true
            columns:          4
            model:            _root._deliveries
            current:          abCard.pt.action
            onPicked:         (value) => missionItem.setPointAction(0, value)
        }
        Info {
            text: _root._lift ? qsTr("Semua drone turun bersama pelan-pelan. Setelah muatan di tanah dan semua tali kendur, semua gripper membuka bersamaan.")
                              : _root._actionInfo(abCard.pt.action)
        }
        PointField {
            label:     abCard.pt.groundSource === "terrain" ? qsTr("Tanah B terhadap A (terrain)") : qsTr("Tanah B terhadap A")
            value:     abCard.pt.ground
            onEntered: (v) => missionItem.setPointGround(0, v)
        }
    }

    ShellButton {
        Layout.fillWidth:   true
        visible:            _root._count > 0
        enabled:            !missionItem.groundBusy
        text:               missionItem.groundBusy ? qsTr("Mengambil data terrain…") : qsTr("Isi tinggi tanah dari terrain")
        iconSource:         "/iteragri/icons/altitude.svg"
        variant:            "secondary"
        onClicked:          missionItem.fetchGround()
    }
    Info {
        visible: _root._count > 0 && (_root._uses(2) || _root._uses(4))
        text:    qsTr("Tinggi lepas dan tinggi winch dihitung dari tanah titik antar. Data terrain bisa meleset beberapa meter: untuk lepas rendah, ukur atau uji dulu dengan drone.")
    }

    // ================================================================ route
    Card {
        title: qsTr("Rute")
        FactStepper { Layout.fillWidth: true; fact: missionItem.routeAlt }
        FactStepper { Layout.fillWidth: true; fact: missionItem.routeSpeed; visible: !_root._lift }
        FactStepper { Layout.fillWidth: true; fact: missionItem.liftSpeed;  visible: _root._lift }
        FactStepper { Layout.fillWidth: true; fact: missionItem.liftRope;   visible: _root._lift }
        FactStepper { Layout.fillWidth: true; fact: missionItem.releaseHeight; visible: _root._uses(2) }
        FactStepper { Layout.fillWidth: true; fact: missionItem.releaseWait;   visible: _root._uses(1) || _root._uses(2) || _root._uses(4) }
        FactCheckBox {
            Layout.fillWidth: true
            text:             missionItem.vtolHover.shortDescription
            fact:             missionItem.vtolHover
            visible:          missionItem.isVtol
        }
    }

    // ================================================================ winch
    Card {
        title:   qsTr("Winch")
        visible: _root._uses(4)
        FactSegmented { Layout.fillWidth: true; fact: missionItem.winchHook }
        FactStepper   { Layout.fillWidth: true; fact: missionItem.winchHeight }
        FactStepper   { Layout.fillWidth: true; fact: missionItem.winchSlack }
        FactStepper   { Layout.fillWidth: true; fact: missionItem.winchRate }
        ShellButton {
            property real _fcRate: { _root._rev; return QGroundControl.corePlugin.cargo.param(_root._vehicle, "WINCH_RATE_MAX") }
            Layout.fillWidth:   true
            visible:            isFinite(_fcRate) && Math.abs(_fcRate - missionItem.winchRate.rawValue) > 0.01
            text:               qsTr("Pakai kecepatan FC (%1 m/s)").arg(_root._num(_fcRate, 2))
            variant:            "secondary"
            onClicked:          missionItem.winchRate.rawValue = _fcRate
        }
        Info { text: qsTr("Tali diulur %1 m (tinggi hover + kelebihan tali).").arg(_root._num(missionItem.winchLengthM, 1)) }
    }

    // ================================================================ after
    Card {
        title: qsTr("Setelah antar")
        CargoChoice {
            Layout.fillWidth: true
            model: [
                { value: 0, text: qsTr("Pulang ke A"), icon: "home" },
                { value: 1, text: _root._lift ? qsTr("Selesai, mendarat di sekeliling muatan") : missionItem.pointCount > 0 && _root._lastAction() === 3 ? qsTr("Selesai, tetap di darat") : qsTr("Selesai, diam di titik terakhir"), icon: "check-circle" }
            ]
            current:  Number(missionItem.endAction.rawValue)
            onPicked: (value) => missionItem.endAction.rawValue = value
        }
    }
    function _lastAction() { _rev; return _count > 0 ? missionItem.point(_count - 1).action : 0 }

    // ================================================================ problems
    QGCLabel {
        Layout.fillWidth:   true
        wrapMode:           Text.WordWrap
        visible:            missionItem.planError !== "" && _root._count > 0
        color:              IteragriTheme.red
        font.bold:          true
        text:               missionItem.planError
    }
    Repeater {
        model: missionItem.planWarnings
        QGCLabel {
            required property string modelData
            Layout.fillWidth:   true
            wrapMode:           Text.WordWrap
            font.pointSize:     ScreenTools.smallFontPointSize
            color:              IteragriTheme.amberDark
            text:               "● " + modelData
        }
    }
}
