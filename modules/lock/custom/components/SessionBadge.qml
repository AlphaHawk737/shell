import QtQuick
import Quickshell.Io
import "../services"

// Dynamic Wayland session indicator/switcher (matches LayoutBadge style).
// Reads /usr/share/wayland-sessions/ and auto-hides when only 1 compositor is installed.
// Automatically appears if a second compositor (e.g. Sway, Niri, Plasma) is installed later.
Item {
    id: root

    property bool active: true
    property var sessions: []
    property int currentIndex: 0
    readonly property bool hasMultipleCompositors: sessions.length > 1
    readonly property var currentSession: sessions.length > 0 ? sessions[currentIndex % sessions.length] : ({ label: "Hyprland", exec: "/usr/bin/start-hyprland", desktop: "Hyprland" })
    readonly property string currentLabel: currentSession.label || "Hyprland"
    readonly property string currentExec: currentSession.exec || "/usr/bin/start-hyprland"
    readonly property string currentDesktop: currentSession.desktop || "Hyprland"

    visible: hasMultipleCompositors && opacity > 0.01
    implicitWidth: sessionLbl.implicitWidth + 24
    implicitHeight: 30

    Process {
        id: sessionProc
        command: [
            "sh", "-c",
            "for f in /usr/share/wayland-sessions/*.desktop; do " +
            "[ -r \"$f\" ] || continue; " +
            "base=$(basename \"$f\" .desktop); " +
            "case \"$base\" in *-uwsm) continue;; esac; " +
            "exec_line=$(grep -m1 '^Exec=' \"$f\" | cut -d= -f2-); " +
            "desk=$(grep -m1 '^DesktopNames=' \"$f\" | cut -d= -f2- | cut -d';' -f1); " +
            "name=$(grep -m1 '^Name=' \"$f\" | cut -d= -f2-); " +
            "printf '%s\\t%s\\t%s\\n' \"${name:-$base}\" \"${exec_line:-/usr/bin/start-hyprland}\" \"${desk:-$base}\"; " +
            "done | sort -u"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").map(s => s.trim()).filter(Boolean);
                const parsed = lines.map(line => {
                    const parts = line.split("\t");
                    const rawName = (parts[0] || "Hyprland").trim();
                    const execCmd = (parts[1] || "/usr/bin/start-hyprland").trim();
                    const desktop = (parts[2] || rawName).trim();
                    return {
                        label: rawName.charAt(0).toUpperCase() + rawName.slice(1),
                        exec: execCmd,
                        desktop: desktop
                    };
                });
                root.sessions = parsed;
                if (root.currentIndex >= parsed.length)
                    root.currentIndex = 0;
            }
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: {
            if (!sessionProc.running)
                sessionProc.running = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 5
        color: Qt.rgba(0.055, 0.067, 0.090, hoverArea.containsMouse ? 0.60 : 0.42)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, hoverArea.containsMouse ? 0.34 : 0.22)
        scale: hoverArea.pressed ? 0.94 : 1.0

        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Text {
            id: sessionLbl
            anchors.centerIn: parent
            text: root.currentLabel
            font.family: Theme.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            color: "#FFFFFF"
        }

        MouseArea {
            id: hoverArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (root.sessions.length > 1)
                    root.currentIndex = (root.currentIndex + 1) % root.sessions.length;
            }
        }
    }
}
