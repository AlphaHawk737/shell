pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common
import "../../lock/custom/services" as LockServices

PageBase {
    id: root

    title: Tr.tr("Lock screen")

    property string lastCustomBackground: ""
    property string lastCustomAvatar: ""
    property int faillockDeny: 3
    property int faillockUnlockSeconds: 600
    property bool fprintInstalled: false
    property bool confirmReset: false

    readonly property bool followCaelestiaWallpaper: LockServices.Theme.customBackground.trim().length === 0
    readonly property bool autoDetectAvatar: LockServices.Theme.customAvatar.trim().length === 0

    function baseName(path: string): string {
        const clean = (path || "").trim();
        if (!clean)
            return "";
        const idx = clean.lastIndexOf("/");
        return idx >= 0 ? clean.slice(idx + 1) : clean;
    }

    function formatUnlockTime(secs: int): string {
        if (secs >= 3600) {
            const h = Math.floor(secs / 3600);
            const m = Math.floor((secs % 3600) / 60);
            return m > 0 ? (h + "h " + m + "m") : (h + "h");
        }
        if (secs >= 60) {
            const m = Math.floor(secs / 60);
            const s = secs % 60;
            return s > 0 ? (m + "m " + s + "s") : (m + "m");
        }
        return secs + "s";
    }

    function parseFaillock(raw: string): void {
        let deny = 3;
        let unlockTime = 600;
        const lines = (raw || "").split("\n");
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].replace(/#.*/, "").trim();
            if (!line)
                continue;
            const eq = line.indexOf("=");
            if (eq < 0)
                continue;
            const key = line.slice(0, eq).trim();
            const val = parseInt(line.slice(eq + 1).trim(), 10);
            if (isNaN(val))
                continue;
            if (key === "deny")
                deny = val;
            else if (key === "unlock_time")
                unlockTime = val;
        }
        faillockDeny = deny;
        faillockUnlockSeconds = unlockTime;
    }

    Component.onCompleted: {
        if (!followCaelestiaWallpaper)
            lastCustomBackground = LockServices.Theme.customBackground;
        if (!autoDetectAvatar)
            lastCustomAvatar = LockServices.Theme.customAvatar;
        fprintCheck.running = true;
    }

    Component.onDestruction: LockServices.Theme.flushPendingConfig()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            target: LockServices.Theme
            function onCustomBackgroundChanged(): void {
                const bg = LockServices.Theme.customBackground.trim();
                if (bg.length > 0)
                    root.lastCustomBackground = bg;
            }
            function onCustomAvatarChanged(): void {
                const av = LockServices.Theme.customAvatar.trim();
                if (av.length > 0)
                    root.lastCustomAvatar = av;
            }
        }

        Timer {
            id: resetConfirmTimer
            interval: 4000
            onTriggered: root.confirmReset = false
        }

        FileView {
            id: faillockFile
            path: "/etc/security/faillock.conf"
            printErrors: false
            onLoaded: root.parseFaillock(text())
        }

        Process {
            id: fprintCheck
            command: ["sh", "-c", "command -v fprintd-verify >/dev/null 2>&1 && echo yes || echo no"]
            stdout: SplitParser {
                onRead: line => {
                    root.fprintInstalled = line.trim() === "yes";
                }
            }
        }

        FileDialog {
            id: wallpaperDialog
            title: Tr.tr("Select lock screen wallpaper")
            filterLabel: Tr.tr("Image files")
            filters: Images.validImageExtensions
            onAccepted: path => {
                root.lastCustomBackground = path;
                LockServices.Theme.updateConfig({ background: path });
            }
        }

        FileDialog {
            id: avatarDialog
            title: Tr.tr("Select lock screen avatar")
            filterLabel: Tr.tr("Image files")
            filters: Images.validImageExtensions
            onAccepted: path => {
                root.lastCustomAvatar = path;
                LockServices.Theme.updateConfig({ avatar: path });
            }
        }

        // === Wallpaper & Atmosphere ===
        SectionHeader {
            first: true
            text: Tr.tr("Wallpaper & atmosphere")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Follow Caelestia wallpaper")
            subtext: Tr.tr("Track the active desktop wallpaper automatically")
            checked: root.followCaelestiaWallpaper
            onToggled: {
                if (checked) {
                    LockServices.Theme.updateConfig({ background: "" });
                } else if (root.lastCustomBackground.length > 0) {
                    LockServices.Theme.updateConfig({ background: root.lastCustomBackground });
                } else {
                    wallpaperDialog.open();
                }
            }
        }

        RowButton {
            icon: "image"
            text: Tr.tr("Custom wallpaper")
            subtext: root.followCaelestiaWallpaper
                ? Tr.tr("Using active Caelestia wallpaper")
                : (root.baseName(LockServices.Theme.customBackground) || LockServices.Theme.customBackground)
            trailingIcon: "folder_open"
            onClicked: wallpaperDialog.open()
        }

        SliderRow {
            icon: "blur_on"
            label: Tr.tr("Rest blur strength")
            valueLabel: Math.round(LockServices.Theme.blurStrength * 100) + "%"
            value: LockServices.Theme.blurStrength
            onMoved: v => LockServices.Theme.updateConfig({ blurStrength: Math.max(0, Math.min(1, v)) })
        }

        StepperRow {
            label: Tr.tr("Blur radius")
            subtext: Tr.tr("Maximum blur kernel radius in pixels")
            value: LockServices.Theme.blurMax
            from: 0
            to: 128
            stepSize: 4
            onMoved: v => LockServices.Theme.updateConfig({ blurMax: v })
        }

        SliderRow {
            icon: "brightness_6"
            label: Tr.tr("Rest dim amount")
            valueLabel: Math.round(LockServices.Theme.dimAmount * 100) + "%"
            value: LockServices.Theme.dimAmount
            onMoved: v => LockServices.Theme.updateConfig({ dimAmount: Math.max(0, Math.min(0.85, v)) })
        }

        SliderRow {
            last: true
            icon: "contrast"
            label: Tr.tr("Unlock dim amount")
            valueLabel: Math.round(LockServices.Theme.activeDimAmount * 100) + "%"
            value: LockServices.Theme.activeDimAmount
            onMoved: v => LockServices.Theme.updateConfig({ activeDimAmount: Math.max(0, Math.min(0.9, v)) })
        }

        // === Clock & Identity ===
        SectionHeader {
            text: Tr.tr("Clock & identity")
        }

        ToggleRow {
            first: true
            text: Tr.tr("24-hour clock")
            subtext: Tr.tr("Display time in 24-hour format on the rest screen")
            checked: LockServices.Theme.clock24Hour
            onToggled: LockServices.Theme.updateConfig({ clock24Hour: checked })
        }

        TextFieldRow {
            label: Tr.tr("Display name")
            subtext: Tr.tr("Shown below your avatar on the unlock screen")
            value: LockServices.Theme.userName
            placeholderText: LockServices.Theme.currentUser
            onEditingFinished: v => {
                if (v !== LockServices.Theme.userName)
                    LockServices.Theme.updateConfig({ userName: v });
            }
        }

        ToggleRow {
            text: Tr.tr("Auto-detect avatar")
            subtext: Tr.tr("Load from ~/.face, ~/.face.icon, or AccountsService")
            checked: root.autoDetectAvatar
            onToggled: {
                if (checked) {
                    LockServices.Theme.updateConfig({ avatar: "" });
                } else if (root.lastCustomAvatar.length > 0) {
                    LockServices.Theme.updateConfig({ avatar: root.lastCustomAvatar });
                } else {
                    avatarDialog.open();
                }
            }
        }

        RowButton {
            icon: "account_circle"
            text: Tr.tr("Custom avatar")
            subtext: root.autoDetectAvatar
                ? Tr.tr("Auto-detected")
                : (root.baseName(LockServices.Theme.customAvatar) || LockServices.Theme.customAvatar)
            trailingIcon: "folder_open"
            onClicked: avatarDialog.open()
        }

        StepperRow {
            last: true
            label: Tr.tr("Idle reset timeout")
            subtext: Tr.tr("Seconds before returning to the rest screen when empty")
            value: LockServices.Theme.idleResetSeconds
            from: 5
            to: 120
            stepSize: 1
            onMoved: v => LockServices.Theme.updateConfig({ idleResetSeconds: v })
        }

        // === Notifications & Privacy ===
        SectionHeader {
            text: Tr.tr("Notifications & privacy")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Show notifications on lock screen")
            subtext: Tr.tr("Syncs dismissal with Caelestia's notification drawer")
            checked: LockServices.Theme.notifsEnabled
            onToggled: LockServices.Theme.updateConfig({ notifications: { enabled: checked } })
        }

        ToggleRow {
            enabled: LockServices.Theme.notifsEnabled
            opacity: enabled ? 1 : 0.5
            text: Tr.tr("Critical alerts only")
            subtext: Tr.tr("Only surface urgent notifications while locked")
            checked: LockServices.Theme.showCriticalOnly
            onToggled: LockServices.Theme.updateConfig({ notifications: { showCriticalOnly: checked } })
        }

        ToggleRow {
            enabled: LockServices.Theme.notifsEnabled
            opacity: enabled ? 1 : 0.5
            text: Tr.tr("Hide private apps")
            subtext: Tr.tr("Block messaging, mail, and browser content on the lock screen")
            checked: LockServices.Theme.hidePrivateApps
            onToggled: LockServices.Theme.updateConfig({ notifications: { hidePrivateApps: checked } })
        }

        ToggleRow {
            enabled: LockServices.Theme.notifsEnabled
            opacity: enabled ? 1 : 0.5
            text: Tr.tr("Show redacted private count")
            subtext: Tr.tr("Display a non-clearable summary of hidden alerts")
            checked: LockServices.Theme.showRedactedPrivateCount
            onToggled: LockServices.Theme.updateConfig({ notifications: { showRedactedPrivateCount: checked } })
        }

        NavRow {
            last: true
            icon: "shield"
            text: Tr.tr("Privacy filter lists")
            subtext: Tr.tr("%1 safe · %2 private · %3 keywords")
                .arg(LockServices.Theme.safeApps.length)
                .arg(LockServices.Theme.privateApps.length)
                .arg(LockServices.Theme.privateKeywords.length)
            onClicked: root.nState.openSubPage(1)
        }

        // === Security & Actions ===
        SectionHeader {
            text: Tr.tr("Security & actions")
        }

        InfoRow {
            first: true
            icon: "gpp_maybe"
            label: Tr.tr("Account lockout policy")
            subtext: Tr.tr("Read directly from /etc/security/faillock.conf")
            value: root.faillockDeny === 0
                ? Tr.tr("Disabled")
                : Tr.tr("%1 tries · %2").arg(root.faillockDeny).arg(root.formatUnlockTime(root.faillockUnlockSeconds))
        }

        InfoRow {
            icon: "fingerprint"
            label: Tr.tr("Fingerprint unlock")
            subtext: Tr.tr("fprintd only (no camera unlock)")
            value: root.fprintInstalled ? Tr.tr("Installed") : Tr.tr("Not installed")
        }

        RowButton {
            icon: "lock"
            text: Tr.tr("Lock now")
            subtext: Tr.tr("Lock the current session immediately")
            onClicked: Quickshell.execDetached(["caelestia", "shell", "ipc", "call", "lock", "lock"])
        }

        RowButton {
            icon: "visibility"
            text: Tr.tr("Preview lock screen")
            subtext: Tr.tr("Open interactive preview window without locking")
            onClicked: Quickshell.execDetached(["quickshell", "-p", "/home/Aarnav/Projects/custom-greeter"])
        }

        RowButton {
            last: true
            icon: "restart_alt"
            iconLabel.color: root.confirmReset ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            text: root.confirmReset ? Tr.tr("Click again to reset settings") : Tr.tr("Reset to defaults")
            subtext: Tr.tr("Restores default lock screen settings and filter lists")
            onClicked: {
                if (root.confirmReset) {
                    resetConfirmTimer.stop();
                    root.confirmReset = false;
                    LockServices.Theme.resetToDefaults();
                } else {
                    root.confirmReset = true;
                    resetConfirmTimer.restart();
                }
            }
        }

        // === Sync info footer ===
        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            text: Tr.tr("Changes sync live with modules/lock/custom/config.json in both directions. Cold-boot greetd stays separate — run install-greeter.sh to update /usr/share/custom-greeter/.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }
    }
}
