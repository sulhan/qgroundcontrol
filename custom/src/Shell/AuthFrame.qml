import QtQuick
import QtQuick.Layouts

import QGroundControl
import QGroundControl.Controls

import Iteragri.UI

/// Layout of the login / register / forgot-password pages:
/// brand panel on the left (hidden on narrow screens), form card on the right.
Rectangle {
    id:     control
    color:  IteragriTheme.pageBackground

    property string title
    property string subtitle
    default property alias content: formColumn.data

    property bool _wide: width > ScreenTools.defaultFontPixelWidth * 110

    RowLayout {
        anchors.fill:   parent
        spacing:        0

        // ---- brand panel ----
        Rectangle {
            Layout.fillHeight:      true
            Layout.preferredWidth:  control.width * 0.46
            visible:                control._wide
            gradient: Gradient {
                GradientStop { position: 0.0; color: IteragriTheme.primary }
                GradientStop { position: 1.0; color: IteragriTheme.navy }
            }

            ColumnLayout {
                anchors.fill:       parent
                anchors.margins:    ScreenTools.defaultFontPixelWidth * 4
                spacing:            ScreenTools.defaultFontPixelHeight

                RowLayout {
                    spacing: ScreenTools.defaultFontPixelWidth

                    Image {
                        Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 3
                        Layout.preferredHeight: Layout.preferredWidth
                        source:                 "/iteragri/IteragriLogo.svg"
                        sourceSize.width:       width
                        sourceSize.height:      height
                        mipmap:                 true
                    }
                    QGCLabel {
                        text:           "Iteragri"
                        color:          "white"
                        font.bold:      true
                        font.pointSize: ScreenTools.largeFontPointSize * 1.3
                    }
                }

                Item { Layout.fillHeight: true }

                Image {
                    Layout.fillWidth:       true
                    Layout.preferredHeight: width * 9 / 16
                    source:                 "/iteragri/missions/agri.svg"
                    sourceSize.width:       width
                    sourceSize.height:      height
                    fillMode:               Image.PreserveAspectFit
                    mipmap:                 true
                    opacity:                0.95
                }

                QGCLabel {
                    Layout.fillWidth:   true
                    text:               qsTr("Ground control untuk drone semprot, cargo, pembersih kaca dan pemetaan koridor.")
                    color:              "white"
                    wrapMode:           Text.WordWrap
                    font.pointSize:     ScreenTools.mediumFontPointSize
                }

                Item { Layout.fillHeight: true }

                QGCLabel {
                    text:           qsTr("Iteragri · berbasis QGroundControl")
                    color:          Qt.rgba(1, 1, 1, 0.7)
                    font.pointSize: ScreenTools.smallFontPointSize
                }
            }
        }

        // ---- form ----
        Item {
            Layout.fillWidth:   true
            Layout.fillHeight:  true

            QGCFlickable {
                anchors.fill:       parent
                contentHeight:      Math.max(height, card.height + ScreenTools.defaultFontPixelHeight * 4)
                flickableDirection: Flickable.VerticalFlick

                Rectangle {
                    id:                 card
                    anchors.horizontalCenter: parent.horizontalCenter
                    y:                  Math.max(ScreenTools.defaultFontPixelHeight * 2, (parent.height - height) / 2)
                    width:              Math.min(parent.width - ScreenTools.defaultFontPixelWidth * 4, ScreenTools.defaultFontPixelWidth * 52)
                    height:             cardColumn.implicitHeight + ScreenTools.defaultFontPixelHeight * 3
                    radius:             ScreenTools.defaultFontPixelHeight * 0.8
                    color:              IteragriTheme.card
                    border.width:       1
                    border.color:       IteragriTheme.border

                    ColumnLayout {
                        id:                 cardColumn
                        anchors.left:       parent.left
                        anchors.right:      parent.right
                        anchors.top:        parent.top
                        anchors.margins:    ScreenTools.defaultFontPixelWidth * 3
                        anchors.topMargin:  ScreenTools.defaultFontPixelHeight * 1.5
                        spacing:            ScreenTools.defaultFontPixelHeight * 0.9

                        // logo on narrow screens
                        Image {
                            Layout.alignment:       Qt.AlignHCenter
                            Layout.preferredWidth:  ScreenTools.defaultFontPixelHeight * 3.5
                            Layout.preferredHeight: Layout.preferredWidth
                            source:                 "/iteragri/IteragriLogo.svg"
                            sourceSize.width:       width
                            sourceSize.height:      height
                            mipmap:                 true
                            visible:                !control._wide
                        }

                        ColumnLayout {
                            spacing: ScreenTools.defaultFontPixelHeight * 0.2
                            QGCLabel {
                                text:           control.title
                                font.bold:      true
                                font.pointSize: ScreenTools.largeFontPointSize * 1.2
                                color:          IteragriTheme.navy
                            }
                            QGCLabel {
                                Layout.fillWidth:   true
                                text:               control.subtitle
                                wrapMode:           Text.WordWrap
                                color:              IteragriTheme.textMuted
                                visible:            text !== ""
                            }
                        }

                        ColumnLayout {
                            id:                 formColumn
                            Layout.fillWidth:   true
                            spacing:            ScreenTools.defaultFontPixelHeight * 0.9
                        }
                    }
                }
            }
        }
    }
}
