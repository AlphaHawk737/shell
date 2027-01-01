pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import "../services"

// Reactive SilentSDDM-matching battery indicator with dynamic charge-limit threshold notch.
// Reads /sys/class/power_supply/BAT* (capacity, status, charge_control_end_threshold) & AC*/online.
// Auto-hides when no battery is present.
Item {
    id: root

    property bool active: true
    property bool hasBattery: false
    property int capacity: 0
    property int chargeLimit: 100
    property string status: "Unknown"
    property bool acOnline: false

    // Smoothly interpolated values for fluid pixel-by-pixel fill updates
    property real animatedCapacity: capacity
    property real animatedLimit: chargeLimit
    Behavior on animatedCapacity { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }
    Behavior on animatedLimit { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }

    onAnimatedCapacityChanged: batCanvas.requestPaint()
    onAnimatedLimitChanged: batCanvas.requestPaint()
    onStatusChanged: batCanvas.requestPaint()
    onAcOnlineChanged: batCanvas.requestPaint()

    readonly property bool isCharging: status === "Charging"
    readonly property bool isFull: status === "Full"
    readonly property bool isAtLimit: acOnline && !isCharging && (isFull || (chargeLimit < 100 && capacity >= chargeLimit - 1))
    readonly property bool isLow: !isCharging && !acOnline && capacity <= 15
    readonly property bool isCaution: !isCharging && !acOnline && capacity > 15 && capacity <= 30

    readonly property color fillColor: {
        if (isLow) return Theme.error;
        if (isCaution) return "#f5c56b";
        if (isCharging || isAtLimit) return Theme.success;
        return "#FFFFFF";
    }
    onFillColorChanged: batCanvas.requestPaint()

    property bool _probed: false
    property bool pollFast: false

    visible: hasBattery
    implicitWidth: pillRow.implicitWidth + 18
    implicitHeight: 30

    Behavior on implicitWidth { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }

    Process {
        id: batProc
        // Pure shell read builtins (no ls/head/cat subshell forks)
        command: [
            "sh", "-c",
            "bat=''; for d in /sys/class/power_supply/BAT*; do [ -d \"$d\" ] && { bat=\"$d\"; break; }; done; " +
            "[ -n \"$bat\" ] || { printf 'NONE\\n'; exit 0; }; " +
            "cap=0; [ -r \"$bat/capacity\" ] && IFS= read -r cap < \"$bat/capacity\"; " +
            "st=Unknown; [ -r \"$bat/status\" ] && IFS= read -r st < \"$bat/status\"; " +
            "lim=100; [ -r \"$bat/charge_control_end_threshold\" ] && IFS= read -r lim < \"$bat/charge_control_end_threshold\"; " +
            "ac=0; for a in /sys/class/power_supply/AC*/online /sys/class/power_supply/ADP*/online; do [ -r \"$a\" ] && { IFS= read -r ac < \"$a\"; break; }; done; " +
            "printf '%s|%s|%s|%s\\n' \"$cap\" \"$st\" \"$lim\" \"$ac\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root._probed = true;
                const raw = text.trim();
                if (!raw || raw === "NONE") {
                    root.hasBattery = false;
                    return;
                }
                const parts = raw.split("|");
                if (parts.length < 4)
                    return;
                root.hasBattery = true;
                root.capacity = Math.max(0, Math.min(100, parseInt(parts[0], 10) || 0));
                root.status = parts[1].trim();
                const lim = parseInt(parts[2], 10);
                root.chargeLimit = (!isNaN(lim) && lim > 0 && lim <= 100) ? lim : 100;
                root.acOnline = parts[3].trim() === "1";
            }
        }
    }

    Timer {
        interval: root.pollFast ? 10000 : 30000
        repeat: true
        running: root.active && (!root._probed || root.hasBattery)
        triggeredOnStart: true
        onTriggered: {
            if (!batProc.running)
                batProc.running = true;
        }
    }

    Rectangle {
        id: pillBg
        anchors.fill: parent
        radius: 5
        color: Qt.rgba(0.055, 0.067, 0.090, hoverArea.containsMouse ? 0.60 : 0.42)
        border.width: 1
        border.color: root.isLow
            ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.55)
            : Qt.rgba(1, 1, 1, hoverArea.containsMouse ? 0.34 : 0.22)

        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }

        // Subtle pulse only when actively charging or critically low
        SequentialAnimation on opacity {
            running: root.active && (root.isCharging || root.isLow)
            loops: Animation.Infinite
            onRunningChanged: {
                if (!running)
                    pillBg.opacity = 1.0;
            }
            NumberAnimation { to: 0.72; duration: 1200; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
        }

        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            spacing: 6

            // Continuous proportional battery icon with dynamic charge-limit notch
            Canvas {
                id: batCanvas
                Layout.preferredWidth: 22
                Layout.preferredHeight: 12

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);

                    const bodyX = 0.8;
                    const bodyY = 1.2;
                    const bodyW = 17.6;
                    const bodyH = 9.6;

                    // Outer battery shell
                    ctx.strokeStyle = root.isLow
                        ? Theme.error.toString()
                        : "rgba(255,255,255,0.88)";
                    ctx.lineWidth = 1.2;
                    ctx.beginPath();
                    ctx.roundedRect(bodyX, bodyY, bodyW, bodyH, 2.2, 2.2);
                    ctx.stroke();

                    // Positive terminal nub
                    ctx.fillStyle = root.isLow
                        ? Theme.error.toString()
                        : "rgba(255,255,255,0.82)";
                    ctx.beginPath();
                    ctx.roundedRect(bodyX + bodyW + 1.0, bodyY + 2.8, 1.8, 4.0, 0.9, 0.9);
                    ctx.fill();

                    // Continuous inner charge fill (reacts smoothly to every 1% change!)
                    const innerPad = 1.7;
                    const innerMaxW = bodyW - innerPad * 2;
                    const innerH = bodyH - innerPad * 2;
                    const frac = Math.max(0, Math.min(1, root.animatedCapacity / 100));
                    const fillW = Math.max(frac > 0 ? 1.2 : 0, innerMaxW * frac);

                    if (fillW > 0) {
                        ctx.fillStyle = root.fillColor.toString();
                        ctx.beginPath();
                        ctx.roundedRect(bodyX + innerPad, bodyY + innerPad, fillW, innerH, 1.2, 1.2);
                        ctx.fill();
                    }

                    // Dynamic charge_control_end_threshold marker notch (when limit < 100%)
                    if (root.animatedLimit < 99.5) {
                        const limFrac = Math.max(0.05, Math.min(1, root.animatedLimit / 100));
                        const notchX = bodyX + innerPad + innerMaxW * limFrac;
                        ctx.strokeStyle = root.isAtLimit
                            ? "rgba(255,255,255,0.95)"
                            : "rgba(255,255,255,0.68)";
                        ctx.lineWidth = 1.0;
                        ctx.beginPath();
                        ctx.moveTo(notchX, bodyY + 0.8);
                        ctx.lineTo(notchX, bodyY + bodyH - 0.8);
                        ctx.stroke();
                    }

                    // Crisp tiny charging bolt overlay when charging
                    if (root.isCharging) {
                        ctx.fillStyle = "#0d1117";
                        ctx.strokeStyle = "rgba(255,255,255,0.9)";
                        ctx.lineWidth = 0.6;
                        ctx.beginPath();
                        ctx.moveTo(10.6, 2.0);
                        ctx.lineTo(7.4, 6.2);
                        ctx.lineTo(9.8, 6.2);
                        ctx.lineTo(8.6, 10.0);
                        ctx.lineTo(12.0, 5.4);
                        ctx.lineTo(9.6, 5.4);
                        ctx.closePath();
                        ctx.fill();
                        ctx.stroke();
                    }
                }
            }

            Text {
                text: root.capacity + "%"
                font.family: Theme.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Medium
                font.letterSpacing: 0.4
                color: root.isLow ? Theme.error : "#FFFFFF"
            }

            // On hover (when a custom max charge threshold < 100% is active), reveal "/ 80%"
            Text {
                visible: hoverArea.containsMouse && root.chargeLimit < 100
                text: "/ " + root.chargeLimit + "%"
                font.family: Theme.monoFontFamily
                font.pixelSize: 9
                color: Qt.rgba(1, 1, 1, 0.66)
            }
        }

        MouseArea {
            id: hoverArea
            anchors.fill: parent
            hoverEnabled: true
        }
    }
}
