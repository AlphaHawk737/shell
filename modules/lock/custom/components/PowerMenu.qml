pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../services"

// Faithful SilentSDDM bottom-right Power Menu:
//   30x30 power button (radius 5) opening upward frosted popup:
//     - Suspend: instant click
//     - Reboot / Power off: 900ms mouse hold OR keyboard 2-step confirm (Enter/Space)
Item {
    id: root

    property bool open: false
    property bool previewMode: false
    property bool lockedOut: false
    property string pendingKeyboardConfirmId: ""

    signal toggleRequested()
    signal closeRequested()
    signal actionTriggered(string label)

    implicitWidth: 30
    implicitHeight: 30

    onOpenChanged: {
        if (!open)
            pendingKeyboardConfirmId = "";
    }

    Timer {
        id: kbConfirmResetTimer
        interval: 4000
        onTriggered: root.pendingKeyboardConfirmId = ""
    }

    Process {
        id: powerProc
        property string activeLabel: ""
        onExited: code => {
            if (code !== 0)
                root.actionTriggered(activeLabel + " failed (code " + code + ")");
            activeLabel = "";
        }
    }

    function executeAction(label: string, cmd: var): void {
        pendingKeyboardConfirmId = "";
        kbConfirmResetTimer.stop();
        root.closeRequested();
        if (previewMode) {
            actionTriggered(label + " (preview only)");
            return;
        }
        if (powerProc.running)
            return;
        powerProc.activeLabel = label;
        powerProc.command = cmd;
        powerProc.running = true;
    }

    Rectangle {
        id: popup
        anchors.bottom: triggerBtn.top
        anchors.bottomMargin: 8
        anchors.right: triggerBtn.right
        width: 196
        height: menuCol.implicitHeight + 10
        radius: 10
        color: Qt.rgba(0.055, 0.067, 0.090, 0.72)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.24)
        clip: true

        opacity: root.open ? 1.0 : 0.0
        scale: root.open ? 1.0 : 0.94
        transformOrigin: Item.BottomRight
        visible: opacity > 0.01

        transform: Translate {
            y: root.open ? 0 : 10
            Behavior on y {
                NumberAnimation { duration: 280; easing.type: Easing.OutQuint }
            }
        }

        Behavior on opacity {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            NumberAnimation { duration: 280; easing.type: Easing.OutQuint }
        }

        ColumnLayout {
            id: menuCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 5
            spacing: 2

            Repeater {
                model: [
                    { id: "suspend", label: "Suspend", requiresHold: false, cmd: ["systemctl", "suspend"] },
                    { id: "reboot", label: "Reboot", requiresHold: true, cmd: ["systemctl", "reboot"] },
                    { id: "poweroff", label: "Power off", requiresHold: true, cmd: ["systemctl", "poweroff"] }
                ]

                delegate: Rectangle {
                    id: rowRect
                    required property var modelData
                    required property int index

                    property real holdProgress: 0.0
                    property bool holding: false
                    readonly property bool isDisabled: root.lockedOut && modelData.requiresHold
                    readonly property bool isKbArmed: root.pendingKeyboardConfirmId === modelData.id

                    activeFocusOnTab: root.open && !isDisabled
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: isKbArmed ? ("Confirm " + modelData.label) : modelData.label
                    border.width: activeFocus ? 1.5 : 0
                    border.color: activeFocus ? Theme.primary : "transparent"

                    function handleKeyboardActivate(): void {
                        if (!root.open || isDisabled)
                            return;
                        if (!modelData.requiresHold || isKbArmed) {
                            root.executeAction(modelData.label, modelData.cmd);
                        } else {
                            root.pendingKeyboardConfirmId = modelData.id;
                            kbConfirmResetTimer.restart();
                        }
                    }
                    Keys.onReturnPressed: handleKeyboardActivate()
                    Keys.onSpacePressed: handleKeyboardActivate()

                    Connections {
                        target: root
                        function onOpenChanged(): void {
                            if (!root.open)
                                rowRect.cancelHold();
                        }
                    }

                    Layout.fillWidth: true
                    height: 30
                    radius: 6
                    clip: true
                    color: (!isDisabled && itemMouse.containsMouse)
                        ? (modelData.id === "poweroff"
                            ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.18)
                            : Qt.rgba(1, 1, 1, 0.16))
                        : "transparent"

                    opacity: root.open ? (isDisabled ? 0.36 : 1.0) : 0.0
                    transform: Translate {
                        y: root.open ? 0 : 6
                        Behavior on y {
                            NumberAnimation { duration: 240 + index * 45; easing.type: Easing.OutQuint }
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: 200 + index * 45; easing.type: Easing.OutCubic }
                    }
                    Behavior on color {
                        ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }

                    // Smooth soft-geometry vibrant fill (NO bottom hairline!)
                    // Rounded right edge + soft feathered leading gradient
                    Item {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.min(parent.width + 18, parent.width * rowRect.holdProgress + (rowRect.holdProgress > 0.005 ? 18 : 0))
                        visible: rowRect.holdProgress > 0.002

                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop {
                                    position: 0.0
                                    color: modelData.id === "poweroff"
                                        ? Qt.rgba(0.68, 0.20, 0.26, 0.56)
                                        : Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.44)
                                }
                                GradientStop {
                                    position: 0.35
                                    color: modelData.id === "poweroff"
                                        ? Qt.rgba(0.76, 0.26, 0.31, 0.52)
                                        : Qt.rgba(0.84, 0.89, 0.96, 0.48)
                                }
                                GradientStop {
                                    position: 0.68
                                    color: modelData.id === "poweroff"
                                        ? Qt.rgba(0.84, 0.34, 0.36, 0.36)
                                        : Qt.rgba(0.95, 0.97, 1.0, 0.34)
                                }
                                GradientStop {
                                    position: 1.0
                                    color: modelData.id === "poweroff"
                                        ? Qt.rgba(0.88, 0.40, 0.40, 0.0)
                                        : Qt.rgba(1.0, 1.0, 1.0, 0.0)
                                }
                            }
                        }
                    }

                    NumberAnimation {
                        id: fillAnim
                        target: rowRect
                        property: "holdProgress"
                        to: 1.0
                        duration: Math.max(80, Math.round((1.0 - rowRect.holdProgress) * 900))
                        easing.type: Easing.Linear
                        onFinished: {
                            if (root.open && !rowRect.isDisabled && rowRect.holding && rowRect.holdProgress >= 0.999) {
                                rowRect.holding = false;
                                rowRect.holdProgress = 0;
                                root.executeAction(modelData.label, modelData.cmd);
                            }
                        }
                    }

                    NumberAnimation {
                        id: drainAnim
                        target: rowRect
                        property: "holdProgress"
                        to: 0.0
                        duration: 280
                        easing.type: Easing.OutCubic
                    }

                    function cancelHold(): void {
                        holding = false;
                        fillAnim.stop();
                        if (holdProgress > 0.001)
                            drainAnim.restart();
                    }

                    Connections {
                        target: root
                        function onOpenChanged(): void {
                            if (!root.open)
                                rowRect.cancelHold();
                        }
                        function onLockedOutChanged(): void {
                            if (root.lockedOut && modelData.requiresHold)
                                rowRect.cancelHold();
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 9
                        spacing: 8

                        Canvas {
                            id: iconCanvas
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                const isRebootFilled = false;
                                ctx.strokeStyle = isRebootFilled
                                    ? "#0d1117"
                                    : (modelData.id === "poweroff" && itemMouse.containsMouse && !rowRect.holding
                                        ? Theme.error.toString()
                                        : "#FFFFFF");
                                ctx.lineWidth = 1.4;
                                ctx.lineCap = "round";
                                ctx.lineJoin = "round";

                                if (modelData.id === "suspend") {
                                    ctx.beginPath();
                                    ctx.arc(7.4, 7.0, 4.6, 0.35 * Math.PI, 1.85 * Math.PI, false);
                                    ctx.arc(9.4, 5.8, 3.6, 1.65 * Math.PI, 0.55 * Math.PI, true);
                                    ctx.closePath();
                                    ctx.stroke();
                                } else if (modelData.id === "reboot") {
                                    ctx.beginPath();
                                    ctx.arc(7, 7, 4.5, 0.2 * Math.PI, 1.75 * Math.PI, false);
                                    ctx.stroke();
                                    ctx.beginPath();
                                    ctx.moveTo(9.0, 2.8);
                                    ctx.lineTo(10.8, 4.0);
                                    ctx.lineTo(9.4, 5.6);
                                    ctx.stroke();
                                } else {
                                    ctx.beginPath();
                                    ctx.arc(7, 7.4, 4.4, -0.32 * Math.PI, 1.32 * Math.PI, false);
                                    ctx.stroke();
                                    ctx.beginPath();
                                    ctx.moveTo(7, 2.0);
                                    ctx.lineTo(7, 6.4);
                                    ctx.stroke();
                                }
                            }

                            Connections {
                                target: itemMouse
                                function onContainsMouseChanged(): void {
                                    iconCanvas.requestPaint();
                                }
                            }
                            Connections {
                                target: rowRect
                                function onHoldingChanged(): void {
                                    iconCanvas.requestPaint();
                                }
                                function onHoldProgressChanged(): void {
                                    if (modelData.id === "reboot")
                                        iconCanvas.requestPaint();
                                }
                            }
                        }

                        // Tracked uppercase RedHatMono labels with directional slide + fade transition
                        Item {
                            id: labelBox
                            Layout.fillWidth: true
                            Layout.preferredHeight: 18
                            implicitHeight: 18
                            clip: true

                            readonly property string idleLabel: modelData.label.toUpperCase()
                            readonly property string hoverLabel: modelData.id === "poweroff"
                                ? "HOLD TO POWER OFF"
                                : "HOLD TO REBOOT"
                            readonly property string holdLabel: modelData.id === "poweroff"
                                ? "POWERING OFF…"
                                : "REBOOTING…"
                            readonly property bool showHoverText: !rowRect.isDisabled && modelData.requiresHold && itemMouse.containsMouse && !rowRect.holding
                            readonly property bool showHoldText: rowRect.holding
                            readonly property bool showIdleText: !showHoverText && !showHoldText

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: labelBox.idleLabel
                                font.family: Theme.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.Medium
                                font.letterSpacing: 1.1
                                color: "#FFFFFF"
                                opacity: labelBox.showIdleText ? 0.96 : 0.0
                                transform: Translate {
                                    y: labelBox.showIdleText ? 0 : -12
                                    Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
                                }
                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: labelBox.hoverLabel
                                font.family: Theme.monoFontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.9
                                color: modelData.id === "poweroff" ? Theme.error : "#FFFFFF"
                                opacity: labelBox.showHoverText ? 1.0 : 0.0
                                scale: labelBox.showHoldText ? 0.96 : 1.0
                                transform: Translate {
                                    y: labelBox.showHoverText ? 0 : (labelBox.showIdleText ? 12 : 0)
                                    Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutQuint } }
                                }
                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }

                            // Hold text: distinct horizontal wipe-reveal + letter-spacing bloom (no vertical flip!)
                            Item {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                height: 18
                                width: labelBox.showHoldText ? parent.width : 0
                                clip: true

                                Behavior on width {
                                    NumberAnimation { duration: 360; easing.type: Easing.OutQuint }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: labelBox.holdLabel
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: labelBox.showHoldText ? 1.5 : 0.3
                                    color: "#FFFFFF"
                                    opacity: labelBox.showHoldText ? 1.0 : 0.0

                                    Behavior on font.letterSpacing {
                                        NumberAnimation { duration: 420; easing.type: Easing.OutQuint }
                                    }
                                    Behavior on opacity {
                                        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on color {
                                        ColorAnimation { duration: 140; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: itemMouse
                        anchors.fill: parent
                        enabled: root.open && !rowRect.isDisabled
                        hoverEnabled: root.open && !rowRect.isDisabled
                        cursorShape: rowRect.isDisabled ? Qt.ForbiddenCursor : Qt.PointingHandCursor

                        onPressed: {
                            if (modelData.requiresHold) {
                                drainAnim.stop();
                                rowRect.holding = true;
                                fillAnim.restart();
                            }
                        }
                        onReleased: {
                            if (modelData.requiresHold)
                                rowRect.cancelHold();
                        }
                        onCanceled: {
                            if (modelData.requiresHold)
                                rowRect.cancelHold();
                        }
                        onExited: {
                            if (modelData.requiresHold)
                                rowRect.cancelHold();
                        }
                        onClicked: {
                            if (!modelData.requiresHold)
                                root.executeAction(modelData.label, modelData.cmd);
                        }
                    }
                }
            }
        }
    }

    // Main 30x30 trigger button (SilentSDDM MenuArea.Power)
    Rectangle {
        id: triggerBtn
        anchors.fill: parent
        radius: 5
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: "Power menu"
        Keys.onReturnPressed: root.toggleRequested()
        Keys.onSpacePressed: root.toggleRequested()
        color: Qt.rgba(0.055, 0.067, 0.090, root.open || triggerMouse.containsMouse || activeFocus ? 0.68 : 0.58)
        border.width: activeFocus ? 1.5 : 1
        border.color: activeFocus ? Theme.primary : Qt.rgba(1, 1, 1, root.open || triggerMouse.containsMouse ? 0.34 : 0.24)
        scale: triggerMouse.pressed ? 0.92 : 1.0

        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Canvas {
            anchors.centerIn: parent
            width: 16
            height: 16
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.strokeStyle = "#FFFFFF";
                ctx.lineWidth = 1.5;
                ctx.lineCap = "round";
                ctx.beginPath();
                ctx.arc(8, 8.5, 4.9, -0.32 * Math.PI, 1.32 * Math.PI, false);
                ctx.stroke();
                ctx.beginPath();
                ctx.moveTo(8, 2.4);
                ctx.lineTo(8, 7.2);
                ctx.stroke();
            }
        }

        MouseArea {
            id: triggerMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleRequested()
        }
    }
}
