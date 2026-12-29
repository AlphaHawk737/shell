pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string configPath: decodeURIComponent(Qt.resolvedUrl("../config.json").toString().replace(/^file:\/\//, ""))
    readonly property string schemePath: homeDir + "/.local/state/caelestia/scheme.json"
    readonly property string wallpaperLinkPath: homeDir + "/.local/state/caelestia/wallpaper/path.txt"
    readonly property string fallbackWallpaper: homeDir + "/.local/state/caelestia/wallpaper/current"

    // User config values (editable in config.json)
    property bool greeterMode: false
    property string customBackground: ""
    property string customAvatar: ""
    property string customFontsDir: ""
    property string backgroundMode: "dynamic"
    property real blurStrength: 1.0
    property int blurMax: 64
    property real dimAmount: 0.0
    property real activeDimAmount: 0.08
    property bool clock24Hour: true
    property string userName: "Aarnav"
    property string greeting: "Welcome back"
    property int idleResetSeconds: 18

    // Notification privacy config
    property bool notifsEnabled: true
    property bool showCriticalOnly: false
    property bool hidePrivateApps: true
    property var privateApps: [
        "discord", "signal", "telegram", "whatsapp", "slack",
        "element", "thunderbird", "google chrome", "firefox", "brave"
    ]
    property var safeApps: [
        "system", "caelestia", "battery", "power", "network",
        "bluetooth", "pacman", "alarm", "timer", "clock", "calendar", "hyprland"
    ]
    property var privateKeywords: [
        "otp", "code", "password", "verification", "2fa", "pin",
        "bank", "payment", "secret", "token", "login", "sign in"
    ]
    property bool showRedactedPrivateCount: true

    // Live wallpaper path (manual override wins if set)
    property string detectedWallpaper: ""
    readonly property string wallpaperPath: {
        const chosen = customBackground.trim();
        if (chosen.length > 0)
            return chosen.startsWith("~") ? chosen.replace("~", homeDir) : chosen;
        if (detectedWallpaper.trim().length > 0)
            return detectedWallpaper.trim();
        return fallbackWallpaper;
    }
    readonly property string wallpaperSource: wallpaperPath.startsWith("file://")
        ? wallpaperPath
        : "file://" + wallpaperPath

    // User avatar auto-detection (explicit config override -> ~/.face -> ~/.face.icon -> AccountsService)
    readonly property string currentUser: Quickshell.env("USER")
    readonly property var avatarCandidates: {
        const list = [];
        if (customAvatar.trim().length > 0)
            list.push(customAvatar.trim());
        list.push(homeDir + "/.face");
        list.push(homeDir + "/.face.icon");
        list.push("/var/lib/AccountsService/icons/" + currentUser);
        return list;
    }

    // Live Caelestia dynamic palette (with clean neutral fallbacks)
    property color surface: "#0c0e12"
    property color surfaceContainer: "#161a1f"
    property color surfaceContainerHigh: "#1c2026"
    property color textColor: "#eef1f6"
    property color textMuted: "#b8bec9"
    property color primary: "#afc9eb"
    property color secondary: "#bbc7db"
    property color tertiary: "#e3dbff"
    property color error: "#fa746f"
    property color success: "#b5ccba"

    // Font loaders: RedHatDisplay (UI), GoogleSansFlex (Clock), RedHatMono (Date/meta)
    // In greeterMode, prefers bundled fontsDir from config.json so the unprivileged greeter user works without /home access.
    readonly property string _redHatUrl: customFontsDir.trim().length > 0
        ? ("file://" + customFontsDir.trim() + "/RedHatDisplay[wght].ttf")
        : ("file://" + root.homeDir + "/sddm-tests/SilentSDDM/fonts/redhat-vf/RedHatDisplay[wght].ttf")
    readonly property string _sansFlexUrl: customFontsDir.trim().length > 0
        ? ("file://" + customFontsDir.trim() + "/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
        : "file:///etc/xdg/quickshell/caelestia/assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf"
    readonly property string _redHatMonoUrl: customFontsDir.trim().length > 0
        ? ("file://" + customFontsDir.trim() + "/RedHatMono-Medium.otf")
        : ("file://" + root.homeDir + "/sddm-tests/SilentSDDM/fonts/redhat/RedHatMono-Medium.otf")

    FontLoader {
        id: redHatLoader
        source: root._redHatUrl
    }
    FontLoader {
        id: sansFlexLoader
        source: root._sansFlexUrl
    }
    FontLoader {
        id: redHatMonoLoader
        source: root._redHatMonoUrl
    }
    readonly property string fontFamily: redHatLoader.status === FontLoader.Ready
        ? redHatLoader.name
        : (sansFlexLoader.status === FontLoader.Ready ? sansFlexLoader.name : "sans-serif")
    readonly property string clockFontFamily: sansFlexLoader.status === FontLoader.Ready
        ? sansFlexLoader.name
        : fontFamily
    readonly property string monoFontFamily: redHatMonoLoader.status === FontLoader.Ready
        ? redHatMonoLoader.name
        : "JetBrainsMono Nerd Font"

    function loadConfig(raw: string): void {
        if (!raw || !raw.trim())
            return;
        try {
            const cfg = JSON.parse(raw);
            if (typeof cfg.greeterMode === "boolean") greeterMode = cfg.greeterMode;
            if (typeof cfg.background === "string") customBackground = cfg.background;
            if (typeof cfg.avatar === "string") customAvatar = cfg.avatar;
            if (typeof cfg.fontsDir === "string") customFontsDir = cfg.fontsDir;
            if (typeof cfg.backgroundMode === "string") backgroundMode = cfg.backgroundMode;
            if (typeof cfg.blurStrength === "number") blurStrength = Math.max(0, Math.min(1, cfg.blurStrength));
            if (typeof cfg.blurMax === "number") blurMax = Math.max(0, Math.min(128, Math.round(cfg.blurMax)));
            if (typeof cfg.dimAmount === "number") dimAmount = Math.max(0, Math.min(0.85, cfg.dimAmount));
            if (typeof cfg.activeDimAmount === "number") activeDimAmount = Math.max(0, Math.min(0.9, cfg.activeDimAmount));
            if (typeof cfg.clock24Hour === "boolean") clock24Hour = cfg.clock24Hour;
            if (typeof cfg.userName === "string") userName = cfg.userName;
            if (typeof cfg.greeting === "string") greeting = cfg.greeting;
            if (typeof cfg.idleResetSeconds === "number") idleResetSeconds = Math.max(5, Math.round(cfg.idleResetSeconds));

            if (cfg.notifications) {
                const n = cfg.notifications;
                if (typeof n.enabled === "boolean") notifsEnabled = n.enabled;
                if (typeof n.showCriticalOnly === "boolean") showCriticalOnly = n.showCriticalOnly;
                if (typeof n.hidePrivateApps === "boolean") hidePrivateApps = n.hidePrivateApps;
                if (Array.isArray(n.privateApps)) privateApps = n.privateApps;
                if (Array.isArray(n.safeApps)) safeApps = n.safeApps;
                if (Array.isArray(n.privateKeywords)) privateKeywords = n.privateKeywords;
                if (typeof n.showRedactedPrivateCount === "boolean") showRedactedPrivateCount = n.showRedactedPrivateCount;
            }
        } catch (e) {
            console.warn("custom-greeter: failed to parse config.json:", e);
        }
    }

    function loadScheme(raw: string): void {
        if (!raw || !raw.trim())
            return;
        try {
            const scheme = JSON.parse(raw);
            const c = scheme.colours;
            if (!c)
                return;
            if (c.surface) surface = "#" + c.surface;
            if (c.surfaceContainer) surfaceContainer = "#" + c.surfaceContainer;
            if (c.surfaceContainerHigh) surfaceContainerHigh = "#" + c.surfaceContainerHigh;
            if (c.onSurface) textColor = "#" + c.onSurface;
            if (c.onSurfaceVariant) textMuted = "#" + c.onSurfaceVariant;
            if (c.primary) primary = "#" + c.primary;
            if (c.secondary) secondary = "#" + c.secondary;
            if (c.tertiary) tertiary = "#" + c.tertiary;
            if (c.error) error = "#" + c.error;
            if (c.success) success = "#" + c.success;
        } catch (e) {
            console.warn("custom-greeter: failed to parse scheme.json:", e);
        }
    }

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadConfig(text())
    }

    FileView {
        id: schemeFile
        path: root.greeterMode ? "" : root.schemePath
        watchChanges: !root.greeterMode
        onFileChanged: reload()
        onLoaded: root.loadScheme(text())
    }

    FileView {
        id: wallpaperFile
        path: root.greeterMode ? "" : root.wallpaperLinkPath
        watchChanges: !root.greeterMode
        onFileChanged: reload()
        onLoaded: {
            const p = text().trim();
            if (p.length > 0)
                root.detectedWallpaper = p;
        }
    }
}
