pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string notifsPath: Quickshell.env("HOME") + "/.local/state/caelestia/notifs.json"

    // When embedded inside caelestia-shell, Lock.qml sets liveMode = true and wires
    // setLiveNotifications() + dismissHandler directly to Caelestia's live Notifs singleton.
    property bool liveMode: false
    property bool liveActive: true
    property var dismissHandler: null
    // Safe preview mode (shell.qml): dismissing only updates local preview state
    property bool previewMode: false

    // Visible safe, important notifications for lock screen
    property var items: []
    // Count of private/sensitive notifications intentionally redacted (never clearable from lock screen)
    property int hiddenPrivateCount: 0
    // Optimistic in-flight counts (standalone IPC mode) and preview-only dismissals
    property var _pendingDismissCounts: ({})
    property var _pendingIpcQueue: []
    property var _previewDismissCounts: ({})
    // Local DND / mute toggle for lock screen notification indicator
    property bool muted: false

    readonly property int visibleCount: items.length
    readonly property int badgeCount: muted ? 0 : (items.length + (Theme.showRedactedPrivateCount && hiddenPrivateCount > 0 ? 1 : 0))

    function buildSyncKey(n: var): string {
        const rawTime = n && n.time !== undefined && n.time !== null ? n.time : "";
        const timeIso = (rawTime && typeof rawTime.toISOString === "function")
            ? rawTime.toISOString()
            : String(rawTime);
        return [
            timeIso,
            String(n && n.appName ? n.appName : ""),
            String(n && n.appIcon ? n.appIcon : ""),
            String(n && n.summary ? n.summary : ""),
            String(n && n.body ? n.body : "")
        ].join("\x1f");
    }

    function _hasExposedItem(key: string): bool {
        for (let i = 0; i < items.length; i++) {
            if (items[i].key === key)
                return true;
        }
        return false;
    }

    function _incrementCounts(map: var, keys: var): var {
        const next = Object.assign({}, map);
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            if (!k)
                continue;
            next[k] = (next[k] || 0) + 1;
        }
        return next;
    }

    function _dispatchDismiss(keys: var): void {
        if (!keys || keys.length === 0 || Theme.greeterMode)
            return;

        if (previewMode) {
            _previewDismissCounts = _incrementCounts(_previewDismissCounts, keys);
            refresh();
            return;
        }

        if (liveMode) {
            if (typeof dismissHandler === "function")
                dismissHandler(keys);
            return;
        }

        // Standalone fallback (lock.qml): optimistically hide & forward to caelestia via IPC
        _pendingDismissCounts = _incrementCounts(_pendingDismissCounts, keys);
        _pendingIpcQueue = _pendingIpcQueue.concat(keys);
        refresh();
        _flushIpcQueue();
    }

    function _flushIpcQueue(): void {
        if (dismissIpcProc.running || _pendingIpcQueue.length === 0)
            return;
        const batch = _pendingIpcQueue.slice();
        _pendingIpcQueue = [];
        dismissIpcProc.command = [
            "caelestia", "shell", "ipc", "call", "notifs", "dismissKeys",
            JSON.stringify({ keys: batch })
        ];
        dismissIpcProc.running = true;
    }

    function stripHtml(text: string): string {
        if (!text)
            return "";
        return text
            .replace(/<img[^>]*>/gi, "")
            .replace(/<[^>]+>/g, " ")
            .replace(/&amp;/g, "&")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&quot;/g, "\"")
            .replace(/\s+/g, " ")
            .trim();
    }

    function hasPrivateKeyword(text: string): bool {
        const str = text || "";
        for (let i = 0; i < Theme.privateKeywords.length; i++) {
            const kw = String(Theme.privateKeywords[i]).trim();
            if (kw.length === 0)
                continue;
            const escaped = kw.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            const re = new RegExp("\\b" + escaped + "\\b", "i");
            if (re.test(str))
                return true;
        }
        return false;
    }

    function isInList(appName: string, list: var): bool {
        const lower = (appName || "").toLowerCase();
        for (let i = 0; i < list.length; i++) {
            const entry = String(list[i]).toLowerCase();
            if (entry.length > 0 && (lower === entry || lower.includes(entry)))
                return true;
        }
        return false;
    }

    function formatRelativeTime(isoStr: string): string {
        if (!isoStr)
            return "";
        const ts = Date.parse(isoStr);
        if (isNaN(ts))
            return "";
        const diffSec = Math.max(0, Math.floor((Date.now() - ts) / 1000));
        if (diffSec < 60)
            return "now";
        const diffMin = Math.floor(diffSec / 60);
        if (diffMin < 60)
            return diffMin + "m";
        const diffHr = Math.floor(diffMin / 60);
        if (diffHr < 24)
            return diffHr + "h";
        return Math.floor(diffHr / 24) + "d";
    }

    function dismissAll(): void {
        // Only dismiss currently exposed safe items — private and unexposed
        // notifications can never be cleared from the lock screen.
        const keys = [];
        for (let i = 0; i < items.length; i++) {
            if (items[i].key)
                keys.push(items[i].key);
        }
        if (keys.length === 0)
            return;
        _dispatchDismiss(keys);
    }

    function dismissItem(key: string): void {
        if (!key || !_hasExposedItem(key))
            return;
        _dispatchDismiss([key]);
    }

    property string _lastRaw: ""
    property var _liveEntries: []

    function setLiveNotifications(entries: var): void {
        _liveEntries = Array.isArray(entries) ? entries : [];
        if (liveMode)
            parseEntries(_liveEntries);
    }

    function refresh(): void {
        if (liveMode)
            parseEntries(_liveEntries);
        else
            parseNotifs(_lastRaw);
    }

    function refreshFromCache(): void {
        refresh();
    }

    function parseNotifs(raw: string): void {
        _lastRaw = raw || "";
        if (liveMode)
            return;
        if (!Theme.notifsEnabled || !_lastRaw.trim()) {
            items = [];
            hiddenPrivateCount = 0;
            return;
        }

        let parsed = [];
        try {
            const data = JSON.parse(_lastRaw);
            if (Array.isArray(data))
                parsed = data;
        } catch (e) {
            console.warn("custom-greeter: failed to parse notifs.json:", e);
            return;
        }

        parseEntries(parsed);
    }

    function parseEntries(parsed: var): void {
        if (!Theme.notifsEnabled || !Array.isArray(parsed)) {
            items = [];
            hiddenPrivateCount = 0;
            return;
        }

        const skipCounts = previewMode
            ? Object.assign({}, _previewDismissCounts)
            : (liveMode ? ({}) : Object.assign({}, _pendingDismissCounts));

        const safeList = [];
        let privCount = 0;

        for (let i = 0; i < parsed.length; i++) {
            const n = parsed[i];
            if (!n)
                continue;
            const app = String(n.appName || n.appIcon || "System").trim();
            const rawSummary = stripHtml(String(n.summary || ""));
            const rawBody = stripHtml(String(n.body || ""));
            const urgency = typeof n.urgency === "number" ? n.urgency : 1;
            const rawTime = n.time !== undefined && n.time !== null ? n.time : "";
            const timeIso = (rawTime && typeof rawTime.toISOString === "function")
                ? rawTime.toISOString()
                : String(rawTime);
            const key = buildSyncKey(n);

            const isPrivateApp = Theme.hidePrivateApps && isInList(app, Theme.privateApps);
            const isSensitiveText = hasPrivateKeyword(rawSummary) || hasPrivateKeyword(rawBody);
            const isSafeApp = isInList(app, Theme.safeApps);
            const isCritical = urgency >= 2;

            // Never leak private apps, sensitive text, or unknown apps (even if critical!)
            if (isPrivateApp || isSensitiveText || (!isSafeApp && isCritical)) {
                privCount++;
                continue;
            }

            // Show only allowlisted non-invasive notifications
            if (Theme.showCriticalOnly && !isCritical)
                continue;
            if (!isSafeApp)
                continue;

            // Only exposed items can be skipped optimistically or in preview mode
            if (skipCounts[key] > 0) {
                skipCounts[key]--;
                continue;
            }

            safeList.push({
                key: key,
                app: app.charAt(0).toUpperCase() + app.slice(1),
                summary: rawSummary || "Notification",
                body: rawBody.length > 96 ? rawBody.slice(0, 93) + "…" : rawBody,
                time: formatRelativeTime(timeIso),
                critical: isCritical
            });
        }

        items = safeList;
        hiddenPrivateCount = privCount;
    }

    // Refresh relative timestamps ("2m", "14m", etc.) every minute while locked
    Timer {
        interval: 60000
        repeat: true
        running: !Theme.greeterMode && Theme.notifsEnabled && (!root.liveMode || root.liveActive)
        onTriggered: root.refresh()
    }

    Timer {
        id: pendingResetTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (!dismissIpcProc.running && root._pendingIpcQueue.length === 0) {
                root._pendingDismissCounts = ({});
                root.refresh();
            }
        }
    }

    Process {
        id: dismissIpcProc
        onExited: code => {
            if (code !== 0) {
                console.warn("custom-greeter: failed to dismiss notification via caelestia IPC (exit " + code + ")");
                root._pendingDismissCounts = ({});
                root._pendingIpcQueue = [];
                root.refresh();
                return;
            }
            if (root._pendingIpcQueue.length > 0)
                root._flushIpcQueue();
            else
                pendingResetTimer.restart();
        }
    }

    FileView {
        id: notifsFile
        path: (Theme.greeterMode || root.liveMode) ? "" : root.notifsPath
        watchChanges: !Theme.greeterMode && !root.liveMode
        onFileChanged: reload()
        onLoaded: root.parseNotifs(text())
    }

    onLiveModeChanged: {
        if (liveMode) {
            _pendingDismissCounts = ({});
            _pendingIpcQueue = [];
            parseEntries(_liveEntries);
        } else {
            refresh();
        }
    }

    Connections {
        target: Theme
        function onNotifsEnabledChanged(): void { root.refresh(); }
        function onShowCriticalOnlyChanged(): void { root.refresh(); }
        function onHidePrivateAppsChanged(): void { root.refresh(); }
        function onPrivateAppsChanged(): void { root.refresh(); }
        function onSafeAppsChanged(): void { root.refresh(); }
        function onPrivateKeywordsChanged(): void { root.refresh(); }
    }
}
