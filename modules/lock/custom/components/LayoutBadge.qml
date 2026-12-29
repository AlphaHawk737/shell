import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../services"

// Faithful SilentSDDM MenuArea.Layout indicator/switcher.
// Hidden automatically when only 1 keyboard layout is configured.
// Placed next to the bottom-right PowerMenu on the unlock screen.
Item {
    id: root

    property bool active: false
    property string keyboardName: ""
    property var layouts: []
    property string activeLayoutLabel: "US"
    readonly property bool hasMultipleLayouts: layouts.length > 1

    visible: hasMultipleLayouts && opacity > 0.01
    implicitWidth: pillRow.implicitWidth + 18
    implicitHeight: 30

    function shortCode(name: string): string {
        const s = String(name || "").trim();
        if (!s)
            return "??";
        const paren = s.match(/\(([^)]+)\)/);
        if (paren && paren[1].length <= 3)
            return paren[1].toUpperCase();
        return s.slice(0, 2).toUpperCase();
    }

    Process {
        id: kbQuery
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    const kbs = data.keyboards || [];
                    // Prefer the primary internal keyboard if present
                    const kb = kbs.find(k => String(k.name).includes("translated")) || kbs[0];
                    if (!kb)
                        return;
                    root.keyboardName = String(kb.name || "");
                    const rawLayouts = String(kb.layout || "").split(",").map(x => x.trim()).filter(Boolean);
                    root.layouts = rawLayouts;
                    root.activeLayoutLabel = root.shortCode(kb.active_keymap || rawLayouts[0] || "US");
                } catch (e) {}
            }
        }
    }

    Timer {
        interval: 1500
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: {
            if (!kbQuery.running)
                kbQuery.running = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 5
        color: Qt.rgba(0.055, 0.067, 0.090, mouse.containsMouse ? 0.62 : 0.42)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, mouse.containsMouse ? 0.34 : 0.22)
        scale: mouse.pressed ? 0.94 : 1.0

        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: 5

            Canvas {
                Layout.preferredWidth: 13
                Layout.preferredHeight: 13
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    ctx.strokeStyle = "#FFFFFF";
                    ctx.lineWidth = 1.2;
                    ctx.beginPath();
                    ctx.arc(6.5, 6.5, 5, 0, Math.PI * 2, false);
                    ctx.stroke();
                    ctx.beginPath();
                    ctx.ellipse(3.8, 1.5, 5.4, 10);
                    ctx.stroke();
                    ctx.beginPath();
                    ctx.moveTo(1.8, 6.5);
                    ctx.lineTo(11.2, 6.5);
                    ctx.stroke();
                }
            }

            Text {
                text: root.activeLayoutLabel
                font.family: Theme.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Medium
                font.letterSpacing: 0.8
                color: "#FFFFFF"
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (root.keyboardName.length > 0) {
                    Quickshell.execDetached(["hyprctl", "switchxkblayout", root.keyboardName, "next"]);
                    refreshAfterSwitch.restart();
                }
            }
        }

        Timer {
            id: refreshAfterSwitch
            interval: 120
            onTriggered: {
                if (!kbQuery.running)
                    kbQuery.running = true;
            }
        }
    }
}
