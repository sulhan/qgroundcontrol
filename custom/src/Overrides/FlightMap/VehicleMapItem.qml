import QtQuick
import QtLocation
import QtPositioning

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Marker for displaying a vehicle location on the map
///
/// ITERAGRI: copy of QGC's VehicleMapItem (Stable_V5.1) with a marker in the drone's own colour
/// (DroneUtil.colorFor) instead of the red arrow image, and a "Drone N" label in the same colour.
/// The active drone is drawn opaque with a white ring, the others slightly transparent. The
/// same colour is used for the drone's plan on the map (PlanMapItems / MissionLineView), its
/// badge in the drone list, the fleet panel and the multi-drone panel. Properties are unchanged.
MapQuickItem {
    id: _root

    property var    vehicle                                                         /// Vehicle object
    property var    map
    property double heading:        vehicle ? vehicle.heading.value : Number.NaN    ///< Vehicle heading, NAN for none
    property real   size:           ScreenTools.defaultFontPixelHeight * 3          /// Default size for icon, most usage overrides this

    anchorPoint.x:  vehicleItem.width  / 2
    anchorPoint.y:  vehicleItem.height / 2
    visible:        coordinate.isValid

    property var    _activeVehicle: QGroundControl.multiVehicleManager.activeVehicle
    property var    _map:           map
    property bool   _multiVehicle:  QGroundControl.multiVehicleManager.vehicles.count > 1
    property bool   _isActive:      vehicle === _activeVehicle
    property color  _color:         vehicle ? DroneUtil.colorFor(vehicle.id) : "#1E88E5"    // ITERAGRI

    sourceItem: Item {
        id:         vehicleItem
        width:      vehicleIcon.width
        height:     vehicleIcon.height
        opacity:    _root._isActive ? 1.0 : 0.8     // ITERAGRI: was 0.5, others must stay readable

        Repeater {
            model: vehicle ? vehicle.gimbalController.gimbals : []

            Item {
                id:                           canvasItem
                anchors.centerIn:             vehicleItem
                width:                        vehicleItem.width * 2
                height:                       vehicleItem.height * 2
                property var gimbalYaw:       object.absoluteYaw.rawValue
                rotation:                     gimbalYaw + 180
                onGimbalYawChanged:           canvas.requestPaint()
                visible:                      vehicle && !isNaN(gimbalYaw) && QGroundControl.settingsManager.gimbalControllerSettings.showAzimuthIndicatorOnMap.rawValue
                opacity:                      object === vehicle.gimbalController.activeGimbal ? 1.0 : 0.4

                Canvas {
                    id:                           canvas
                    anchors.centerIn:             canvasItem
                    anchors.verticalCenterOffset: vehicleItem.width
                    width:                        vehicleItem.width
                    height:                       vehicleItem.height

                    onPaint:                      paintHeading()

                    function paintHeading() {
                        var context = getContext("2d")
                        context.clearRect(0, 0, vehicleIcon.width, vehicleIcon.height);

                        var centerX = canvas.width / 2;
                        var centerY = canvas.height / 2;
                        var length = canvas.height * 1.3
                        var width = canvas.width * 0.6

                        var point1 = [centerX - width , centerY + canvas.height * 0.6]
                        var point2 = [centerX, centerY - canvas.height * 0.5]
                        var point3 = [centerX + width , centerY + canvas.height * 0.6]
                        var point4 = [centerX, centerY + canvas.height * 0.2]

                        // Draw the arrow
                        context.save();
                        context.globalAlpha = 0.9;
                        context.beginPath();
                        context.moveTo(centerX, centerY + canvas.height * 0.2);
                        context.lineTo(point1[0], point1[1]);
                        context.lineTo(point2[0], point2[1]);
                        context.lineTo(point3[0], point3[1]);
                        context.lineTo(point4[0], point4[1]);
                        context.closePath();

                        const gradient = context.createLinearGradient(canvas.width / 2, canvas.height , canvas.width / 2, 0);
                        gradient.addColorStop(0.3, Qt.rgba(255,255,255,0));
                        gradient.addColorStop(0.5, Qt.rgba(255,255,255,0.5));
                        gradient.addColorStop(1, qgcPal.mapIndicator);

                        context.fillStyle = gradient;
                        context.fill();
                        context.restore();
                    }
                }
            }
        }

        // ITERAGRI: ring under the active drone
        Rectangle {
            anchors.centerIn:   vehicleIcon
            width:              vehicleIcon.width * 1.05
            height:             width
            radius:             width / 2
            color:              Qt.rgba(1, 1, 1, 0.25)
            border.color:       "white"
            border.width:       Math.max(2, width * 0.05)
            visible:            _root._isActive && _root._multiVehicle
        }

        // ITERAGRI: arrow in the drone colour (was Image { source: vehicle.vehicleImageOpaque })
        Canvas {
            id:                 vehicleIcon
            width:              _root.size
            height:             _root.size
            antialiasing:       true

            property color fillColor: _root._color
            onFillColorChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                ctx.reset()
                ctx.lineJoin = "round"
                ctx.beginPath()
                ctx.moveTo(w * 0.50, h * 0.06)      // nose
                ctx.lineTo(w * 0.86, h * 0.90)
                ctx.lineTo(w * 0.50, h * 0.70)
                ctx.lineTo(w * 0.14, h * 0.90)
                ctx.closePath()
                ctx.lineWidth   = Math.max(3, w * 0.11)
                ctx.strokeStyle = "rgba(0, 0, 0, 0.35)"   // dark halo: readable on light imagery
                ctx.stroke()
                ctx.lineWidth   = Math.max(2, w * 0.06)
                ctx.strokeStyle = "white"
                ctx.stroke()
                ctx.fillStyle   = fillColor
                ctx.fill()
            }

            transform: Rotation {
                origin.x:       vehicleIcon.width  / 2
                origin.y:       vehicleIcon.height / 2
                angle:          isNaN(heading) ? 0 : heading
            }
        }

        // ITERAGRI: "Drone N" pill in the drone colour (was QGCMapLabel "Vehicle N")
        Rectangle {
            id:                         vehicleLabel
            anchors.top:                parent.bottom
            anchors.topMargin:          2
            anchors.horizontalCenter:   parent.horizontalCenter
            width:                      labelText.implicitWidth + ScreenTools.defaultFontPixelWidth
            height:                     labelText.implicitHeight + 2
            radius:                     height / 2
            color:                      _root._color
            border.color:               "white"
            border.width:               1
            visible:                    _root._multiVehicle && vehicle

            QGCLabel {
                id:                 labelText
                anchors.centerIn:   parent
                text:               vehicle ? qsTr("Drone %1").arg(vehicle.id) : ""
                font.pointSize:     ScreenTools.smallFontPointSize
                font.bold:          true
                color:              vehicle ? DroneUtil.textColorFor(vehicle.id) : "white"
            }
        }
    }

    QGCPalette { id: qgcPal }
}
