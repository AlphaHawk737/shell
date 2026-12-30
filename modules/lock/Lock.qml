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
    readonly property int maxFreeAttempts: Math.max(0, pamDeny - 1)
    property bool verifying: false
    property bool dpmsOff: false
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

    function restartFprint(): void {
        if (!fprintAvailable || !lock.locked || dpmsOff || fprintTries >= maxFprintTries) {
            fprintCtx.abort();
            fprintActive = false;
            return;
        }
        fprintCtx.start();
    }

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

    function finishUnlock(): void {
        fprintCtx.abort();
        root.fprintActive = false;
        root.verifying = false;
        root.pendingPassword = "";
        lock.locked = false;
        SessionManager.locked = false;
    }

    FileView {
        id: faillockConfFile
        path: "/etc/security/faillock.conf"
        onLoaded: {
            const lines = text().split("\n");
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i].trim();
                if (!line || line.startsWith("#"))
                    continue;
                const mDeny = line.match(/^deny\s*=\s*(\d+)/);
                if (mDeny)
                    root.pamDeny = Math.max(1, parseInt(mDeny[1], 10));
                const mUnlock = line.match(/^unlock_time\s*=\s*(\d+)/);
                if (mUnlock)
                    root.pamUnlockTime = Math.max(1, parseInt(mUnlock[1], 10));
            }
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
                    if (root.dpmsOff && !nowOff)
                        root.dpmsWoke();
                    root.dpmsOff = nowOff;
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

    Process {
        id: fprintCheckProc
        running: true
        command: ["sh", "-c", "command -v fprintd-list >/dev/null 2>&1 && fprintd-list \"$USER\" 2>/dev/null | grep -q 'finger'"]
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

    PamContext {
        id: fprintCtx
        config: "fprint"
        configDirectory: "/etc/xdg/quickshell/caelestia/assets/pam.d"
        onActiveChanged: root.fprintActive = active
    }

    onDpmsOffChanged: {
        if (dpmsOff) {
            fprintCtx.abort();
            fprintActive = false;
        } else if (fprintAvailable && lock.locked) {
            fprintTries = 0;
            restartFprint();
        }
    }

    PamContext {
        id: pamCtx
        config: "passwd"
        configDirectory: "/etc/xdg/quickshell/caelestia/assets/pam.d"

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
            root.syncNotifsToLock();
        }
        function onListChanged(): void {
            root.syncNotifsToLock();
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
                        if (!surface.isPrimary)
                            return;
                        root.lastLockMessage = "";
                        root.pendingPassword = pwd;
                        root.verifying = true;
                        fprintCtx.abort();
                        root.fprintActive = false;
                        pamCtx.start();
                    }
                }
            }

            Connections {
                target: root
                enabled: viewLoader.item !== null
                function onDpmsWoke(): void {
                    if (surface.isPrimary && !root.verifying && viewLoader.item)
                        (viewLoader.item as LockView).sleepToRest();
                }
            }

            Connections {
                target: pamCtx
                enabled: surface.isPrimary && viewLoader.item !== null
                function onCompleted(result): void {
                    root.pendingPassword = "";
                    root.verifying = false;
                    const lv = viewLoader.item as LockView;
                    if (!lv)
                        return;
                    if (result === PamResult.Success) {
                        root.lastLockMessage = "";
                        root.failedAttempts = 0;
                        fprintCtx.abort();
                        root.fprintActive = false;
                        lv.triggerUnlockExit(() => root.finishUnlock());
                    } else if (result === PamResult.MaxTries || root.lastLockMessage.length > 0) {
                        const pamSecs = root.parseLockoutSeconds(root.lastLockMessage || pamCtx.message);
                        root.lastLockMessage = "";
                        const secs = pamSecs > 0 ? pamSecs : root.pamUnlockTime;
                        lv.triggerLockout(secs, "");
                    } else {
                        root.failedAttempts++;
                        if (root.failedAttempts <= root.maxFreeAttempts) {
                            lv.triggerError("Incorrect password");
                        } else {
                            lv.triggerLockout(root.pamUnlockTime, "");
                        }
                    }
                }
            }

            Connections {
                target: fprintCtx
                enabled: surface.isPrimary && viewLoader.item !== null
                function onCompleted(result): void {
                    root.fprintActive = false;
                    const lv = viewLoader.item as LockView;
                    if (!lv)
                        return;
                    if (result === PamResult.Success) {
                        root.pendingPassword = "";
                        root.verifying = false;
                        root.lastLockMessage = "";
                        root.failedAttempts = 0;
                        pamCtx.abort();
                        lv.triggerUnlockExit(() => root.finishUnlock());
                    } else if (result === PamResult.Failed || result === PamResult.MaxTries) {
                        root.fprintTries++;
                        if (root.fprintTries < root.maxFprintTries) {
                            lv.triggerError("Fingerprint not recognized");
                            fprintRetryTimer.restart();
                        } else {
                            lv.triggerError("Use password to unlock");
                        }
                    }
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
            root.lastLockMessage = "";
            root.verifying = false;
            root.fprintTries = 0;
            root.syncNotifsToLock();
            lock.locked = true;
            if (root.fprintAvailable)
                root.restartFprint();
            Qt.callLater(() => SessionManager.locked = lock.locked);
        }

        function onUnlockRequested(): void {
            if (lock.locked)
                root.finishUnlock();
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

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "unlock"
        description: "Unlock the current session"
        onPressed: SessionManager.unlockRequested()
    }

    IpcHandler {
        function lock(): void {
            SessionManager.lockRequested();
        }

        function unlock(): void {
            SessionManager.unlockRequested();
        }

        function isLocked(): bool {
            return SessionManager.locked;
        }

        target: "lock"
    }
}
