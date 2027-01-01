import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Services.Mpris
import "../services"

// Faithful SilentSDDM layout & proportions:
//   Rest state (lockState):   blurred wallpaper (blur 32), top-center 70px clock + 14px date (-15 margin), bottom-center "Press any key"
//   Unlock state (loginState): crisp wallpaper (blur 0), centered 120px avatar, 16px username, 200x30 password + 30x30 button, bottom menu icons
// Added: smooth blur/fade transitions, restrained password fill bar, privacy-safe notification button & drawer.
Item {
    id: root

    property bool unlockedInputMode: false
    property bool notifOpen: false
    property bool powerOpen: false
    property string toastText: ""
    property bool verifying: false
    property bool fprintActive: false
    property bool previewMode: false
    property bool greeterMode: false
    property bool secondaryMonitor: false
    property bool suspended: false
    property bool cursorHidden: false
    property bool entering: true
    property bool exiting: false
    property bool enterPlayedForShow: false
    property real enterProgress: 0.0
    property real enterBlurFactor: 0.0
    property real enterUiOpacity: 0.0
    property real enterUiShift: 10.0
    // Pure reactive exit scalars (never imperatively animate bound MultiEffect/uiLayer properties!)
    property real exitProgress: 0.0
    property real exitBlur: 0.55
    property real exitBgScale: 1.08
    property real exitUiOpacity: 1.0
    property real exitUiScale: 1.0
    property real exitDimFactor: 1.0
    property real exitBgOpacity: 1.0
    readonly property var selectedSessionArgv: sessionBadge.currentArgv
    readonly property string selectedSessionDesktop: sessionBadge.currentDesktop

    signal submitPassword(string password)
    signal requestClosePreview()

    function grabKeyboardFocus(): void {
        if (root.secondaryMonitor || root.exiting)
            return;
        if (root.unlockedInputMode)
            passwordPill.focusInput();
        else
            rootCatcher.forceActiveFocus();
    }

    function wake(): void {
        if (secondaryMonitor)
            return;
        cursorHidden = false;
        if (!unlockedInputMode) {
            unlockedInputMode = true;
            passwordPill.focusInput();
            focusDelay.restart();
        }
        idleTimer.restart();
    }

    function sleepToRest(): void {
        if (secondaryMonitor)
            return;
        focusDelay.stop();
        unlockedInputMode = false;
        notifOpen = false;
        powerOpen = false;
        cursorHidden = false;
        passwordPill.clear();
        idleTimer.stop();
        cursorHideTimer.restart();
        rootCatcher.forceActiveFocus();
    }

    Timer {
        id: cursorHideTimer
        interval: 3000
        running: !root.secondaryMonitor && !root.unlockedInputMode && !root.notifOpen && !root.powerOpen && !root.suspended
        onTriggered: root.cursorHidden = true
    }

    function showToast(msg: string): void {
        toastText = msg;
        toastTimer.restart();
    }

    Timer {
        id: toastTimer
        interval: 2200
        onTriggered: root.toastText = ""
    }

    function triggerError(msg: string): void {
        passwordPill.clear();
        passwordPill.triggerError(msg);
        idleTimer.restart();
    }

    function triggerLockout(seconds: int, stageLabel: string): void {
        passwordPill.triggerLockout(seconds, stageLabel || "");
        idleTimer.stop();
    }

    function triggerHardLock(msg: string): void {
        passwordPill.triggerHardLock(msg || "");
        idleTimer.stop();
    }

    function setVerifying(val: bool): void {
        if (val)
            idleTimer.stop();
    }

    onVerifyingChanged: {
        if (verifying)
            idleTimer.stop();
    }

    function resetAndPlayEnter(): void {
        unlockExitAnim.stop();
        unlockExitAnim.onFinishedCallback = null;
        lockEnterAnim.stop();
        focusDelay.stop();
        toastTimer.stop();
        toastText = "";
        exiting = false;
        entering = true;
        enterPlayedForShow = false;
        enterProgress = 0.0;
        enterBlurFactor = 0.0;
        enterUiOpacity = 0.0;
        enterUiShift = 10.0;
        exitProgress = 0.0;
        exitUiOpacity = 1.0;
        exitUiScale = 1.0;
        exitDimFactor = 1.0;
        exitBgOpacity = 1.0;
        unlockedInputMode = false;
        notifOpen = false;
        powerOpen = false;
        cursorHidden = false;
        passwordPill.clear();
        idleTimer.stop();
        enterFallbackTimer.restart();
        Qt.callLater(() => root.grabKeyboardFocus());
    }

    function playEnterNow(): void {
        if (enterPlayedForShow || exiting)
            return;
        enterPlayedForShow = true;
        enterFallbackTimer.stop();
        lockEnterAnim.restart();
        root.grabKeyboardFocus();
    }

    Component.onCompleted: {
        enterFallbackTimer.restart();
        Qt.callLater(() => root.grabKeyboardFocus());
    }

    // Wait for the compositor/GPU to present frame 1 before starting the animation clock
    Connections {
        target: root.Window.window
        function onFrameSwapped(): void {
            if (root.entering && !root.enterPlayedForShow && !root.exiting)
                root.playEnterNow();
        }
        function onActiveChanged(): void {
            if (root.Window.window && root.Window.window.active)
                root.grabKeyboardFocus();
        }
    }

    Timer {
        id: enterFallbackTimer
        interval: 220
        onTriggered: root.playEnterNow()
    }

    function triggerUnlockExit(callback): void {
        if (exiting)
            return;
        exiting = true;
        entering = false;
        focusDelay.stop();
        enterFallbackTimer.stop();
        lockEnterAnim.stop();
        idleTimer.stop();
        passwordPill.clear();
        exitUiOpacity = 1.0;
        exitUiScale = 1.0;
        exitDimFactor = 1.0;
        exitBgOpacity = 1.0;
        exitProgress = 0.0;
        unlockExitAnim.onFinishedCallback = callback;
        unlockExitAnim.restart();
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Timer {
        id: focusDelay
        interval: 80
        onTriggered: {
            if (root.unlockedInputMode && !root.secondaryMonitor && !root.exiting)
                passwordPill.focusInput();
        }
    }

    Timer {
        id: idleTimer
        interval: Theme.idleResetSeconds * 1000
        onTriggered: {
            if (root.unlockedInputMode && !root.verifying && !root.notifOpen && !root.powerOpen && passwordPill.passwordText.length === 0)
                root.sleepToRest();
        }
    }

    // Symmetrical "Glass Defrost" entrance matching the calm blurred Rest screen & Unlock exit:
    //   - Wallpaper smoothly frosts/blooms into blur while settling from scale 1.00 -> 1.06
    //   - Clock, date, and prompt whisper in gently with a subtle 10px rise
    //   - Driven purely by reactive properties so Rest <-> Unlock bindings never break
    ParallelAnimation {
        id: lockEnterAnim

        NumberAnimation {
            target: root
            property: "enterProgress"
            from: 0.0
            to: 1.0
            duration: 1550
            easing.type: Easing.OutQuint
        }

        NumberAnimation {
            target: root
            property: "enterBlurFactor"
            from: 0.0
            to: 1.0
            duration: 1850
            easing.type: Easing.OutQuint
        }

        SequentialAnimation {
            PauseAnimation { duration: 320 }
            ParallelAnimation {
                NumberAnimation {
                    target: root
                    property: "enterUiOpacity"
                    from: 0.0
                    to: 1.0
                    duration: 1150
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: root
                    property: "enterUiShift"
                    from: 10.0
                    to: 0.0
                    duration: 1350
                    easing.type: Easing.OutQuint
                }
            }
        }

        onFinished: {
            root.enterProgress = 1.0;
            root.enterBlurFactor = 1.0;
            root.enterUiOpacity = 1.0;
            root.enterUiShift = 0.0;
            root.entering = false;
        }
    }

    SequentialAnimation {
        id: unlockExitAnim
        property var onFinishedCallback: null
        ParallelAnimation {
            NumberAnimation { target: root; property: "exitProgress"; from: 0.0; to: 1.0; duration: 680; easing.type: Easing.InOutCubic }
            NumberAnimation { target: root; property: "exitUiOpacity"; from: 1.0; to: 0.0; duration: 420; easing.type: Easing.InCubic }
            NumberAnimation { target: root; property: "exitUiScale"; from: 1.0; to: 1.04; duration: 520; easing.type: Easing.InOutCubic }
            NumberAnimation { target: root; property: "exitDimFactor"; from: 1.0; to: 0.0; duration: 480; easing.type: Easing.OutCubic }
            SequentialAnimation {
                PauseAnimation { duration: 60 }
                NumberAnimation { target: root; property: "exitBgOpacity"; from: 1.0; to: 0.0; duration: 660; easing.type: Easing.InCubic }
            }
        }
        ScriptAction {
            script: {
                const cb = unlockExitAnim.onFinishedCallback;
                unlockExitAnim.onFinishedCallback = null;
                if (cb)
                    cb();
            }
        }
    }

    // Solid dark backdrop so optical lock-in / unlock-out never flash raw compositor pixels
    Rectangle {
        anchors.fill: parent
        color: "#0c0e12"
    }

    // Lock screen background (capped sourceSize avoids huge 4K VRAM spikes)
    Image {
        id: bgImage
        anchors.fill: parent
        source: Theme.wallpaperSource
        sourceSize.width: Math.max(640, Math.round(root.width * (Screen.devicePixelRatio || 1)))
        sourceSize.height: Math.max(360, Math.round(root.height * (Screen.devicePixelRatio || 1)))
        fillMode: Image.PreserveAspectCrop
        smooth: true
        mipmap: false
        asynchronous: false
        cache: true
        visible: false
    }

    // Smooth creamy blur on Rest -> crisp 0 on Unlock (100% declarative bindings!)
    MultiEffect {
        id: bgBlurEffect
        anchors.fill: parent
        source: bgImage
        autoPaddingEnabled: false
        blurEnabled: true
        opacity: root.exiting ? root.exitBgOpacity : (root.entering ? root.enterProgress : 1.0)
        blur: {
            const base = root.unlockedInputMode
                ? 0.0
                : (root.entering ? Theme.blurStrength * root.enterBlurFactor : Theme.blurStrength);
            return root.exiting ? (base + (root.exitBlur - base) * root.exitProgress) : base;
        }
        blurMax: Theme.blurMax
        blurMultiplier: root.unlockedInputMode
            ? 1.0
            : (root.entering ? (1.0 + 0.35 * root.enterBlurFactor) : 1.35)
        scale: {
            const base = root.unlockedInputMode
                ? 1.0
                : (root.entering ? (1.0 + 0.06 * root.enterBlurFactor) : 1.06);
            return root.exiting ? (base + (root.exitBgScale - base) * root.exitProgress) : base;
        }

        Behavior on blur {
            enabled: !root.entering && !root.exiting
            NumberAnimation { duration: 1350; easing.type: Easing.OutQuint }
        }
        Behavior on blurMultiplier {
            enabled: !root.entering && !root.exiting
            NumberAnimation { duration: 1350; easing.type: Easing.OutQuint }
        }
        Behavior on scale {
            enabled: !root.entering && !root.exiting
            NumberAnimation { duration: 1500; easing.type: Easing.OutQuint }
        }
    }

    // Subtle legibility tint (0.0 -> activeDimAmount, fades cleanly on exit)
    Rectangle {
        id: dimOverlay
        anchors.fill: parent
        color: "#000000"
        opacity: (root.unlockedInputMode ? Theme.activeDimAmount : Theme.dimAmount) * (root.exiting ? root.exitDimFactor : 1.0)

        Behavior on opacity {
            enabled: !root.entering && !root.exiting
            NumberAnimation { duration: 1150; easing.type: Easing.OutCubic }
        }
    }

    // Soft top & bottom edge vignette scrims so white clock/date/hint stay readable on bright wallpapers (C6)
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height * 0.34
        opacity: root.exiting ? root.exitDimFactor : (root.unlockedInputMode ? 0.35 : 1.0)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.38) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.0) }
        }
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
    }
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height * 0.24
        opacity: root.exiting ? root.exitDimFactor : (root.unlockedInputMode ? 0.35 : 1.0)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.34) }
        }
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
    }

    // Click background to wake / close popups; auto-hide cursor after 3s stillness on Rest screen
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: (!root.unlockedInputMode && root.cursorHidden) ? Qt.BlankCursor : Qt.ArrowCursor
        onPositionChanged: {
            root.cursorHidden = false;
            if (!root.unlockedInputMode && !root.notifOpen && !root.powerOpen && !root.suspended)
                cursorHideTimer.restart();
        }
        onClicked: {
            root.cursorHidden = false;
            if (root.notifOpen || root.powerOpen) {
                root.notifOpen = false;
                root.powerOpen = false;
                if (root.unlockedInputMode)
                    passwordPill.focusInput();
            } else if (!root.unlockedInputMode) {
                root.wake();
            }
        }
    }

    // Global Escape handler that always works regardless of which child has focus
    Shortcut {
        sequence: "Escape"
        enabled: !root.secondaryMonitor && !root.exiting
        onActivated: {
            if (root.notifOpen || root.powerOpen) {
                root.notifOpen = false;
                root.powerOpen = false;
                if (root.unlockedInputMode)
                    passwordPill.focusInput();
            } else if (root.unlockedInputMode) {
                root.sleepToRest();
            } else if (root.previewMode) {
                root.requestClosePreview();
            }
        }
    }

    // Media & brightness key passthrough using built-in Mpris (no missing playerctl dependency!)
    function _activeMprisPlayer(): var {
        const list = Mpris.players.values || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].isPlaying)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    function handleMediaKey(key: int): bool {
        if (!greeterMode) {
            const p = _activeMprisPlayer();
            if (key === Qt.Key_MediaTogglePlayPause || key === Qt.Key_MediaPlay || key === Qt.Key_MediaPause) {
                if (p && p.canTogglePlaying) {
                    p.togglePlaying();
                    showToast(p.isPlaying ? "Paused" : "Playing");
                }
                return true;
            }
            if (key === Qt.Key_MediaNext) {
                if (p && p.canGoNext) {
                    p.next();
                    showToast("Next track");
                }
                return true;
            }
            if (key === Qt.Key_MediaPrevious) {
                if (p && p.canGoPrevious) {
                    p.previous();
                    showToast("Previous track");
                }
                return true;
            }
            if (key === Qt.Key_VolumeUp) {
                Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"]);
                showToast("Volume +");
                return true;
            }
            if (key === Qt.Key_VolumeDown) {
                Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"]);
                showToast("Volume −");
                return true;
            }
            if (key === Qt.Key_VolumeMute) {
                Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
                showToast("Mute toggled");
                return true;
            }
        }
        if (key === Qt.Key_MonBrightnessUp) {
            Quickshell.execDetached(["brightnessctl", "set", "5%+"]);
            showToast("Brightness +");
            return true;
        }
        if (key === Qt.Key_MonBrightnessDown) {
            Quickshell.execDetached(["brightnessctl", "set", "5%-"]);
            showToast("Brightness −");
            return true;
        }
        return false;
    }

    // Key catcher on rest screen (handles Return/Enter explicitly + any printable wake key)
    Item {
        id: rootCatcher
        anchors.fill: parent
        focus: !root.unlockedInputMode && !root.secondaryMonitor

        Keys.onReturnPressed: event => {
            if (!root.unlockedInputMode && !root.exiting) {
                root.wake();
                event.accepted = true;
            }
        }
        Keys.onEnterPressed: event => {
            if (!root.unlockedInputMode && !root.exiting) {
                root.wake();
                event.accepted = true;
            }
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                event.accepted = true;
                return;
            }
            if (root.handleMediaKey(event.key)) {
                event.accepted = true;
                return;
            }
            if (!root.unlockedInputMode && !root.exiting) {
                root.wake();
                event.accepted = true;
            }
        }
    }

    Item {
        id: uiLayer
        anchors.fill: parent
        opacity: root.exiting ? root.exitUiOpacity : (root.entering ? root.enterUiOpacity : 1.0)
        scale: root.exiting ? root.exitUiScale : 1.0
        transform: Translate {
            y: root.entering ? root.enterUiShift : 0.0
        }

        // === REST SCREEN (SilentSDDM LockScreen) ===
        Item {
            id: lockStateLayer
            anchors.fill: parent
            opacity: root.unlockedInputMode ? 0 : 1
            visible: opacity > 0.01

            transform: Translate {
                y: root.unlockedInputMode ? -20 : 0
                Behavior on y {
                    NumberAnimation { duration: 1100; easing.type: Easing.OutQuint }
                }
            }

            Behavior on opacity {
                NumberAnimation { duration: 950; easing.type: Easing.OutCubic }
            }

            // Top-center Clock + Date with subtle editorial flavor (pulsing colon, hairline-framed uppercase date)
            Column {
                anchors.top: parent.top
                anchors.topMargin: Math.max(72, parent.height * 0.10)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: -6
                scale: root.unlockedInputMode ? 0.92 : 1.0

                Behavior on scale {
                    NumberAnimation { duration: 1150; easing.type: Easing.OutQuint }
                }

                // Split HH : MM in Google Sans Flex for clean modern curves + breathing colon
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 3

                    Text {
                        text: Qt.formatDateTime(clock.date, Theme.clock24Hour ? "hh" : "h")
                        font.family: Theme.clockFontFamily
                        font.pixelSize: 84
                        font.weight: Font.Bold
                        font.letterSpacing: -3
                        color: "#FFFFFF"
                    }

                    Text {
                        id: colonText
                        text: ":"
                        font.family: Theme.clockFontFamily
                        font.pixelSize: 76
                        font.weight: Font.Medium
                        color: Theme.primary
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -6

                        SequentialAnimation on opacity {
                            running: !root.entering && !root.exiting && !root.unlockedInputMode && !root.suspended
                            loops: Animation.Infinite
                            onRunningChanged: {
                                if (!running && !root.entering && !root.exiting)
                                    colonText.opacity = 0.96;
                            }
                            NumberAnimation { to: 0.28; duration: 950; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 0.96; duration: 950; easing.type: Easing.InOutSine }
                        }
                    }

                    Text {
                        text: Qt.formatDateTime(clock.date, "mm")
                        font.family: Theme.clockFontFamily
                        font.pixelSize: 84
                        font.weight: Font.Bold
                        font.letterSpacing: -3
                        color: Qt.rgba(1, 1, 1, 0.86)
                    }
                }

                // Hairline-framed monospace date line with year
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 12

                    Rectangle {
                        width: 20
                        height: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.42)
                    }

                    Text {
                        text: Qt.formatDateTime(clock.date, "ddd  ·  MMM dd, yyyy").toUpperCase()
                        font.family: Theme.monoFontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        font.letterSpacing: 2.2
                        color: Qt.rgba(1, 1, 1, 0.90)
                    }

                    Rectangle {
                        width: 20
                        height: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.42)
                    }
                }
            }

            // Bottom-center "Press any key" prompt (exact SilentSDDM specs: 12px Regular, 16px enter icon)
            Column {
                visible: !root.secondaryMonitor
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 50
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2

                Canvas {
                    id: enterIconCanvas
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 16
                    height: 16
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.strokeStyle = "#FFFFFF";
                        ctx.lineWidth = 1.4;
                        ctx.lineCap = "round";
                        ctx.lineJoin = "round";
                        ctx.beginPath();
                        ctx.moveTo(7, 2.5);
                        ctx.lineTo(13, 2.5);
                        ctx.lineTo(13, 13.5);
                        ctx.lineTo(7, 13.5);
                        ctx.stroke();
                        ctx.beginPath();
                        ctx.moveTo(2.5, 8);
                        ctx.lineTo(9.8, 8);
                        ctx.moveTo(7, 5.2);
                        ctx.lineTo(9.8, 8);
                        ctx.lineTo(7, 10.8);
                        ctx.stroke();
                    }

                    SequentialAnimation on opacity {
                        running: !root.entering && !root.exiting && !root.unlockedInputMode && !root.secondaryMonitor && !root.suspended
                        loops: Animation.Infinite
                        onRunningChanged: {
                            if (!running)
                                enterIconCanvas.opacity = 1.0;
                        }
                        NumberAnimation { to: 0.45; duration: 1500; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 1500; easing.type: Easing.InOutSine }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Press any key"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Normal
                    color: "#FFFFFF"
                }
            }
        }

        // === UNLOCK SCREEN (SilentSDDM LoginScreen) ===
        Item {
            id: loginStateLayer
            anchors.fill: parent
            opacity: root.unlockedInputMode && !root.secondaryMonitor ? 1 : 0
            visible: !root.secondaryMonitor && opacity > 0.01

            transform: Translate {
                y: root.unlockedInputMode ? 0 : 22
                Behavior on y {
                    NumberAnimation { duration: 1150; easing.type: Easing.OutQuint }
                }
            }

            Behavior on opacity {
                NumberAnimation { duration: 1000; easing.type: Easing.OutCubic }
            }

            // Centered LoginArea (exact SilentSDDM specs: 120px avatar, 16px bold username, 200x30 input + 30x30 button)
            // Slow, silky staggered entrance
            Column {
                anchors.centerIn: parent
                spacing: 10

                Rectangle {
                    id: avatarCircle
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 120
                    height: 120
                    radius: 60
                    color: Qt.rgba(0.055, 0.067, 0.090, avatarHover.containsMouse ? 0.48 : 0.36)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, avatarImg.status === Image.Ready ? 0.32 : 0.24)
                    opacity: root.unlockedInputMode ? 1 : 0
                    scale: root.unlockedInputMode ? (avatarHover.containsMouse ? 1.03 : 1.0) : 0.88

                    property int candidateIndex: 0
                    readonly property string avatarSource: {
                        if (candidateIndex >= Theme.avatarCandidates.length)
                            return "";
                        const p = String(Theme.avatarCandidates[candidateIndex] || "");
                        return p.startsWith("file://") ? p : ("file://" + p);
                    }

                    Behavior on opacity { NumberAnimation { duration: 950; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 1100; easing.type: Easing.OutQuint } }
                    Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }

                    MouseArea {
                        id: avatarHover
                        anchors.fill: parent
                        hoverEnabled: true
                    }

                    // Fallback vector silhouette (shown only if no avatar image loads)
                    Canvas {
                        anchors.centerIn: parent
                        width: 52
                        height: 52
                        visible: avatarImg.status !== Image.Ready
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            ctx.strokeStyle = "rgba(255,255,255,0.92)";
                            ctx.lineWidth = 2.6;
                            ctx.lineCap = "round";
                            ctx.beginPath();
                            ctx.arc(26, 18, 9, 0, Math.PI * 2, false);
                            ctx.stroke();
                            ctx.beginPath();
                            ctx.arc(26, 48, 17, Math.PI * 1.15, Math.PI * 1.85, false);
                            ctx.stroke();
                        }
                    }

                    // Circular mask for user avatar (keep layer enabled to avoid Qt 6.12 blank-mask bug on late toggle)
                    Rectangle {
                        id: avatarMask
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: width / 2
                        visible: false
                        layer.enabled: true
                    }

                    Image {
                        id: avatarImg
                        anchors.fill: parent
                        anchors.margins: 2
                        source: avatarCircle.avatarSource
                        sourceSize.width: 240
                        sourceSize.height: 240
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: false
                        asynchronous: true
                        visible: false
                        onStatusChanged: {
                            if (status === Image.Error && avatarCircle.candidateIndex + 1 < Theme.avatarCandidates.length)
                                avatarCircle.candidateIndex++;
                        }
                    }

                    MultiEffect {
                        anchors.fill: avatarImg
                        source: avatarImg
                        maskEnabled: true
                        maskSource: avatarMask
                        visible: avatarImg.status === Image.Ready
                        opacity: avatarImg.status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Theme.displayName
                    font.family: Theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    color: "#FFFFFF"
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.55)
                    opacity: root.unlockedInputMode ? 1 : 0

                    transform: Translate {
                        y: root.unlockedInputMode ? 0 : 14
                        Behavior on y { NumberAnimation { duration: 1150; easing.type: Easing.OutQuint } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 1050; easing.type: Easing.OutCubic } }
                }

                PasswordPill {
                    id: passwordPill
                    anchors.horizontalCenter: parent.horizontalCenter
                    verifying: root.verifying
                    exiting: root.exiting
                    fprintActive: root.fprintActive
                    suspended: root.suspended
                    pollLeds: root.unlockedInputMode && !root.secondaryMonitor && !root.suspended && !root.exiting
                    opacity: root.unlockedInputMode ? 1 : 0

                    transform: Translate {
                        y: root.unlockedInputMode ? 0 : 22
                        Behavior on y { NumberAnimation { duration: 1300; easing.type: Easing.OutQuint } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 1150; easing.type: Easing.OutCubic } }

                    onTyping: {
                        idleTimer.restart();
                        if (root.powerOpen)
                            root.powerOpen = false;
                    }
                    onSubmitted: pwd => {
                        if (root.exiting)
                            return;
                        idleTimer.stop();
                        root.submitPassword(pwd);
                    }
                }
            }

            // Bottom-left session indicator (cold-boot greeterMode ONLY, auto-hidden with <=1 compositor)
            SessionBadge {
                id: sessionBadge
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.leftMargin: 50
                anchors.bottomMargin: 50
                active: root.greeterMode && root.unlockedInputMode && !root.secondaryMonitor && !root.suspended
                opacity: root.unlockedInputMode ? 1 : 0

                transform: Translate {
                    y: root.unlockedInputMode ? 0 : 16
                    Behavior on y { NumberAnimation { duration: 1250; easing.type: Easing.OutQuint } }
                }
                Behavior on opacity { NumberAnimation { duration: 1150; easing.type: Easing.OutCubic } }
            }

            // Bottom-right Keyboard Layout switcher (in-session ONLY, auto-hidden with <=1 layout)
            LayoutBadge {
                id: layoutBadge
                anchors.right: powerMenu.left
                anchors.bottom: parent.bottom
                anchors.rightMargin: 8
                anchors.bottomMargin: 50
                active: !root.greeterMode && root.unlockedInputMode && !root.secondaryMonitor && !root.suspended
                opacity: root.unlockedInputMode ? 1 : 0

                transform: Translate {
                    y: root.unlockedInputMode ? 0 : 16
                    Behavior on y { NumberAnimation { duration: 1250; easing.type: Easing.OutQuint } }
                }
                Behavior on opacity { NumberAnimation { duration: 1150; easing.type: Easing.OutCubic } }
            }

            // Bottom-right Power Menu (parent-owned open binding via signals!)
            PowerMenu {
                id: powerMenu
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 50
                anchors.bottomMargin: 50
                open: root.powerOpen
                previewMode: root.previewMode
                lockedOut: passwordPill.isLockedOut
                opacity: root.unlockedInputMode ? 1 : 0

                transform: Translate {
                    y: root.unlockedInputMode ? 0 : 16
                    Behavior on y { NumberAnimation { duration: 1250; easing.type: Easing.OutQuint } }
                }
                Behavior on opacity { NumberAnimation { duration: 1150; easing.type: Easing.OutCubic } }

                onToggleRequested: {
                    root.powerOpen = !root.powerOpen;
                    if (root.powerOpen) {
                        root.notifOpen = false;
                        idleTimer.restart();
                    } else if (root.unlockedInputMode) {
                        passwordPill.focusInput();
                    }
                }
                onCloseRequested: {
                    root.powerOpen = false;
                    if (root.unlockedInputMode)
                        passwordPill.focusInput();
                }
                onActionTriggered: msg => root.showToast(msg)
            }

            // Subtle preview feedback toast
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 52
                height: 28
                width: toastLbl.implicitWidth + 24
                radius: 8
                color: Qt.rgba(0.08, 0.09, 0.12, 0.84)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.14)
                opacity: root.toastText.length > 0 ? 1 : 0
                visible: opacity > 0.01

                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Text {
                    id: toastLbl
                    anchors.centerIn: parent
                    text: root.toastText
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: "#FFFFFF"
                }
            }
        }

        // === TOP-LEFT MORPHING MEDIA PILL / PANEL (disabled in greeterMode; width clamped for narrow screens) ===
        MediaPanel {
            id: mediaPanel
            visible: !root.secondaryMonitor && !root.greeterMode && opacity > 0.01
            active: !root.suspended && !root.secondaryMonitor && !root.greeterMode
            expanded: root.unlockedInputMode
            maxCardWidth: Math.max(220, Math.min(356, Math.round((root.width - 96) * 0.52)))
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.topMargin: 32
            anchors.leftMargin: 36
        }

        // === TOP-RIGHT BATTERY INDICATOR ===
        BatteryBadge {
            id: batteryBadge
            visible: hasBattery && !root.secondaryMonitor && opacity > 0.01
            active: !root.suspended && !root.secondaryMonitor
            pollFast: root.unlockedInputMode || isCharging
            anchors.top: parent.top
            anchors.right: (root.greeterMode || !Theme.notifsEnabled) ? parent.right : notifBtn.left
            anchors.topMargin: 32
            anchors.rightMargin: (root.greeterMode || !Theme.notifsEnabled) ? 36 : 8
        }

        // === TOP-RIGHT NOTIFICATION BUTTON & DRAWER (hidden on cold boot greeterMode or when notifsEnabled is false) ===
        NotifButton {
            id: notifBtn
            visible: !root.secondaryMonitor && !root.greeterMode && Theme.notifsEnabled
            suspended: root.suspended
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 32
            anchors.rightMargin: 36
            panelOpen: root.notifOpen
            onClicked: {
                root.notifOpen = !root.notifOpen;
                if (root.notifOpen)
                    root.powerOpen = false;
                idleTimer.restart();
            }
        }

        NotifPanel {
            id: notifPanel
            visible: !root.secondaryMonitor && !root.greeterMode && Theme.notifsEnabled && opacity > 0.01
            width: Math.max(220, Math.min(316, Math.round((root.width - 96) * 0.48)))
            anchors.top: notifBtn.bottom
            anchors.right: notifBtn.right
            anchors.topMargin: 8
            open: root.notifOpen && Theme.notifsEnabled
        }
    }
}
