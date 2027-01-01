pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string notifsPath: {
        const stateHome = Quickshell.env("XDG_STATE_HOME");
        if (stateHome && stateHome.trim().length > 0)
            return stateHome.trim().replace(/\/+$/, "") + "/caelestia/notifs.json";
        const home = Quickshell.env("HOME");
        return home ? (home.replace(/\/+$/, "") + "/.local/state/caelestia/notifs.json") : "";
    }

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
    // Local mute toggle for lock screen notification indicator
    property bool muted: false

    // Precompiled keyword matchers (rebuilt only when Theme.privateKeywords changes)
    property var _keywordMatchers: []

    readonly property int visibleCount: items.length
    readonly property int badgeCount: muted
        ? 0
        : (items.length + (Theme.showRedactedPrivateCount ? hiddenPrivateCount : 0))

    function buildSyncKey(n: var): string {
        const rawTime = n && n.time !== undefined && n.time !== null ? n.time : "";
        const timeIso = (rawTime && typeof rawTime.toISOString === "function")
            ? rawTime.toISOString()
            : String(rawTime);
        return JSON.stringify([
            timeIso,
            String(n && n.appName ? n.appName : ""),
            String(n && n.appIcon ? n.appIcon : ""),
            String(n && n.summary ? n.summary : ""),
            String(n && n.body ? n.body : "")
        ]);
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
        if (liveMode || dismissIpcProc.running || _pendingIpcQueue.length === 0)
            return;
        const batch = _pendingIpcQueue.slice();
        _pendingIpcQueue = [];
        dismissIpcProc.lastBatch = batch;
        dismissIpcProc.command = [
            "caelestia", "shell", "ipc", "call", "notifs", "dismissKeys",
            JSON.stringify({ keys: batch })
        ];
        dismissIpcProc.running = true;
    }

    function _decodeEntities(str: string): string {
        return str
            .replace(/&#x([0-9a-fA-F]+);/g, (_, hex) => {
                const cp = parseInt(hex, 16);
                return (cp > 0 && cp <= 0x10FFFF) ? String.fromCodePoint(cp) : "";
            })
            .replace(/&#([0-9]+);/g, (_, dec) => {
                const cp = parseInt(dec, 10);
                return (cp > 0 && cp <= 0x10FFFF) ? String.fromCodePoint(cp) : "";
            })
            .replace(/&nbsp;/gi, " ")
            .replace(/&apos;/gi, "'")
            .replace(/&quot;/gi, "\"")
            .replace(/&lt;/gi, "<")
            .replace(/&gt;/gi, ">")
            .replace(/&amp;/gi, "&");
    }

    function stripHtml(text: string): string {
        if (!text)
            return "";
        // Decode entities BEFORE stripping tags (prevents &lt;img&gt; HTML resurrection),
        // do two bounded passes against double-encoding, and strip inline tags without
        // inserting spaces (prevents pass<b>word</b> -> "pass word" filter bypass).
        let s = String(text);
        for (let pass = 0; pass < 2; pass++) {
            s = _decodeEntities(s)
                .replace(/<img[^>]*>/gi, "")
                .replace(/<\/?(?:br|p|div|li|tr|td|th|h[1-6]|blockquote)\b[^>]*>/gi, " ")
                .replace(/<\/?(?:b|i|u|s|em|strong|span|a|code|pre|font|small|sub|sup)\b[^>]*>/gi, "")
                .replace(/<[^>]+>/g, "");
        }
        // Strip zero-width, bidi control, BOM, and soft-hyphen evasion characters
        s = s.replace(/[\u200B-\u200F\u202A-\u202E\u2060\uFEFF\u00AD]/g, "");
        if (typeof s.normalize === "function")
            s = s.normalize("NFKC");
        return s.replace(/\s+/g, " ").trim();
    }

    function rebuildKeywordMatchers(): void {
        const list = Array.isArray(Theme.privateKeywords) ? Theme.privateKeywords : [];
        const matchers = [];
        for (let i = 0; i < list.length; i++) {
            const kw = String(list[i] ?? "").trim();
            if (!kw)
                continue;
            const escaped = kw.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
            try {
                // Unicode letter boundaries: catches OTP123456, 2fa_token, and non-ASCII words
                matchers.push(new RegExp("(?<![\\p{L}])" + escaped + "(?![\\p{L}])", "iu"));
            } catch (e) {
                // Fallback if engine lacks Unicode lookbehind
                matchers.push(new RegExp("(^|[^A-Za-z0-9])" + escaped + "($|[^A-Za-z0-9])", "i"));
            }
        }
        _keywordMatchers = matchers;
    }

    function hasPrivateKeyword(text: string): bool {
        const str = text || "";
        if (!str)
            return false;
        const matchers = _keywordMatchers;
        for (let i = 0; i < matchers.length; i++) {
            if (matchers[i].test(str))
                return true;
        }
        return false;
    }

    function isInList(name: string, list: var): bool {
        const lower = (name || "").trim().toLowerCase();
        if (!lower || !Array.isArray(list))
            return false;
        for (let i = 0; i < list.length; i++) {
            const entry = String(list[i] ?? "").trim().toLowerCase();
            if (entry.length > 0 && lower === entry)
                return true;
        }
        return false;
    }

    function _appDisplayName(appName: string, appIcon: string): string {
        const name = stripHtml(appName || "");
        if (name.length > 0)
            return name;
        const icon = stripHtml(appIcon || "");
        if (icon.length > 0) {
            const slash = icon.lastIndexOf("/");
            const base = slash >= 0 ? icon.slice(slash + 1) : icon;
            return base.replace(/\.(png|jpg|jpeg|svg|webp)$/i, "");
        }
        return "";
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

    function clearLiveNotifications(): void {
        _liveEntries = [];
        items = [];
        hiddenPrivateCount = 0;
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
            if (!n || typeof n !== "object")
                continue;
            const rawAppName = stripHtml(String(n.appName || ""));
            const rawAppIcon = stripHtml(String(n.appIcon || ""));
            const appIconBase = _appDisplayName("", rawAppIcon);
            const displayApp = rawAppName || appIconBase || "Unknown";
            const rawSummary = stripHtml(String(n.summary || ""));
            const rawBody = stripHtml(String(n.body || ""));
            const urgency = typeof n.urgency === "number" ? n.urgency : 1;
            const rawTime = n.time !== undefined && n.time !== null ? n.time : "";
            const timeIso = (rawTime && typeof rawTime.toISOString === "function")
                ? rawTime.toISOString()
                : String(rawTime);
            const key = buildSyncKey(n);

            const isCritical = urgency >= 2;
            // Check BOTH appName AND appIcon against privateApps & privateKeywords
            const isPrivateApp = Theme.hidePrivateApps && (
                isInList(rawAppName, Theme.privateApps) ||
                isInList(appIconBase, Theme.privateApps)
            );
            const isSensitiveText =
                hasPrivateKeyword(rawSummary) ||
                hasPrivateKeyword(rawBody) ||
                hasPrivateKeyword(rawAppName) ||
                hasPrivateKeyword(appIconBase);
            // Allowlist check strictly uses exact match (never defaults blank app to "System")
            const isSafeApp = rawAppName.length > 0
                ? isInList(rawAppName, Theme.safeApps)
                : isInList(appIconBase, Theme.safeApps);

            if (Theme.showCriticalOnly && !isCritical)
                continue;

            // Never leak private apps, sensitive text, or unknown apps (even if critical!)
            if (isPrivateApp || isSensitiveText || (!isSafeApp && isCritical)) {
                privCount++;
                continue;
            }

            if (!isSafeApp)
                continue;

            // Only exposed items can be skipped optimistically or in preview mode
            if (skipCounts[key] > 0) {
                skipCounts[key]--;
                continue;
            }

            safeList.push({
                key: key,
                app: displayApp.charAt(0).toUpperCase() + displayApp.slice(1),
                summary: rawSummary || "Notification",
                body: rawBody.length > 96 ? rawBody.slice(0, 93) + "…" : rawBody,
                time: formatRelativeTime(timeIso),
                critical: isCritical
            });
        }

        items = safeList;
        hiddenPrivateCount = privCount;
    }

    Component.onCompleted: rebuildKeywordMatchers()

    // Refresh relative timestamps ("2m", "14m", etc.) every minute while locked
    Timer {
        interval: 60000
        repeat: true
        running: !Theme.greeterMode && Theme.notifsEnabled && (!root.liveMode || root.liveActive)
        onTriggered: root.refresh()
    }

    Timer {
        id: pendingResetTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (!root.liveMode && !dismissIpcProc.running && root._pendingIpcQueue.length === 0) {
                root._pendingDismissCounts = ({});
                root.refresh();
            }
        }
    }

    Process {
        id: dismissIpcProc
        property var lastBatch: []
        onExited: code => {
            if (root.liveMode) {
                lastBatch = [];
                return;
            }
            if (code !== 0) {
                console.warn("custom-greeter: failed to dismiss notification via caelestia IPC (exit " + code + ")");
                // Retain failed keys on queue for next attempt; keep optimistic counts briefly then refresh
                root._pendingIpcQueue = lastBatch.concat(root._pendingIpcQueue);
                lastBatch = [];
                pendingResetTimer.restart();
                return;
            }
            lastBatch = [];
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
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.parseNotifs(text());
            if (!dismissIpcProc.running && root._pendingIpcQueue.length === 0) {
                root._pendingDismissCounts = ({});
                pendingResetTimer.stop();
            }
        }
    }

    onLiveModeChanged: {
        pendingResetTimer.stop();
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
        function onPrivateKeywordsChanged(): void {
            root.rebuildKeywordMatchers();
            root.refresh();
        }
    }
}
