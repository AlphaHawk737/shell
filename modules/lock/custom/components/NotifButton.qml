pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import "../services"

// Minimal 30px-tall SilentSDDM-matching notification toggle button
Item {
    id: root

    property bool panelOpen: false
    property bool suspended: false
    property int count: LockNotifs.badgeCount

    signal clicked()

    implicitWidth: (count > 0 || LockNotifs.muted) ? row.implicitWidth + 18 : 30
    implicitHeight: 30

    Behavior on implicitWidth {
        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
    }

    Rectangle {
        anchors.fill: parent
        radius: 10
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: "Notifications" + (root.count > 0 ? (" (" + root.count + ")") : "")
        Keys.onReturnPressed: root.clicked()
        Keys.onSpacePressed: root.clicked()
        color: Qt.rgba(0.055, 0.067, 0.090, root.panelOpen || mouse.containsMouse || activeFocus ? 0.68 : 0.58)
        border.width: activeFocus ? 1.5 : 1
        border.color: activeFocus ? Theme.primary : Qt.rgba(1, 1, 1, root.panelOpen || mouse.containsMouse ? 0.34 : 0.24)
        scale: mouse.pressed ? 0.94 : 1.0

        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 6

            Canvas {
                id: bellCanvas
                Layout.preferredWidth: 15
                Layout.preferredHeight: 15
                transformOrigin: Item.Top
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    ctx.strokeStyle = "#ffffff";
                    ctx.lineWidth = 1.4;
                    ctx.lineCap = "round";
                    ctx.lineJoin = "round";
                    ctx.beginPath();
                    ctx.moveTo(7.5, 2.0);
                    ctx.arc(7.5, 5.8, 3.5, Math.PI, 0, false);
                    ctx.lineTo(11.3, 9.8);
                    ctx.lineTo(12.2, 11.2);
                    ctx.lineTo(2.8, 11.2);
                    ctx.lineTo(3.7, 9.8);
                    ctx.lineTo(4.0, 5.8);
                    ctx.stroke();
                    ctx.beginPath();
                    ctx.arc(7.5, 12.1, 1.2, 0, Math.PI, false);
                    ctx.stroke();
                }

                SequentialAnimation {
                    id: ringAnim
                    NumberAnimation { target: bellCanvas; property: "rotation"; to: 14; duration: 75; easing.type: Easing.OutQuad }
                    NumberAnimation { target: bellCanvas; property: "rotation"; to: -12; duration: 90; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: bellCanvas; property: "rotation"; to: 7; duration: 80; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: bellCanvas; property: "rotation"; to: 0; duration: 110; easing.type: Easing.OutCubic }
                }
            }

            Text {
                visible: root.count > 0 && !LockNotifs.muted
                text: String(root.count)
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: "#FFFFFF"
            }

            // Tiny subtle dot when DND / muted is active
            Rectangle {
                visible: LockNotifs.muted
                Layout.preferredWidth: 5
                Layout.preferredHeight: 5
                radius: 2.5
                color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.85)
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: ringAnim.restart()
            onClicked: root.clicked()
        }
    }
}
