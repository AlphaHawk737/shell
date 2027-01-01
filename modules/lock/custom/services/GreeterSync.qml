pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Persistent singleton managing debounced cold-boot greeter config sync.
// Survives switching Nexus pages or closing the Nexus window so an in-flight sync
// is never killed mid-operation. Security-first: invokes ONLY the root-owned helper
// under /usr/local/lib/custom-greeter/install-greeter.sh (never a user-writable path).
Singleton {
    id: root

    readonly property string rootHelperPath: "/usr/local/lib/custom-greeter/install-greeter.sh"
    property bool helperInstalled: false
    property int countdown: 0
    property bool queued: false
    property string statusText: ""
    property string lastError: ""
    readonly property bool running: syncProc.running

    function checkHelper(): void {
        if (!helperCheckProc.running)
            helperCheckProc.running = true;
    }

    function schedule(): void {
        if (Theme.greeterMode || !Theme.syncToGreeter)
            return;
        if (syncProc.running) {
            queued = true;
            statusText = "Syncing (more changes queued)…";
            return;
        }
        countdown = Math.max(2, Theme.greeterSyncDelaySeconds);
        statusText = "Pending · syncing in " + countdown + "s…";
        countdownTimer.restart();
    }

    function cancel(): void {
        countdownTimer.stop();
        countdown = 0;
        queued = false;
        if (!syncProc.running)
            statusText = "";
    }

    function runNow(): void {
        if (Theme.greeterMode)
            return;
        countdownTimer.stop();
        countdown = 0;
        if (syncProc.running) {
            queued = true;
            statusText = "Syncing (more changes queued)…";
            return;
        }
        // Flush any pending 220ms config.json write BEFORE launching root helper!
        Theme.flushPendingConfig();
        queued = false;
        lastError = "";
        statusText = "Syncing to greeter…";
        syncProc.command = ["pkexec", rootHelperPath, "--sync-config", Theme.configPath];
        syncProc.running = true;
    }

    Component.onCompleted: {
        if (!Theme.greeterMode)
            checkHelper();
    }

    Process {
        id: helperCheckProc
        command: ["sh", "-c", "[ -x " + "'" + root.rootHelperPath + "'" + " ] && [ \"$(stat -c '%u' '" + root.rootHelperPath + "' 2>/dev/null)\" = 0 ]"]
        onExited: code => {
            root.helperInstalled = (code === 0);
            if (!root.helperInstalled && !root.statusText)
                root.statusText = "Root helper not installed yet";
        }
    }

    Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.countdown > 1) {
                root.countdown--;
                root.statusText = "Pending · syncing in " + root.countdown + "s…";
            } else {
                root.runNow();
            }
        }
    }

    Process {
        id: syncProc
        stderr: StdioCollector {
            onStreamFinished: root.lastError = text.trim()
        }
        onExited: (exitCode, exitStatus) => {
            if (exitStatus === 0 && exitCode === 0) {
                root.helperInstalled = true;
                root.statusText = "Synced at " + Qt.formatDateTime(new Date(), "hh:mm");
            } else if (!root.helperInstalled) {
                root.statusText = "Install root helper at /usr/local/lib/custom-greeter/";
            } else if (exitCode === 126 || exitCode === 127) {
                root.statusText = "Auth cancelled or helper missing";
            } else {
                root.statusText = "Sync failed (code " + exitCode + ")"
                    + (root.lastError ? (": " + root.lastError.split("\n")[0].slice(0, 64)) : "");
            }
            if (root.queued && Theme.syncToGreeter) {
                root.queued = false;
                root.schedule();
            }
        }
    }

    Connections {
        target: Theme
        enabled: !Theme.greeterMode
        function on_UserEditRevisionChanged(): void {
            if (Theme._userEditRevision > 0 && Theme.syncToGreeter)
                root.schedule();
        }
        function onSyncToGreeterChanged(): void {
            if (!Theme.syncToGreeter)
                root.cancel();
        }
    }
}
