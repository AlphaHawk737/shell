pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components.misc
import qs.services
import qs.utils

Singleton {
    id: root

    property list<NotifData> list: []
    readonly property list<NotifData> notClosed: list.filter(n => !n.closed)
    readonly property list<NotifData> popups: list.filter(n => n.popup)

    property bool loaded
    signal contentChanged()

    function notifyContentChanged(): void {
        if (loaded)
            saveTimer.restart();
        contentChanged();
    }

    function hasFullscreen(): bool {
        for (const monitor of Hypr.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }

    function shouldShowPopup(): bool {
        if (PersistentState.doNotDisturb || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        return true;
    }

    function syncKeyOf(n: NotifData): string {
        const t = n.time ? (typeof n.time.toISOString === "function" ? n.time.toISOString() : String(n.time)) : "";
        return JSON.stringify([t, String(n.appName || ""), String(n.appIcon || ""), String(n.summary || ""), String(n.body || "")]);
    }

    function dismissByKeys(keys: var): int {
        if (!keys || typeof keys === "string" || typeof keys.length !== "number" || keys.length === 0)
            return 0;

        const counts = Object.create(null);
        for (let i = 0; i < keys.length; i++) {
            if (typeof keys[i] !== "string" || !keys[i])
                continue;
            const k = keys[i];
            counts[k] = (counts[k] || 0) + 1;
        }

        const toRemove = new Set();
        let closedCount = 0;
        const snapshot = root.notClosed.slice();
        for (let i = 0; i < snapshot.length; i++) {
            const notif = snapshot[i];
            const k = root.syncKeyOf(notif);
            if (counts[k] > 0) {
                counts[k]--;
                notif.closed = true;
                closedCount++;
                if (notif.locks.size === 0)
                    toRemove.add(notif);
            }
        }
        if (toRemove.size > 0) {
            // Reassign Notifs.list ONCE (O(N) instead of O(N^2))
            root.list = root.list.filter(n => !toRemove.has(n));
            for (const notif of toRemove) {
                notif.notification?.dismiss();
                notif.destroy();
            }
        } else if (closedCount > 0 && loaded) {
            saveTimer.restart();
            contentChanged();
        }
        return closedCount;
    }

    onListChanged: {
        if (loaded)
            saveTimer.restart();
    }

    Connections {
        function onDoNotDisturbChanged(): void {
            if (!GlobalConfig.utilities.toasts.dndChanged)
                return;

            if (PersistentState.doNotDisturb)
                Toaster.toast(Tr.tr("Do not disturb enabled"), Tr.tr("Popup notifications are now disabled"), "do_not_disturb_on");
            else
                Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications are now enabled"), "do_not_disturb_off");
        }

        target: PersistentState
    }

    Timer {
        id: saveTimer

        interval: 1000
        onTriggered: storage.setText(JSON.stringify(root.notClosed.map(n => ({
                    time: n.time,
                    notificationId: n.notificationId,
                    summary: n.summary,
                    body: n.body,
                    appIcon: n.appIcon,
                    appName: n.appName,
                    image: n.image,
                    expireTimeout: n.expireTimeout,
                    urgency: n.urgency,
                    resident: n.resident,
                    hasActionIcons: n.hasActionIcons,
                    actions: n.actions
                }))))
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: notif => {
            notif.tracked = true;

            const comp = notifComp.createObject(root, {
                popup: root.shouldShowPopup(),
                notification: notif
            });
            root.list = [comp, ...root.list];
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/notifs.json`
        onLoaded: {
            const items = [];
            try {
                const data = JSON.parse(text());
                if (Array.isArray(data)) {
                    for (const notif of data) {
                        if (!notif || typeof notif !== "object")
                            continue;
                        const properties = Object.assign({}, notif);

                        // Backwards compatibility for old notifications
                        if (properties.notificationId === undefined && properties.id !== undefined)
                            properties.notificationId = properties.id;

                        delete properties.id;
                        const obj = notifComp.createObject(root, properties);
                        if (obj)
                            items.push(obj);
                    }
                    items.sort((a, b) => {
                        const ta = a.time ? a.time.getTime() : 0;
                        const tb = b.time ? b.time.getTime() : 0;
                        return (isNaN(tb) ? 0 : tb) - (isNaN(ta) ? 0 : ta);
                    });
                }
            } catch (e) {
                console.warn("Notifs: failed to parse notifs.json:", e);
            } finally {
                root.list = items;
                root.loaded = true;
            }
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                Qt.callLater(() => setText("[]"));
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: {
            for (const notif of root.list.slice())
                notif.close();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: "Toggle do not disturb"
        onPressed: {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }
    }

    IpcHandler {
        function clear(): void {
            for (const notif of root.list.slice())
                notif.close();
        }

        function dismissKeys(keysJson: string): void {
            try {
                const parsed = JSON.parse(keysJson);
                const keys = Array.isArray(parsed)
                    ? parsed
                    : (parsed && Array.isArray(parsed.keys) ? parsed.keys : (typeof parsed === "string" ? [parsed] : null));
                if (keys)
                    root.dismissByKeys(keys);
            } catch (e) {
                console.warn("Notifs.dismissKeys: invalid JSON:", e);
            }
        }

        function isDndEnabled(): bool {
            return PersistentState.doNotDisturb;
        }

        function toggleDnd(): void {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }

        function enableDnd(): void {
            PersistentState.doNotDisturb = true;
        }

        function disableDnd(): void {
            PersistentState.doNotDisturb = false;
        }

        target: "notifs"
    }

    Component {
        id: notifComp

        NotifData {}
    }
}
