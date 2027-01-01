pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Caelestia.Services
import qs.components.misc
import qs.services
import "custom/components"
import "custom/services" as CustomServices

Scope {
    id: root

    property string pendingPassword: ""
    property string lastLockMessage: ""
    property int failedAttempts: 0
    property int pamDeny: 3
    property int pamUnlockTime: 600
    readonly property int maxFreeAttempts: pamDeny > 0 ? Math.max(0, pamDeny - 1) : -1
    property bool verifying: false
    property bool unlocking: false
    property bool dpmsOff: false
    property bool _abortingFprint: false
    property bool _abortingPam: false
    property bool fprintAvailable: false
    property bool fprintActive: false
    property int fprintTries: 0
    readonly property int maxFprintTries: 3
    property string primaryScreenName: Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
    readonly property string effectivePrimaryScreenName: {
        const screens = Quickshell.screens;
        if (!screens || screens.length === 0)
            return "";
        for (let i = 0; i < screens.length; i++) {
            if (screens[i].name === root.primaryScreenName)
                return root.primaryScreenName;
        }
        return screens[0].name;
    }

    signal dpmsWoke()

    function parseLockoutSeconds(msg: string): int {
        const m = String(msg || "").match(/(\d+)\s*(minute|second|min|sec)/i);
        if (!m)
            return 0;
        const n = parseInt(m[1], 10);
        return m[2].toLowerCase().startsWith("min") ? n * 60 : n;
    }

    function syncNotifsToLock(): void {
        const out = [];
        for (const n of Notifs.notClosed) {
            out.push({
                time: n.time ? (typeof n.time.toISOString === "function" ? n.time.toISOString() : String(n.time)) : "",
                appName: String(n.appName || ""),
                appIcon: String(n.appIcon || ""),
                summary: String(n.summary || ""),
                body: String(n.body || ""),
                urgency: typeof n.urgency === "number" ? n.urgency : 1
            });
        }
        CustomServices.LockNotifs.setLiveNotifications(out);
    }

    signal uiError(string msg)
    signal uiLockout(int seconds, string stageLabel)
    signal uiHardLock(string msg)
    signal uiUnlockExit()

    function abortFprintQuietly(): void {
        fprintRetryTimer.stop();
        if (fprintCtx.active) {
            root._abortingFprint = true;
            fprintCtx.abort();
        }
        root.fprintActive = false;
    }

    function finishUnlock(): void {
        fprintRetryTimer.stop();
        if (pamCtx.active) {
            root._abortingPam = true;
            pamCtx.abort();
        }
        if (fprintCtx.active) {
            root._abortingFprint = true;
            fprintCtx.abort();
        }
        root.fprintActive = false;
        root.verifying = false;
        root.unlocking = false;
        root.pendingPassword = "";
        CustomServices.LockNotifs.clearLiveNotifications();
        lock.locked = false;
        SessionManager.locked = false;
    }

    FileView {
        id: faillockConfFile
        path: "/etc/security/faillock.conf"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let deny = 3;
            let unlockTime = 600;
            const lines = text().split("\n");
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i].replace(/#.*/, "").trim();
                if (!line)
                    continue;
                const mDeny = line.match(/^deny\s*=\s*(\d+)/);
                if (mDeny)
                    deny = Math.max(0, parseInt(mDeny[1], 10));
                const mUnlock = line.match(/^unlock_time\s*=\s*(\d+)/);
                if (mUnlock)
                    unlockTime = Math.max(0, parseInt(mUnlock[1], 10));
            }
            root.pamDeny = deny;
            root.pamUnlockTime = unlockTime;
        }
    }

    Process {
        id: dpmsProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const mons = JSON.parse(text);
                    if (!Array.isArray(mons) || mons.length === 0)
                        return;
                    const anyOn = mons.some(m => m.dpmsStatus === true || m.dpmsStatus === 1);
                    const nowOff = !anyOn;
                    const woke = root.dpmsOff && !nowOff;
                    root.dpmsOff = nowOff;
                    if (woke)
                        root.dpmsWoke();
                } catch (e) {}
            }
        }
    }

    // Only polls while locked — zero CPU/battery overhead while unlocked
    Timer {
        interval: 2000
        repeat: true
        running: lock.locked
        onTriggered: {
            if (!dpmsProc.running)
                dpmsProc.running = true;
        }
    }

    function restartFprint(): void {
        if (!fprintAvailable || !lock.locked || dpmsOff || verifying || unlocking || pamCtx.active || fprintTries >= maxFprintTries) {
            root.abortFprintQuietly();
            return;
        }
        root._abortingFprint = false;
        fprintCtx.start();
    }

    Process {
        id: fprintCheckProc
        running: true
        command: ["sh", "-c", "command -v fprintd-list >/dev/null 2>&1 && fprintd-list -- \"$USER\" 2>/dev/null | grep -Eq '^[[:space:]]*-[[:space:]]*#[0-9]+:'"]
        onExited: code => {
            root.fprintAvailable = (code === 0);
            if (root.fprintAvailable && lock.locked)
                root.restartFprint();
        }
    }

    Timer {
        id: fprintRetryTimer
        interval: 900
        onTriggered: root.restartFprint()
    }

    Timer {
        id: notifSyncDebounce
        interval: 100
        onTriggered: {
            if (lock.locked)
                root.syncNotifsToLock();
        }
    }

    PamContext {
        id: fprintCtx
        config: "fprint"
        configDirectory: Quickshell.shellPath("assets/pam.d")
        onActiveChanged: root.fprintActive = active
        onCompleted: result => {
            root.fprintActive = false;
            if (root._abortingFprint) {
                root._abortingFprint = false;
                return;
            }
            if (root.unlocking || root.verifying || !lock.locked)
                return;
            if (result === PamResult.Success) {
                root.pendingPassword = "";
                root.verifying = false;
                root.unlocking = true;
                root.lastLockMessage = "";
                root.failedAttempts = 0;
                fprintRetryTimer.stop();
                if (pamCtx.active) {
                    root._abortingPam = true;
                    pamCtx.abort();
                }
                if (Quickshell.screens.length === 0)
                    root.finishUnlock();
                else
                    root.uiUnlockExit();
            } else if (result === PamResult.Failed || result === PamResult.MaxTries) {
                root.fprintTries++;
                if (root.fprintTries < root.maxFprintTries) {
                    root.uiError("Fingerprint not recognized");
                    fprintRetryTimer.restart();
                } else {
                    root.uiError("Use password to unlock");
                }
            } else if (result === PamResult.Error) {
                root.uiError("Fingerprint unavailable");
            }
        }
    }

    onDpmsOffChanged: {
        if (dpmsOff) {
            root.abortFprintQuietly();
        } else if (fprintAvailable && lock.locked) {
            fprintTries = 0;
            restartFprint();
        }
    }

    PamContext {
        id: pamCtx
        config: "passwd"
        configDirectory: Quickshell.shellPath("assets/pam.d")

        onMessageChanged: {
            const msg = String(message || "");
            if (msg.startsWith("The account is locked"))
                root.lastLockMessage = msg;
            else if (root.lastLockMessage.length > 0 && msg.includes("left to unlock"))
                root.lastLockMessage += " " + msg;
        }

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;
            respond(root.pendingPassword);
            root.pendingPassword = "";
        }

        onCompleted: result => {
            root.pendingPassword = "";
            root.verifying = false;
            if (root._abortingPam) {
                root._abortingPam = false;
                return;
            }
            if (root.unlocking || !lock.locked)
                return;
            if (result === PamResult.Success) {
                root.lastLockMessage = "";
                root.failedAttempts = 0;
                root.unlocking = true;
                root.abortFprintQuietly();
                if (Quickshell.screens.length === 0)
                    root.finishUnlock();
                else
                    root.uiUnlockExit();
            } else if (result === PamResult.MaxTries || root.lastLockMessage.length > 0) {
                const pamSecs = root.parseLockoutSeconds(root.lastLockMessage || pamCtx.message);
                root.lastLockMessage = "";
                if (root.pamUnlockTime === 0) {
                    root.uiHardLock("Account locked — reset via TTY");
                } else {
                    const secs = pamSecs > 0 ? pamSecs : root.pamUnlockTime;
                    root.failedAttempts = 0;
                    root.uiLockout(secs, "");
                }
            } else if (result === PamResult.Error) {
                root.uiError("Authentication error");
            } else if (root.pamDeny > 0) {
                root.failedAttempts++;
                if (root.failedAttempts <= root.maxFreeAttempts) {
                    root.uiError("Incorrect password");
                } else if (root.pamUnlockTime === 0) {
                    root.uiHardLock("Account locked — reset via TTY");
                } else {
                    root.failedAttempts = 0;
                    root.uiLockout(root.pamUnlockTime, "");
                }
            } else {
                root.uiError("Incorrect password");
            }
        }
    }

    Component.onCompleted: {
        CustomServices.LockNotifs.liveMode = true;
        CustomServices.LockNotifs.liveActive = Qt.binding(() => lock.locked);
        CustomServices.LockNotifs.dismissHandler = keys => {
            Notifs.dismissByKeys(keys);
            root.syncNotifsToLock();
        };
        if (lock.locked)
            root.syncNotifsToLock();

        Hypr.extras.batchRequest(["j/getoption misc:allow_session_lock_restore", "j/locked"], (allowRestore, locked) => {
            if (allowRestore.bool && locked.locked)
                SessionManager.lockRequested();
        });
    }

    Connections {
        target: Notifs
        enabled: lock.locked
        function onNotClosedChanged(): void {
            notifSyncDebounce.restart();
        }
        function onListChanged(): void {
            notifSyncDebounce.restart();
        }
        function onContentChanged(): void {
            notifSyncDebounce.restart();
        }
    }

    WlSessionLock {
        id: lock

        signal unlock

        onSecureChanged: SessionManager.locked = secure

        // --- Original Caelestia lock surface (preserved, disabled) ---
        // LockSurface {
        //     lock: lock
        //     pam: pam
        // }

        WlSessionLockSurface {
            id: surface
            color: "#0c0e12"

            readonly property bool isPrimary: !screen || screen.name === root.effectivePrimaryScreenName

            // Lazy-load LockView strictly while locked so bg-1080p.jpg texture, MultiEffect blur FBO,
            // and all UI timers release 100% of their RAM/VRAM when unlocked (for local LLMs).
            Loader {
                id: viewLoader
                anchors.fill: parent
                active: lock.locked
                asynchronous: false

                sourceComponent: LockView {
                    previewMode: false
                    secondaryMonitor: !surface.isPrimary
                    suspended: root.dpmsOff
                    verifying: surface.isPrimary ? root.verifying : false
                    fprintActive: surface.isPrimary ? root.fprintActive : false

                    onSubmitPassword: pwd => {
                        if (!surface.isPrimary || root.unlocking || root.verifying)
                            return;
                        root.lastLockMessage = "";
                        root.pendingPassword = pwd;
                        root.verifying = true;
                        root.abortFprintQuietly();
                        root._abortingPam = false;
                        pamCtx.start();
                    }
                }
            }

            Connections {
                target: root
                enabled: surface.isPrimary && viewLoader.item !== null
                function onDpmsWoke(): void {
                    if (!root.verifying && !root.unlocking && viewLoader.item)
                        (viewLoader.item as LockView).sleepToRest();
                }
                function onUiError(msg): void {
                    if (viewLoader.item)
                        (viewLoader.item as LockView).triggerError(msg);
                }
                function onUiLockout(seconds, stageLabel): void {
                    if (viewLoader.item)
                        (viewLoader.item as LockView).triggerLockout(seconds, stageLabel);
                }
                function onUiHardLock(msg): void {
                    if (viewLoader.item)
                        (viewLoader.item as LockView).triggerHardLock(msg);
                }
                function onUiUnlockExit(): void {
                    if (viewLoader.item)
                        (viewLoader.item as LockView).triggerUnlockExit(() => root.finishUnlock());
                    else
                        root.finishUnlock();
                }
            }
        }
    }

    // --- Original Caelestia PAM handler (preserved, disabled) ---
    // Pam {
    //     id: pam
    //
    //     lock: lock
    // }

    Connections {
        function onLockRequested(): void {
            // Do not wipe in-flight auth/lockout state if already locked (e.g. double keybind or lockBeforeSleep)
            if (lock.locked) {
                root.syncNotifsToLock();
                return;
            }
            root.lastLockMessage = "";
            root.verifying = false;
            root.unlocking = false;
            root.dpmsOff = false;
            root.fprintTries = 0;
            root._abortingFprint = false;
            root._abortingPam = false;
            root.syncNotifsToLock();
            lock.locked = true;
            if (!fprintCheckProc.running)
                fprintCheckProc.running = true;
            if (root.fprintAvailable)
                root.restartFprint();
            Qt.callLater(() => SessionManager.locked = lock.locked);
        }

        // Security: never allow unauthenticated unlock via IPC, shortcut, or loginctl/idle signal.
        // Only successful PAM password or fprint authentication calls finishUnlock().
        function onUnlockRequested(): void {
            if (lock.locked)
                console.warn("custom-lock: ignored unauthenticated unlockRequested signal while locked");
        }

        target: SessionManager
    }

    // --- Original Caelestia ScreencopyView preloader (preserved, disabled — not needed by custom LockView) ---
    // Loader {
    //     asynchronous: true
    //     active: true
    //     onLoaded: active = false
    //
    //     sourceComponent: ScreencopyView {
    //         captureSource: Quickshell.screens[0]
    //     }
    // }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "lock"
        description: "Lock the current session"
        onPressed: SessionManager.lockRequested()
    }

    IpcHandler {
        function lock(): void {
            SessionManager.lockRequested();
        }

        function isLocked(): bool {
            return SessionManager.locked;
        }

        target: "lock"
    }
}
