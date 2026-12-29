pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string notifsPath: Quickshell.env("HOME") + "/.local/state/caelestia/notifs.json"

    // Visible safe, important notifications for lock screen
    property var items: []
    // Count of private/sensitive notifications intentionally redacted
    property int hiddenPrivateCount: 0
    // IDs dismissed locally from the lock screen view (doesn't delete desktop history)
    property var dismissedKeys: ({})
    // Local DND / mute toggle for lock screen notification indicator
    property bool muted: false

    readonly property int visibleCount: items.length
    readonly property int badgeCount: muted ? 0 : (items.length + (Theme.showRedactedPrivateCount && hiddenPrivateCount > 0 ? 1 : 0))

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
        const next = Object.assign({}, dismissedKeys);
        for (let i = 0; i < items.length; i++) {
            next[items[i].key] = true;
        }
        next["__private_summary__"] = true;
        dismissedKeys = next;
        refreshFromCache();
    }

    function dismissItem(key: string): void {
        if (!key)
            return;
        const next = Object.assign({}, dismissedKeys);
        next[key] = true;
        dismissedKeys = next;
        refreshFromCache();
    }

    function dismissPrivateSummary(): void {
        const next = Object.assign({}, dismissedKeys);
        next["__private_summary__"] = true;
        dismissedKeys = next;
        refreshFromCache();
    }

    property string _lastRaw: ""

    function refreshFromCache(): void {
        parseNotifs(_lastRaw);
    }

    function parseNotifs(raw: string): void {
        _lastRaw = raw || "";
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

        const safeList = [];
        let privCount = 0;

        for (let i = 0; i < parsed.length; i++) {
            const n = parsed[i];
            const app = String(n.appName || n.appIcon || "System").trim();
            const rawSummary = stripHtml(String(n.summary || ""));
            const rawBody = stripHtml(String(n.body || ""));
            const urgency = typeof n.urgency === "number" ? n.urgency : 1;
            const time = String(n.time || "");
            const key = time + "|" + app + "|" + rawSummary;

            if (dismissedKeys[key])
                continue;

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

            safeList.push({
                key: key,
                app: app.charAt(0).toUpperCase() + app.slice(1),
                summary: rawSummary || "Notification",
                body: rawBody.length > 96 ? rawBody.slice(0, 93) + "…" : rawBody,
                time: formatRelativeTime(time),
                critical: isCritical
            });
        }

        items = safeList;
        hiddenPrivateCount = dismissedKeys["__private_summary__"] ? 0 : privCount;
    }

    // Refresh relative timestamps ("2m", "14m", etc.) every minute while locked
    Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: {
            if (root._lastRaw.length > 0)
                root.refreshFromCache();
        }
    }

    FileView {
        id: notifsFile
        path: Theme.greeterMode ? "" : root.notifsPath
        watchChanges: !Theme.greeterMode
        onFileChanged: reload()
        onLoaded: root.parseNotifs(text())
    }

    Connections {
        target: Theme
        function onNotifsEnabledChanged(): void { root.refreshFromCache(); }
        function onShowCriticalOnlyChanged(): void { root.refreshFromCache(); }
        function onHidePrivateAppsChanged(): void { root.refreshFromCache(); }
        function onPrivateAppsChanged(): void { root.refreshFromCache(); }
        function onSafeAppsChanged(): void { root.refreshFromCache(); }
        function onPrivateKeywordsChanged(): void { root.refreshFromCache(); }
    }
}
