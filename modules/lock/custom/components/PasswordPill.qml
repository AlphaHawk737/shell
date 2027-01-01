pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import "../services"

// Compact SilentSDDM password row:
//   [ 200x30 input (radius 10, white@15%) ]  5px  [ 30x30 arrow btn (radius 10, white@15%->30%) ]
// Combined animation: End-4 Center Spread + Caelestia Morph (slowed down, persistent slot pool).
// ZERO Repeater recreation, ZERO stutter, ZERO re-triggering on existing dots.
Item {
    id: root

    property string passwordText: ""
    property bool verifying: false
    property bool exiting: false
    property bool errorState: false
    property string statusMessage: ""
    property bool capsLockOn: false
    property bool numLockOn: false
    property bool pollLeds: false
    property bool fprintActive: false
    property bool suspended: false
    property int lockoutSeconds: 0
    property string lockoutPrefix: ""
    property bool hardLocked: false
    property bool _clearing: false
    readonly property bool isLockedOut: lockoutSeconds > 0 || hardLocked

    signal submitted(string password)
    signal typing()
    signal escapePressed()

    readonly property int inputWidth: 200
    readonly property int inputHeight: 30
    readonly property int buttonGap: 5
    readonly property int maxVisibleDots: 14
    readonly property int visibleDotCount: Math.min(maxVisibleDots, passwordText.length)

    implicitWidth: inputWidth + buttonGap + inputHeight
    implicitHeight: inputHeight

    function focusInput(): void {
        if (!root.verifying && !root.isLockedOut && !root.exiting)
            hiddenInput.forceActiveFocus();
    }

    function clear(): void {
        _clearing = true;
        hiddenInput.text = "";
        passwordText = "";
        _clearing = false;
    }

    function triggerError(msg: string): void {
        errorState = true;
        statusMessage = msg || "Wrong password";
        shakeAnim.restart();
        errorResetTimer.restart();
        if (!root.isLockedOut && !root.verifying && !root.exiting)
            hiddenInput.forceActiveFocus();
    }

    function formatDuration(secs: int): string {
        if (secs >= 60) {
            const m = Math.floor(secs / 60);
            const s = secs % 60;
            return s > 0 ? (m + "m " + s + "s") : (m + "m");
        }
        return secs + "s";
    }

    function triggerLockout(seconds: int, stageLabel: string): void {
        errorResetTimer.stop();
        clear();
        errorState = true;
        hardLocked = false;
        lockoutSeconds = Math.max(1, seconds || 30);
        lockoutPrefix = stageLabel ? (stageLabel + " · ") : "";
        statusMessage = lockoutPrefix + "retry in " + formatDuration(lockoutSeconds);
        shakeAnim.restart();
        lockoutTimer.restart();
    }

    function triggerHardLock(msg: string): void {
        errorResetTimer.stop();
        lockoutTimer.stop();
        clear();
        errorState = true;
        lockoutSeconds = 0;
        hardLocked = true;
        statusMessage = msg || "Maximum attempts reached";
        shakeAnim.restart();
    }

    Timer {
        id: lockoutTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.lockoutSeconds > 1) {
                root.lockoutSeconds--;
                root.statusMessage = root.lockoutPrefix + "retry in " + root.formatDuration(root.lockoutSeconds);
            } else {
                stop();
                root.lockoutSeconds = 0;
                root.lockoutPrefix = "";
                root.errorState = false;
                root.statusMessage = "";
                hiddenInput.forceActiveFocus();
            }
        }
    }

    // Lightweight LED polling for Caps Lock / Num Lock (pure shell read builtins, zero $(cat) forks)
    Process {
        id: ledProc
        command: ["sh", "-c", "caps=0; num=0; for f in /sys/class/leds/*::capslock/brightness; do [ -r \"$f\" ] && IFS= read -r v < \"$f\" && [ \"$v\" = 1 ] && caps=1; done; for f in /sys/class/leds/*::numlock/brightness; do [ -r \"$f\" ] && IFS= read -r v < \"$f\" && [ \"$v\" = 1 ] && num=1; done; printf '%s %s\\n' \"$caps\" \"$num\""]
        stdout: SplitParser {
            onRead: line => {
                const parts = line.trim().split(" ");
                if (parts.length === 2) {
                    root.capsLockOn = parts[0] === "1";
                    root.numLockOn = parts[1] === "1";
                }
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.pollLeds
        triggeredOnStart: true
        onTriggered: {
            if (!ledProc.running)
                ledProc.running = true;
        }
    }

    Timer {
        id: errorResetTimer
        interval: 2400
        onTriggered: {
            if (!root.isLockedOut) {
                root.errorState = false;
                root.statusMessage = "";
            }
        }
    }

    // Restrained crisp shake on wrong password
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: rowWrap; property: "x"; to: -7; duration: 45; easing.type: Easing.OutQuad }
        NumberAnimation { target: rowWrap; property: "x"; to: 7; duration: 60; easing.type: Easing.InOutQuad }
        NumberAnimation { target: rowWrap; property: "x"; to: -4; duration: 55; easing.type: Easing.InOutQuad }
        NumberAnimation { target: rowWrap; property: "x"; to: 4; duration: 50; easing.type: Easing.InOutQuad }
        NumberAnimation { target: rowWrap; property: "x"; to: 0; duration: 50; easing.type: Easing.OutCubic }
    }

    Row {
        id: rowWrap
        spacing: root.buttonGap

        // Compact 200x30 password input matching SilentSDDM
        Rectangle {
            id: inputBox
            width: root.inputWidth
            height: root.inputHeight
            radius: 10
            clip: true
            color: (root.errorState || root.isLockedOut)
                ? Qt.rgba(0.025, 0.030, 0.042, 0.92)
                : Qt.rgba(0.055, 0.067, 0.090, hiddenInput.activeFocus ? 0.48 : 0.40)
            border.width: 1
            border.color: (root.errorState || root.isLockedOut)
                ? "#ff6b6b"
                : (hiddenInput.activeFocus ? Qt.rgba(1, 1, 1, 0.34) : Qt.rgba(1, 1, 1, 0.22))

            Behavior on color {
                ColorAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
            Behavior on border.color {
                ColorAnimation { duration: 280; easing.type: Easing.OutCubic }
            }

            // Subtle traveling shimmer while verifying / unlocking
            Rectangle {
                id: verifyShimmer
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 84
                visible: root.verifying || root.exiting
                opacity: 0.26
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.5; color: "#ffffff" }
                    GradientStop { position: 1.0; color: "transparent" }
                }

                SequentialAnimation on x {
                    running: (root.verifying || root.exiting) && !root.suspended
                    loops: Animation.Infinite
                    NumberAnimation { from: -84; to: inputBox.width + 12; duration: 1050; easing.type: Easing.InOutQuad }
                }
            }

            // Hidden real TextInput (handles typing + Escape reliably)
            TextInput {
                id: hiddenInput
                anchors.fill: parent
                opacity: 0
                echoMode: TextInput.Password
                enabled: !root.verifying && !root.isLockedOut && !root.exiting
                Accessible.role: Accessible.EditableText
                Accessible.name: "Password input"
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_CapsLock || event.key === Qt.Key_NumLock) {
                        if (root.pollLeds && !ledProc.running)
                            ledProc.running = true;
                    }
                    const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    if (ctrl && (event.key === Qt.Key_Backspace || event.key === Qt.Key_U)) {
                        if (text.length > 0)
                            root.clear();
                        event.accepted = true;
                    }
                }
                onTextChanged: {
                    root.passwordText = text;
                    if (root._clearing)
                        return;
                    if (root.errorState && !root.isLockedOut) {
                        root.errorState = false;
                        root.statusMessage = "";
                    }
                    root.typing();
                }
                onAccepted: {
                    if (text.length > 0 && !root.verifying && !root.isLockedOut && !root.exiting)
                        root.submitted(text);
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onClicked: hiddenInput.forceActiveFocus()
            }

            // Minimal 14px steady lock icon (left anchor)
            Canvas {
                id: lockGlyph
                x: 9
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                opacity: hiddenInput.activeFocus || root.passwordText.length > 0 ? 0.92 : 0.68

                Behavior on opacity {
                    NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    ctx.strokeStyle = "#ffffff";
                    ctx.lineWidth = 1.4;
                    ctx.lineCap = "round";
                    ctx.lineJoin = "round";
                    ctx.beginPath();
                    ctx.arc(7, 5.2, 2.7, Math.PI, 0, false);
                    ctx.lineTo(9.7, 6.8);
                    ctx.moveTo(4.3, 5.2);
                    ctx.lineTo(4.3, 6.8);
                    ctx.stroke();
                    ctx.beginPath();
                    ctx.roundedRect(3.2, 6.8, 7.6, 5.4, 1.5, 1.5);
                    ctx.stroke();
                }
            }

            // Center Spread + Caelestia Morph container (persistent 16-slot pool)
            Item {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 28
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                height: 16
                clip: true

                Row {
                    anchors.centerIn: parent
                    spacing: 0
                    opacity: (root.verifying || root.exiting || root.isLockedOut) ? 0.0 : 1.0
                    visible: opacity > 0.01

                    Behavior on opacity {
                        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }

                    Repeater {
                        model: root.maxVisibleDots

                        delegate: Item {
                            id: slot
                            required property int index
                            readonly property bool active: index < root.visibleDotCount

                            // Gap is baked into slot width (no phantom Row spacing from inactive slots!)
                            width: active ? 10 : 0
                            height: 16
                            clip: false

                            Behavior on width {
                                NumberAnimation { duration: 360; easing.type: Easing.OutQuint }
                            }

                            onActiveChanged: {
                                if (active) {
                                    morphShape.rotation = 45;
                                    morphShape.radius = 1;
                                    morphShape.color = Theme.primary;
                                    morphAnim.restart();
                                } else {
                                    morphAnim.stop();
                                }
                            }

                            // Caelestia Morph: diamond rotates & rounds gently into circle dot
                            Rectangle {
                                id: morphShape
                                anchors.centerIn: parent
                                width: 5.5
                                height: 5.5
                                radius: 1
                                rotation: 45
                                color: Theme.primary
                                opacity: slot.active ? 1.0 : 0.0

                                Behavior on opacity {
                                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                                }

                                SequentialAnimation {
                                    id: morphAnim
                                    PauseAnimation { duration: 190 }
                                    ParallelAnimation {
                                        NumberAnimation { target: morphShape; property: "rotation"; to: 0; duration: 380; easing.type: Easing.OutQuint }
                                        NumberAnimation { target: morphShape; property: "radius"; to: 2.75; duration: 380; easing.type: Easing.OutQuint }
                                        ColorAnimation { target: morphShape; property: "color"; to: "#FFFFFF"; duration: 420; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }

                    // Subtle overflow cue when password exceeds 16 visible dots
                    Text {
                        visible: opacity > 0.01
                        width: root.passwordText.length > root.maxVisibleDots ? 10 : 0
                        horizontalAlignment: Text.AlignRight
                        anchors.verticalCenter: parent.verticalCenter
                        text: "+"
                        font.family: Theme.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Theme.primary
                        opacity: (!root.verifying && !root.exiting && root.passwordText.length > root.maxVisibleDots) ? 0.92 : 0.0
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }

                // Centered placeholder / verifying / fingerprint text (replaces dots cleanly, never overlaps)
                Item {
                    anchors.fill: parent
                    opacity: (root.passwordText.length === 0 || root.verifying || root.exiting || root.isLockedOut) ? 1.0 : 0.0
                    visible: opacity > 0.01

                    Behavior on opacity {
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }

                    Row {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, implicitWidth)
                        spacing: 6

                        Rectangle {
                            visible: root.fprintActive && !root.verifying && !root.exiting && !root.isLockedOut && !root.errorState
                            width: 5
                            height: 5
                            radius: 2.5
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.primary

                            SequentialAnimation on opacity {
                                running: root.fprintActive && !root.verifying && !root.exiting && !root.isLockedOut && !root.errorState && !root.suspended
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.3; duration: 1100; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0; duration: 1100; easing.type: Easing.InOutSine }
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(parent.parent.width - (root.fprintActive && !root.verifying && !root.exiting && !root.isLockedOut && !root.errorState ? 11 : 0), implicitWidth)
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: root.hardLocked
                                ? (root.statusMessage || "Locked")
                                : (root.lockoutSeconds > 0
                                    ? ("Locked (" + root.formatDuration(root.lockoutSeconds) + ")")
                                    : ((root.verifying || root.exiting)
                                        ? "Logging in…"
                                        : ((root.errorState && root.passwordText.length === 0)
                                            ? (root.statusMessage || "Incorrect password")
                                            : (root.fprintActive ? "Password / touch" : "Password"))))
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: (root.isLockedOut || (root.errorState && !root.verifying && !root.exiting && root.passwordText.length === 0))
                                ? Font.Bold
                                : Font.Normal
                            font.letterSpacing: (root.isLockedOut || (root.errorState && !root.verifying && !root.exiting && root.passwordText.length === 0))
                                ? 0.3
                                : 0.0
                            color: (root.isLockedOut || (root.errorState && !root.verifying && !root.exiting && root.passwordText.length === 0))
                                ? "#ffc2be"
                                : Qt.rgba(1, 1, 1, 0.82)

                            Behavior on color {
                                ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }
                        }
                    }
                }
            }
        }

        // Separate 30x30 login arrow button matching SilentSDDM
        Rectangle {
            id: loginBtn
            width: root.inputHeight
            height: root.inputHeight
            radius: 10
            activeFocusOnTab: !root.verifying && !root.isLockedOut && !root.exiting
            Accessible.role: Accessible.Button
            Accessible.name: "Unlock"
            Keys.onReturnPressed: {
                if (btnMouse.enabled)
                    root.submitted(root.passwordText);
            }
            Keys.onSpacePressed: {
                if (btnMouse.enabled)
                    root.submitted(root.passwordText);
            }
            color: Qt.rgba(0.055, 0.067, 0.090, btnMouse.containsMouse || root.passwordText.length > 0 || activeFocus ? 0.68 : 0.58)
            border.width: activeFocus ? 1.5 : 1
            border.color: activeFocus
                ? Theme.primary
                : Qt.rgba(1, 1, 1, btnMouse.containsMouse || root.passwordText.length > 0 ? 0.36 : 0.24)
            scale: btnMouse.pressed ? 0.94 : 1.0

            Behavior on color {
                ColorAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
            }

            Canvas {
                anchors.centerIn: parent
                width: 16
                height: 16
                transform: Translate {
                    x: btnMouse.containsMouse && root.passwordText.length > 0 ? 2 : 0
                    Behavior on x {
                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                    }
                }
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    ctx.strokeStyle = "#ffffff";
                    ctx.lineWidth = 1.6;
                    ctx.lineCap = "round";
                    ctx.lineJoin = "round";
                    ctx.beginPath();
                    ctx.moveTo(3.5, 8);
                    ctx.lineTo(12.5, 8);
                    ctx.moveTo(9, 4.5);
                    ctx.lineTo(12.5, 8);
                    ctx.lineTo(9, 11.5);
                    ctx.stroke();
                }
            }

            MouseArea {
                id: btnMouse
                anchors.fill: parent
                enabled: root.passwordText.length > 0 && !root.verifying && !root.isLockedOut && !root.exiting
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (enabled)
                        root.submitted(root.passwordText);
                }
            }
        }
    }

    // Theme-faithful Caps Lock / Num Lock micro-pills beneath the password row
    // (All error & lockout timer messages live cleanly inside the password box itself — no duplicate text below.)
    Column {
        anchors.top: rowWrap.bottom
        anchors.topMargin: 10
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 6

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6

            // CAPS indicator pill — crisp solid-dark inverted badge with warm amber accent
            Rectangle {
                height: 22
                width: capsRow.implicitWidth + 16
                radius: 6
                color: Qt.rgba(0.047, 0.059, 0.086, 0.88)
                border.width: 1
                border.color: Qt.rgba(0.96, 0.77, 0.42, 0.85)
                opacity: root.capsLockOn ? 1.0 : 0.0
                visible: opacity > 0.01

                transform: Translate {
                    y: root.capsLockOn ? 0 : 4
                    Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
                }
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Row {
                    id: capsRow
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#f5c56b"
                    }

                    Text {
                        text: "CAPS"
                        font.family: Theme.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.3
                        color: "#FFFFFF"
                    }
                }
            }

            // NUM indicator pill — crisp solid-dark inverted badge with cool primary accent
            Rectangle {
                height: 22
                width: numRow.implicitWidth + 16
                radius: 6
                color: Qt.rgba(0.047, 0.059, 0.086, 0.86)
                border.width: 1
                border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.78)
                opacity: root.numLockOn ? 1.0 : 0.0
                visible: opacity > 0.01

                transform: Translate {
                    y: root.numLockOn ? 0 : 4
                    Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutQuint } }
                }
                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Row {
                    id: numRow
                    anchors.centerIn: parent
                    spacing: 5

                    Rectangle {
                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.primary
                    }

                    Text {
                        text: "NUM"
                        font.family: Theme.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.3
                        color: "#FFFFFF"
                    }
                }
            }
        }
    }
}
