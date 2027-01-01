pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string currentUser: Quickshell.env("USER") || Quickshell.env("LOGNAME") || ""
    readonly property string configPath: decodeURIComponent(Qt.resolvedUrl("../config.json").toString().replace(/^file:\/\//, ""))
    readonly property string schemePath: homeDir.length > 0 ? (homeDir + "/.local/state/caelestia/scheme.json") : ""
    readonly property string wallpaperLinkPath: homeDir.length > 0 ? (homeDir + "/.local/state/caelestia/wallpaper/path.txt") : ""
    readonly property string fallbackWallpaper: homeDir.length > 0 ? (homeDir + "/.local/state/caelestia/wallpaper/current") : ""

    // Default values (security-first: no generic notify-send or private calendar titles in default allowlist)
    readonly property var defaultPrivateApps: [
        "discord", "signal", "telegram", "whatsapp", "slack",
        "element", "thunderbird", "mailspring", "google chrome",
        "chromium", "firefox", "brave", "zen"
    ]
    readonly property var defaultSafeApps: [
        "system", "caelestia", "battery", "power", "network",
        "networkmanager", "bluetooth", "pacman", "yay", "paru",
        "alarm", "timer", "clock", "reminder",
        "systemd", "udev", "hyprland", "quickshell"
    ]
    readonly property var defaultPrivateKeywords: [
        "otp", "code", "password", "verification", "2fa", "pin",
        "bank", "payment", "secret", "token", "login", "sign in"
    ]

    // Preserved raw JSON object so hard-edited unknown keys survive Nexus saves
    property var _rawConfig: ({})
    property string _lastSerialized: ""
    property bool _hasLoadedConfig: false
    property int _userEditRevision: 0

    // User config values (editable in config.json or Nexus Lock Screen page)
    property bool greeterMode: Quickshell.env("CUSTOM_GREETER_MODE") === "1"
    property string loginUser: "Aarnav"
    property string customBackground: ""
    property string customAvatar: ""
    property string customFontsDir: ""
    property string backgroundMode: "wallpaper"
    property real blurStrength: 1.0
    property int blurMax: 64
    property real dimAmount: 0.12
    property real activeDimAmount: 0.20
    property bool clock24Hour: true
    property bool useLoginName: false
    property string userName: "Aarnav"
    readonly property string displayName: {
        // In cold-boot greeterMode, $USER is "greeter" — NEVER show that under the avatar!
        if (!root.greeterMode && root.useLoginName && root.currentUser.length > 0)
            return root.currentUser;
        if (root.userName.trim().length > 0)
            return root.userName.trim();
        return root.greeterMode ? root.loginUser : (root.currentUser || root.loginUser);
    }
    property string greeting: "Welcome back"
    property int idleResetSeconds: 18
    property bool syncToGreeter: false
    property int greeterSyncDelaySeconds: 6

    // Notification privacy config
    property bool notifsEnabled: true
    property bool showCriticalOnly: false
    property bool hidePrivateApps: true
    property var privateApps: defaultPrivateApps.slice()
    property var safeApps: defaultSafeApps.slice()
    property var privateKeywords: defaultPrivateKeywords.slice()
    property bool showRedactedPrivateCount: true

    // Safe path & URL helpers
    function normalizePath(raw: string): string {
        if (!raw || typeof raw !== "string")
            return "";
        let p = raw.trim();
        if (p.startsWith("file://"))
            p = decodeURIComponent(p.slice(7));
        if (p === "~" && homeDir.length > 0)
            p = homeDir;
        else if (p.startsWith("~/") && homeDir.length > 0)
            p = homeDir + p.slice(1);
        return p;
    }

    function toFileUrl(raw: string): string {
        const p = normalizePath(raw);
        if (!p)
            return "";
        return "file://" + p.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function isPlainObject(v): bool {
        return !!v && typeof v === "object" && !Array.isArray(v);
    }

    function clampNum(val, lo: real, hi: real, fallback: real): real {
        if (typeof val !== "number" || !Number.isFinite(val))
            return fallback;
        return Math.max(lo, Math.min(hi, val));
    }

    function normHex(val): string {
        if (typeof val !== "string")
            return "";
        const cleaned = val.trim().replace(/^#+/, "");
        return /^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(cleaned) ? ("#" + cleaned) : "";
    }

    // Ensure dynamic scheme accents stay legible on dark-glass lock UI even under light themes
    function darkGlassAccent(c: color, minLightness: real): color {
        if (c.hslLightness >= minLightness)
            return c;
        return Qt.hsla(c.hslHue, Math.max(0.35, c.hslSaturation), minLightness, 1.0);
    }

    // Live wallpaper path (manual override wins if set; wait until config loads so /home isn't probed on cold boot)
    property string detectedWallpaper: ""
    readonly property string wallpaperPath: {
        if (!root._hasLoadedConfig)
            return "";
        const chosen = normalizePath(customBackground);
        if (chosen.length > 0)
            return chosen;
        if (!root.greeterMode && detectedWallpaper.trim().length > 0)
            return normalizePath(detectedWallpaper);
        return root.greeterMode ? "" : fallbackWallpaper;
    }
    readonly property string wallpaperSource: wallpaperPath.length > 0 ? toFileUrl(wallpaperPath) : ""

    // User avatar auto-detection (never probes /home in greeterMode!)
    readonly property var avatarCandidates: {
        if (!root._hasLoadedConfig)
            return [];
        const list = [];
        const custom = normalizePath(customAvatar);
        if (custom.length > 0)
            list.push(custom);
        if (!root.greeterMode && root.homeDir.length > 0) {
            list.push(root.homeDir + "/.face");
            list.push(root.homeDir + "/.face.icon");
        }
        if (!root.greeterMode && root.currentUser.length > 0)
            list.push("/var/lib/AccountsService/icons/" + root.currentUser);
        return list;
    }

    // Live Caelestia dynamic palette (dark-glass safe accent fallbacks)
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

    // Font loaders: lazy-instantiated only after config.json loads so cold-boot never hits /tmp or "" URLs
    readonly property string _redHatUrl: !root._hasLoadedConfig ? "" : (
        customFontsDir.trim().length > 0
            ? toFileUrl(customFontsDir.trim() + "/RedHatDisplay[wght].ttf")
            : (!root.greeterMode && root.homeDir.length > 0
                ? toFileUrl(root.homeDir + "/sddm-tests/SilentSDDM/fonts/redhat-vf/RedHatDisplay[wght].ttf")
                : "")
    )
    readonly property string _sansFlexUrl: !root._hasLoadedConfig ? "" : (
        customFontsDir.trim().length > 0
            ? toFileUrl(customFontsDir.trim() + "/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
            : toFileUrl("/etc/xdg/quickshell/caelestia/assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
    )
    readonly property string _redHatMonoUrl: !root._hasLoadedConfig ? "" : (
        customFontsDir.trim().length > 0
            ? toFileUrl(customFontsDir.trim() + "/RedHatMono-Medium.otf")
            : (!root.greeterMode && root.homeDir.length > 0
                ? toFileUrl(root.homeDir + "/sddm-tests/SilentSDDM/fonts/redhat/RedHatMono-Medium.otf")
                : "")
    )

    Loader {
        id: redHatLoaderWrap
        active: root._hasLoadedConfig && root._redHatUrl.length > 0
        sourceComponent: FontLoader {
            source: root._redHatUrl
            onStatusChanged: {
                if (status === FontLoader.Error)
                    console.warn("custom-greeter: failed to load UI font:", root._redHatUrl);
            }
        }
    }
    Loader {
        id: sansFlexLoaderWrap
        active: root._hasLoadedConfig && root._sansFlexUrl.length > 0
        sourceComponent: FontLoader {
            source: root._sansFlexUrl
            onStatusChanged: {
                if (status === FontLoader.Error)
                    console.warn("custom-greeter: failed to load clock font:", root._sansFlexUrl);
            }
        }
    }
    Loader {
        id: redHatMonoLoaderWrap
        active: root._hasLoadedConfig && root._redHatMonoUrl.length > 0
        sourceComponent: FontLoader {
            source: root._redHatMonoUrl
            onStatusChanged: {
                if (status === FontLoader.Error)
                    console.warn("custom-greeter: failed to load mono font:", root._redHatMonoUrl);
            }
        }
    }
    readonly property FontLoader _redHatLoader: redHatLoaderWrap.item as FontLoader
    readonly property FontLoader _sansFlexLoader: sansFlexLoaderWrap.item as FontLoader
    readonly property FontLoader _redHatMonoLoader: redHatMonoLoaderWrap.item as FontLoader
    readonly property string fontFamily: (_redHatLoader && _redHatLoader.status === FontLoader.Ready)
        ? _redHatLoader.name
        : ((_sansFlexLoader && _sansFlexLoader.status === FontLoader.Ready) ? _sansFlexLoader.name : "sans-serif")
    readonly property string clockFontFamily: (_sansFlexLoader && _sansFlexLoader.status === FontLoader.Ready)
        ? _sansFlexLoader.name
        : fontFamily
    readonly property string monoFontFamily: (_redHatMonoLoader && _redHatMonoLoader.status === FontLoader.Ready)
        ? _redHatMonoLoader.name
        : "monospace"

    function _cleanStringList(val): var {
        if (!Array.isArray(val))
            return [];
        const out = [];
        const seen = Object.create(null);
        for (let i = 0; i < val.length; i++) {
            const s = String(val[i] ?? "").trim().toLowerCase();
            if (s.length > 0 && !seen[s]) {
                seen[s] = true;
                out.push(s);
            }
        }
        return out;
    }

    function _cloneObject(obj): var {
        if (!isPlainObject(obj))
            return {};
        try {
            const cloned = JSON.parse(JSON.stringify(obj));
            return isPlainObject(cloned) ? cloned : {};
        } catch (e) {
            return {};
        }
    }

    function loadConfig(raw: string): void {
        if (!raw || !raw.trim())
            return;
        // Skip redundant re-parse of our own exact write
        if (root._lastSerialized.length > 0 && raw === root._lastSerialized)
            return;
        try {
            const cfg = JSON.parse(raw);
            if (!isPlainObject(cfg)) {
                console.warn("custom-greeter: config.json root must be a JSON object");
                return;
            }
            _rawConfig = cfg;
            if (typeof cfg.greeterMode === "boolean") greeterMode = cfg.greeterMode;
            if (typeof cfg.loginUser === "string" && cfg.loginUser.trim().length > 0) loginUser = cfg.loginUser.trim();
            if (typeof cfg.background === "string") customBackground = cfg.background;
            if (typeof cfg.avatar === "string") customAvatar = cfg.avatar;
            if (typeof cfg.fontsDir === "string") customFontsDir = cfg.fontsDir;
            if (typeof cfg.backgroundMode === "string") backgroundMode = cfg.backgroundMode;
            blurStrength = clampNum(cfg.blurStrength, 0.0, 1.0, blurStrength);
            blurMax = Math.round(clampNum(cfg.blurMax, 0, 128, blurMax));
            dimAmount = clampNum(cfg.dimAmount, 0.0, 0.85, dimAmount);
            activeDimAmount = clampNum(cfg.activeDimAmount, 0.0, 0.90, activeDimAmount);
            if (typeof cfg.clock24Hour === "boolean") clock24Hour = cfg.clock24Hour;
            if (typeof cfg.useLoginName === "boolean") useLoginName = cfg.useLoginName;
            if (typeof cfg.userName === "string") userName = cfg.userName;
            if (typeof cfg.greeting === "string") greeting = cfg.greeting;
            idleResetSeconds = Math.round(clampNum(cfg.idleResetSeconds, 5, 120, idleResetSeconds));
            if (typeof cfg.syncToGreeter === "boolean") syncToGreeter = cfg.syncToGreeter;
            greeterSyncDelaySeconds = Math.round(clampNum(cfg.greeterSyncDelaySeconds, 2, 30, greeterSyncDelaySeconds));

            if (isPlainObject(cfg.notifications)) {
                const n = cfg.notifications;
                if (typeof n.enabled === "boolean") notifsEnabled = n.enabled;
                if (typeof n.showCriticalOnly === "boolean") showCriticalOnly = n.showCriticalOnly;
                if (typeof n.hidePrivateApps === "boolean") hidePrivateApps = n.hidePrivateApps;
                if (Array.isArray(n.privateApps)) privateApps = _cleanStringList(n.privateApps);
                if (Array.isArray(n.safeApps)) safeApps = _cleanStringList(n.safeApps);
                if (Array.isArray(n.privateKeywords)) privateKeywords = _cleanStringList(n.privateKeywords);
                if (typeof n.showRedactedPrivateCount === "boolean") showRedactedPrivateCount = n.showRedactedPrivateCount;
            }
            _hasLoadedConfig = true;
        } catch (e) {
            console.warn("custom-greeter: failed to parse config.json:", e);
        }
    }

    function serializeConfig(): var {
        const cfg = _cloneObject(_rawConfig);
        if (root.greeterMode) {
            cfg.greeterMode = true;
            delete cfg.syncToGreeter;
            delete cfg.greeterSyncDelaySeconds;
        } else {
            delete cfg.greeterMode;
            cfg.syncToGreeter = syncToGreeter;
            cfg.greeterSyncDelaySeconds = greeterSyncDelaySeconds;
        }

        cfg.loginUser = loginUser;
        cfg.background = customBackground;
        if (customAvatar.trim().length > 0)
            cfg.avatar = customAvatar.trim();
        else
            delete cfg.avatar;
        if (customFontsDir.trim().length > 0)
            cfg.fontsDir = customFontsDir.trim();
        else
            delete cfg.fontsDir;

        cfg.backgroundMode = backgroundMode;
        cfg.blurStrength = Math.round(blurStrength * 100) / 100;
        cfg.blurMax = blurMax;
        cfg.dimAmount = Math.round(dimAmount * 100) / 100;
        cfg.activeDimAmount = Math.round(activeDimAmount * 100) / 100;
        cfg.clock24Hour = clock24Hour;
        if (root.useLoginName && !root.greeterMode)
            cfg.useLoginName = true;
        else
            delete cfg.useLoginName;
        cfg.userName = userName;
        cfg.greeting = greeting;
        cfg.idleResetSeconds = idleResetSeconds;

        const notifs = _cloneObject(cfg.notifications);
        notifs.enabled = notifsEnabled;
        notifs.showCriticalOnly = showCriticalOnly;
        notifs.hidePrivateApps = hidePrivateApps;
        notifs.privateApps = privateApps;
        notifs.safeApps = safeApps;
        notifs.privateKeywords = privateKeywords;
        notifs.showRedactedPrivateCount = showRedactedPrivateCount;
        cfg.notifications = notifs;

        return cfg;
    }

    function updateConfig(patch: var, affectsGreeter): void {
        if (!isPlainObject(patch) || root.greeterMode)
            return;
        const shouldSync = affectsGreeter !== false;

        let touchedGreeter = false;
        if (typeof patch.background === "string") { customBackground = patch.background; touchedGreeter = true; }
        if (typeof patch.avatar === "string") { customAvatar = patch.avatar; touchedGreeter = true; }
        if (typeof patch.backgroundMode === "string") { backgroundMode = patch.backgroundMode; touchedGreeter = true; }
        if (typeof patch.blurStrength === "number" && Number.isFinite(patch.blurStrength)) { blurStrength = clampNum(patch.blurStrength, 0, 1, blurStrength); touchedGreeter = true; }
        if (typeof patch.blurMax === "number" && Number.isFinite(patch.blurMax)) { blurMax = Math.round(clampNum(patch.blurMax, 0, 128, blurMax)); touchedGreeter = true; }
        if (typeof patch.dimAmount === "number" && Number.isFinite(patch.dimAmount)) { dimAmount = clampNum(patch.dimAmount, 0, 0.85, dimAmount); touchedGreeter = true; }
        if (typeof patch.activeDimAmount === "number" && Number.isFinite(patch.activeDimAmount)) { activeDimAmount = clampNum(patch.activeDimAmount, 0, 0.90, activeDimAmount); touchedGreeter = true; }
        if (typeof patch.clock24Hour === "boolean") { clock24Hour = patch.clock24Hour; touchedGreeter = true; }
        if (typeof patch.useLoginName === "boolean") { useLoginName = patch.useLoginName; touchedGreeter = true; }
        if (typeof patch.userName === "string") { userName = patch.userName; touchedGreeter = true; }
        if (typeof patch.greeting === "string") { greeting = patch.greeting; touchedGreeter = true; }
        if (typeof patch.idleResetSeconds === "number" && Number.isFinite(patch.idleResetSeconds)) { idleResetSeconds = Math.round(clampNum(patch.idleResetSeconds, 5, 120, idleResetSeconds)); touchedGreeter = true; }
        if (typeof patch.syncToGreeter === "boolean") syncToGreeter = patch.syncToGreeter;
        if (typeof patch.greeterSyncDelaySeconds === "number" && Number.isFinite(patch.greeterSyncDelaySeconds)) greeterSyncDelaySeconds = Math.round(clampNum(patch.greeterSyncDelaySeconds, 2, 30, greeterSyncDelaySeconds));

        if (isPlainObject(patch.notifications)) {
            const n = patch.notifications;
            if (typeof n.enabled === "boolean") notifsEnabled = n.enabled;
            if (typeof n.showCriticalOnly === "boolean") showCriticalOnly = n.showCriticalOnly;
            if (typeof n.hidePrivateApps === "boolean") hidePrivateApps = n.hidePrivateApps;
            if (Array.isArray(n.privateApps)) privateApps = _cleanStringList(n.privateApps);
            if (Array.isArray(n.safeApps)) safeApps = _cleanStringList(n.safeApps);
            if (Array.isArray(n.privateKeywords)) privateKeywords = _cleanStringList(n.privateKeywords);
            if (typeof n.showRedactedPrivateCount === "boolean") showRedactedPrivateCount = n.showRedactedPrivateCount;
        }

        if (shouldSync && touchedGreeter)
            _userEditRevision++;
        saveTimer.restart();
    }

    function flushConfig(force): void {
        if (root.greeterMode || (!root._hasLoadedConfig && !force))
            return;
        saveTimer.stop();
        const cfg = serializeConfig();
        _rawConfig = cfg;
        const serialized = JSON.stringify(cfg, null, 2) + "\n";
        _lastSerialized = serialized;
        configFile.setText(serialized);
    }

    function flushPendingConfig(): void {
        if (saveTimer.running)
            flushConfig(false);
    }

    function resetToDefaults(): void {
        if (root.greeterMode)
            return;
        // Disable syncToGreeter FIRST so resetting other keys cannot spuriously queue a pkexec sync!
        syncToGreeter = false;
        greeterSyncDelaySeconds = 6;
        _rawConfig = ({});
        customBackground = "";
        customAvatar = "";
        customFontsDir = "";
        backgroundMode = "wallpaper";
        blurStrength = 1.0;
        blurMax = 64;
        dimAmount = 0.12;
        activeDimAmount = 0.20;
        clock24Hour = true;
        useLoginName = false;
        userName = currentUser.length > 0 ? (currentUser.charAt(0).toUpperCase() + currentUser.slice(1)) : "User";
        greeting = "Welcome back";
        idleResetSeconds = 18;
        notifsEnabled = true;
        showCriticalOnly = false;
        hidePrivateApps = true;
        privateApps = defaultPrivateApps.slice();
        safeApps = defaultSafeApps.slice();
        privateKeywords = defaultPrivateKeywords.slice();
        showRedactedPrivateCount = true;
        _hasLoadedConfig = true;
        flushConfig(true);
    }

    function reloadConfig(): void {
        configFile.reload();
    }

    function loadScheme(raw: string): void {
        if (!raw || !raw.trim())
            return;
        try {
            const scheme = JSON.parse(raw);
            if (!isPlainObject(scheme) || !isPlainObject(scheme.colours))
                return;
            const c = scheme.colours;
            const s = normHex(c.surface);
            if (s) surface = s;
            const sc = normHex(c.surfaceContainer);
            if (sc) surfaceContainer = sc;
            const sch = normHex(c.surfaceContainerHigh);
            if (sch) surfaceContainerHigh = sch;
            const os = normHex(c.onSurface);
            if (os) textColor = os;
            const osv = normHex(c.onSurfaceVariant);
            if (osv) textMuted = osv;
            const p = normHex(c.primary);
            if (p) primary = darkGlassAccent(p, 0.72);
            const sec = normHex(c.secondary);
            if (sec) secondary = darkGlassAccent(sec, 0.72);
            const t = normHex(c.tertiary);
            if (t) tertiary = darkGlassAccent(t, 0.76);
            const err = normHex(c.error);
            if (err) error = darkGlassAccent(err, 0.70);
            const suc = normHex(c.success);
            if (suc) success = darkGlassAccent(suc, 0.72);
        } catch (e) {
            console.warn("custom-greeter: failed to parse scheme.json:", e);
        }
    }

    Timer {
        id: saveTimer
        interval: 220
        onTriggered: root.flushConfig(false)
    }

    Timer {
        id: reloadDebounceTimer
        interval: 80
        onTriggered: configFile.reload()
    }

    Component.onCompleted: {
        const raw = configFile.text();
        if (raw)
            root.loadConfig(raw);
    }

    FileView {
        id: configFile
        path: root.configPath
        blockLoading: true
        atomicWrites: true
        watchChanges: !root.greeterMode
        printErrors: false
        onFileChanged: reloadDebounceTimer.restart()
        onLoaded: root.loadConfig(text())
        onSaveFailed: err => console.warn("custom-greeter: failed to save config.json:", err)
        onLoadFailed: err => console.warn("custom-greeter: failed to load config.json:", err)
    }

    FileView {
        id: schemeFile
        path: (!root._hasLoadedConfig || root.greeterMode) ? "" : root.schemePath
        watchChanges: root._hasLoadedConfig && !root.greeterMode
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.loadScheme(text())
    }

    FileView {
        id: wallpaperFile
        path: (!root._hasLoadedConfig || root.greeterMode) ? "" : root.wallpaperLinkPath
        watchChanges: root._hasLoadedConfig && !root.greeterMode
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.detectedWallpaper = text().trim()
    }
}
