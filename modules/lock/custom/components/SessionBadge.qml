pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "../services"

// Dynamic Wayland session indicator/switcher (cold-boot greeterMode only).
// Properly parses /usr/share/wayland-sessions/*.desktop using Python configparser + shlex.
Item {
    id: root

    property bool active: false
    property var sessions: []
    property int currentIndex: 0
    property string selectedId: ""
    readonly property bool hasMultipleCompositors: sessions.length > 1
    readonly property var currentSession: sessions.length > 0
        ? sessions[currentIndex % sessions.length]
        : ({ id: "hyprland", label: "Hyprland", argv: ["/usr/bin/start-hyprland"], desktop: "Hyprland" })
    readonly property string currentLabel: currentSession.label || "Hyprland"
    readonly property var currentArgv: Array.isArray(currentSession.argv) && currentSession.argv.length > 0
        ? currentSession.argv
        : ["/usr/bin/start-hyprland"]
    readonly property string currentDesktop: currentSession.desktop || "Hyprland"

    visible: hasMultipleCompositors && opacity > 0.01
    implicitWidth: sessionLbl.implicitWidth + 24
    implicitHeight: 30

    Behavior on implicitWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    function cycleSession(): void {
        if (root.sessions.length > 1) {
            root.currentIndex = (root.currentIndex + 1) % root.sessions.length;
            root.selectedId = root.sessions[root.currentIndex].id;
        }
    }

    Process {
        id: sessionProc
        command: [
            "python3", "-c",
            "import configparser, glob, json, os, re, shlex, shutil\n" +
            "out = []\n" +
            "for path in sorted(glob.glob('/usr/share/wayland-sessions/*.desktop')):\n" +
            "    base = os.path.splitext(os.path.basename(path))[0]\n" +
            "    if base.endswith('-uwsm'): continue\n" +
            "    cp = configparser.ConfigParser(interpolation=None)\n" +
            "    try:\n" +
            "        cp.read(path, encoding='utf-8')\n" +
            "    except Exception:\n" +
            "        continue\n" +
            "    if not cp.has_section('Desktop Entry'): continue\n" +
            "    sec = cp['Desktop Entry']\n" +
            "    if sec.get('Hidden', 'false').lower() == 'true' or sec.get('NoDisplay', 'false').lower() == 'true': continue\n" +
            "    try_exec = sec.get('TryExec', '').strip()\n" +
            "    if try_exec and not shutil.which(try_exec): continue\n" +
            "    raw_exec = sec.get('Exec', '').strip()\n" +
            "    if not raw_exec: continue\n" +
            "    try:\n" +
            "        argv = [re.sub(r'%[fFuUdDnNickvm%]', '', a) for a in shlex.split(raw_exec)]\n" +
            "        argv = [a for a in argv if a]\n" +
            "    except ValueError:\n" +
            "        continue\n" +
            "    if not argv: continue\n" +
            "    name = sec.get('Name', base).strip() or base\n" +
            "    desk = sec.get('DesktopNames', name).strip() or name\n" +
            "    out.append({'id': base, 'label': name, 'argv': argv, 'desktop': desk.rstrip(';')})\n" +
            "print(json.dumps(out))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text);
                    if (!Array.isArray(parsed) || parsed.length === 0)
                        return;
                    root.sessions = parsed;
                    if (root.selectedId) {
                        const found = parsed.findIndex(s => s.id === root.selectedId);
                        if (found >= 0) {
                            root.currentIndex = found;
                            return;
                        }
                    }
                    const hyprIdx = parsed.findIndex(s => String(s.id).toLowerCase() === "hyprland");
                    root.currentIndex = hyprIdx >= 0 ? hyprIdx : 0;
                    root.selectedId = parsed[root.currentIndex].id;
                } catch (e) {}
            }
        }
    }

    Component.onCompleted: {
        if (root.active)
            sessionProc.running = true;
    }

    onActiveChanged: {
        if (active && sessions.length === 0 && !sessionProc.running)
            sessionProc.running = true;
    }

    Rectangle {
        anchors.fill: parent
        radius: 5
        activeFocusOnTab: root.hasMultipleCompositors
        Accessible.role: Accessible.Button
        Accessible.name: "Session: " + root.currentLabel
        Keys.onReturnPressed: root.cycleSession()
        Keys.onSpacePressed: root.cycleSession()
        color: Qt.rgba(0.055, 0.067, 0.090, hoverArea.containsMouse || activeFocus ? 0.68 : 0.58)
        border.width: activeFocus ? 1.5 : 1
        border.color: activeFocus ? Theme.primary : Qt.rgba(1, 1, 1, hoverArea.containsMouse ? 0.34 : 0.24)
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
            onClicked: root.cycleSession()
        }
    }
}
