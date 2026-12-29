import QtQuick
import QtQuick.Layouts
import "../services"

// Restrained, SilentSDDM-matching notification drawer (safe & important alerts only)
// Features: per-item dismiss, scrollable list with subtle scrollbar, DND mute toggle.
Item {
    id: root

    property bool open: false

    readonly property int maxPanelHeight: 380
    width: 316
    height: Math.min(maxPanelHeight, Math.max(126, headerCol.implicitHeight + listCol.implicitHeight + 40))

    opacity: open ? 1 : 0
    scale: open ? 1 : 0.94
    transformOrigin: Item.TopRight
    visible: opacity > 0.01

    transform: Translate {
        y: root.open ? 0 : -12
        Behavior on y {
            NumberAnimation { duration: 300; easing.type: Easing.OutQuint }
        }
    }

    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutQuint } }
    Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutQuint } }

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: Qt.rgba(0.055, 0.067, 0.090, 0.86)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.20)
        clip: true

        ColumnLayout {
            id: headerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                ColumnLayout {
                    spacing: 1

                    Text {
                        text: "Notifications"
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: "#FFFFFF"
                    }

                    Row {
                        spacing: 4
                        Canvas {
                            width: 9; height: 9
                            anchors.verticalCenter: parent.verticalCenter
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                ctx.strokeStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.9).toString();
                                ctx.lineWidth = 1.1;
                                ctx.beginPath();
                                ctx.moveTo(4.5, 0.8);
                                ctx.lineTo(8.0, 2.2);
                                ctx.lineTo(7.4, 5.6);
                                ctx.lineTo(4.5, 8.2);
                                ctx.lineTo(1.6, 5.6);
                                ctx.lineTo(1.0, 2.2);
                                ctx.closePath();
                                ctx.stroke();
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "PRIVACY FILTER ACTIVE"
                            font.family: Theme.monoFontFamily
                            font.pixelSize: 9
                            font.weight: Font.Medium
                            font.letterSpacing: 0.7
                            color: Qt.rgba(1, 1, 1, 0.54)
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // DND / Mute toggle pill (explicit Layout sizing prevents overlap with Clear!)
                Rectangle {
                    implicitWidth: dndLbl.implicitWidth + 14
                    Layout.preferredWidth: dndLbl.implicitWidth + 14
                    Layout.preferredHeight: 20
                    radius: 5
                    color: LockNotifs.muted
                        ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.28)
                        : Qt.rgba(1, 1, 1, dndMouse.containsMouse ? 0.18 : 0.10)
                    border.width: 1
                    border.color: LockNotifs.muted
                        ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.55)
                        : "transparent"

                    Behavior on color { ColorAnimation { duration: 150 } }
                    Behavior on Layout.preferredWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    Text {
                        id: dndLbl
                        anchors.centerIn: parent
                        text: LockNotifs.muted ? "MUTED" : "DND"
                        font.family: Theme.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.Medium
                        font.letterSpacing: 0.6
                        color: LockNotifs.muted ? Theme.error : Qt.rgba(1, 1, 1, 0.78)
                    }

                    MouseArea {
                        id: dndMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LockNotifs.muted = !LockNotifs.muted
                    }
                }

                Item { Layout.preferredWidth: 4 }

                Text {
                    visible: LockNotifs.visibleCount > 0 || (Theme.showRedactedPrivateCount && LockNotifs.hiddenPrivateCount > 0)
                    text: "Clear"
                    Layout.alignment: Qt.AlignVCenter
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: clearMouse.containsMouse ? "#FFFFFF" : Qt.rgba(1, 1, 1, 0.65)

                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        anchors.margins: -5
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LockNotifs.dismissAll()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.rgba(1, 1, 1, 0.12)
            }
        }

        // Scrollable notification list
        Flickable {
            id: flick
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: headerCol.bottom
            anchors.bottom: parent.bottom
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 8
            anchors.bottomMargin: 14
            contentHeight: listCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: listCol
                width: flick.width - (scrollBar.visible ? 8 : 0)
                spacing: 8

                Repeater {
                    model: LockNotifs.items

                    delegate: Rectangle {
                        id: notifCard
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        implicitHeight: itemCol.implicitHeight + 16
                        radius: 8
                        color: modelData.critical
                            ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.28)
                            : Qt.rgba(1, 1, 1, cardHover.containsMouse ? 0.16 : 0.12)
                        opacity: root.open ? 1 : 0

                        MouseArea {
                            id: cardHover
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                        }

                        transform: Translate {
                            y: root.open ? 0 : 8
                            Behavior on y {
                                NumberAnimation {
                                    duration: 280 + Math.min(index, 4) * 55
                                    easing.type: Easing.OutQuint
                                }
                            }
                        }

                        Behavior on opacity {
                            NumberAnimation {
                                duration: 240 + Math.min(index, 4) * 55
                                easing.type: Easing.OutCubic
                            }
                        }
                        Behavior on color { ColorAnimation { duration: 150 } }

                        ColumnLayout {
                            id: itemCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: 10
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Text {
                                    text: modelData.app
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: modelData.critical ? Theme.error : Qt.rgba(1, 1, 1, 0.85)
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: modelData.time
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: Qt.rgba(1, 1, 1, 0.55)
                                }

                                Rectangle {
                                    width: 16
                                    height: 16
                                    radius: 8
                                    color: dismissMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.24) : "transparent"
                                    opacity: cardHover.containsMouse || dismissMouse.containsMouse ? 1.0 : 0.42
                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                    Behavior on color { ColorAnimation { duration: 140 } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "×"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: "#FFFFFF"
                                    }

                                    MouseArea {
                                        id: dismissMouse
                                        anchors.fill: parent
                                        anchors.margins: -3
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LockNotifs.dismissItem(modelData.key)
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: modelData.summary
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: "#FFFFFF"
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: modelData.body.length > 0
                                Layout.fillWidth: true
                                text: modelData.body
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Qt.rgba(1, 1, 1, 0.72)
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Redacted private notifications summary (never leaks names or text)
                Rectangle {
                    visible: Theme.showRedactedPrivateCount && LockNotifs.hiddenPrivateCount > 0
                    Layout.fillWidth: true
                    implicitHeight: privCol.implicitHeight + 16
                    radius: 8
                    color: Qt.rgba(1, 1, 1, 0.11)
                    opacity: root.open ? 1 : 0

                    transform: Translate {
                        y: root.open ? 0 : 10
                        Behavior on y {
                            NumberAnimation { duration: 360; easing.type: Easing.OutQuint }
                        }
                    }
                    Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        id: privCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: 10
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: LockNotifs.hiddenPrivateCount + (LockNotifs.hiddenPrivateCount === 1
                                    ? " private alert hidden"
                                    : " private alerts hidden")
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: "#FFFFFF"
                            }

                            Rectangle {
                                width: 16
                                height: 16
                                radius: 8
                                color: privDismissMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.24) : "transparent"
                                opacity: privDismissMouse.containsMouse ? 1.0 : 0.45
                                Behavior on opacity { NumberAnimation { duration: 140 } }
                                Behavior on color { ColorAnimation { duration: 140 } }

                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: "#FFFFFF"
                                }

                                MouseArea {
                                    id: privDismissMouse
                                    anchors.fill: parent
                                    anchors.margins: -3
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: LockNotifs.dismissPrivateSummary()
                                }
                            }
                        }

                        Text {
                            text: "Unlock to view details"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Qt.rgba(1, 1, 1, 0.58)
                        }
                    }
                }

                Item {
                    visible: LockNotifs.visibleCount === 0 && (!Theme.showRedactedPrivateCount || LockNotifs.hiddenPrivateCount === 0)
                    Layout.fillWidth: true
                    implicitHeight: 38

                    Text {
                        anchors.centerIn: parent
                        text: LockNotifs.muted ? "Notifications muted" : "No important alerts"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Qt.rgba(1, 1, 1, 0.55)
                    }
                }
            }

            // Minimal subtle scrollbar (visible only when content overflows)
            Rectangle {
                id: scrollBar
                visible: flick.contentHeight > flick.height
                anchors.right: parent.right
                width: 3
                radius: 1.5
                y: flick.height * (flick.contentY / Math.max(1, flick.contentHeight))
                height: Math.max(24, flick.height * (flick.height / Math.max(1, flick.contentHeight)))
                color: Qt.rgba(1, 1, 1, 0.34)
            }
        }
    }
}
