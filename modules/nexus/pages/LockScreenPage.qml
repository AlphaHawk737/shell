pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Components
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

    property bool previewUnlockMode: false
    property int faillockDeny: 3
    property int faillockUnlockSeconds: 600
    property bool fprintInstalled: false
    property bool confirmReset: false
    property int heroAvatarIdx: 0
    property int cardAvatarIdx: 0

    readonly property bool autoDetectAvatar: LockServices.Theme.customAvatar.trim().length === 0
    readonly property string heroAvatarSource: heroAvatarIdx < LockServices.Theme.avatarCandidates.length
        ? ("file://" + LockServices.Theme.avatarCandidates[heroAvatarIdx])
        : ""
    readonly property string cardAvatarSource: cardAvatarIdx < LockServices.Theme.avatarCandidates.length
        ? ("file://" + LockServices.Theme.avatarCandidates[cardAvatarIdx])
        : ""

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
        fprintCheck.running = true;
        LockServices.GreeterSync.checkHelper();
    }

    Component.onDestruction: LockServices.Theme.flushPendingConfig()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            target: LockServices.Theme
            function onCustomAvatarChanged(): void {
                root.heroAvatarIdx = 0;
                root.cardAvatarIdx = 0;
            }
            function onAvatarCandidatesChanged(): void {
                root.heroAvatarIdx = 0;
                root.cardAvatarIdx = 0;
            }
        }

        SystemClock {
            id: previewClock
            precision: SystemClock.Minutes
        }

        Timer {
            id: resetConfirmTimer
            interval: 4000
            onTriggered: root.confirmReset = false
        }

        FileView {
            id: faillockFile
            path: "/etc/security/faillock.conf"
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
            onLoaded: root.parseFaillock(text())
        }

        Process {
            id: fprintCheck
            command: ["sh", "-c", "command -v fprintd-list >/dev/null 2>&1 && fprintd-list -- \"$USER\" 2>/dev/null | grep -Eq '^[[:space:]]*-[[:space:]]*#[0-9]+:' && echo enrolled || (command -v fprintd-list >/dev/null 2>&1 && echo installed || echo missing)"]
            stdout: SplitParser {
                onRead: line => {
                    root.fprintInstalled = line.trim() === "enrolled";
                }
            }
        }

        FileDialog {
            id: avatarDialog
            title: Tr.tr("Select lock screen avatar")
            filterLabel: Tr.tr("Image files")
            filters: Images.validImageExtensions
            onAccepted: path => {
                root.heroAvatarIdx = 0;
                root.cardAvatarIdx = 0;
                LockServices.Theme.updateConfig({ avatar: path });
            }
        }

        // === LIVE INTERACTIVE LOCK SCREEN PREVIEW (styled after WallpaperAndStyle.qml) ===
        ClipRect {
            id: previewFrame

            readonly property real s: width / 1920.0

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: {
                const screen = root.nState.screen;
                const sw = (screen && screen.width > 0) ? screen.width : 1920;
                const sh = (screen && screen.height > 0) ? screen.height : 1080;
                return implicitHeight / sh * sw;
            }
            implicitHeight: {
                const screen = root.nState.screen;
                const sw = (screen && screen.width > 0) ? screen.width : 1920;
                const sh = (screen && screen.height > 0) ? screen.height : 1080;
                const cWidth = root.cappedWidth;
                return Math.min(Math.round(cWidth * 0.52), cWidth / sw * sh);
            }

            color: "#0c0e12"
            radius: Tokens.rounding.large

            // Scaled background decode keeps VRAM small & slider drags instant
            Image {
                id: previewBgImage
                anchors.fill: parent
                source: LockServices.Theme.wallpaperSource
                sourceSize.width: Math.max(320, Math.ceil(previewFrame.width * 1.25))
                sourceSize.height: Math.max(180, Math.ceil(previewFrame.height * 1.25))
                fillMode: Image.PreserveAspectCrop
                smooth: true
                mipmap: true
                asynchronous: true
                cache: true
                visible: false
            }

            // Pure declarative MultiEffect bindings matching LockView.qml blur scale 1:1
            MultiEffect {
                id: previewBlur
                anchors.fill: parent
                source: previewBgImage
                autoPaddingEnabled: false
                blurEnabled: true
                blur: root.previewUnlockMode ? 0.0 : LockServices.Theme.blurStrength
                blurMax: Math.max(0, Math.round(LockServices.Theme.blurMax * previewFrame.s))
                blurMultiplier: root.previewUnlockMode ? 1.0 : 1.35
                scale: root.previewUnlockMode ? 1.0 : 1.06

                Behavior on blur { NumberAnimation { duration: 420; easing.type: Easing.OutQuint } }
                Behavior on blurMultiplier { NumberAnimation { duration: 420; easing.type: Easing.OutQuint } }
                Behavior on scale { NumberAnimation { duration: 480; easing.type: Easing.OutQuint } }
            }

            // Live Rest / Unlock dim overlay
            Rectangle {
                anchors.fill: parent
                color: "#000000"
                opacity: root.previewUnlockMode ? LockServices.Theme.activeDimAmount : LockServices.Theme.dimAmount

                Behavior on opacity { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
            }

            // Subtle top-right notification & battery badge preview (reacts to notifsEnabled)
            Row {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Math.max(8, 32 * previewFrame.s)
                anchors.rightMargin: Math.max(10, 36 * previewFrame.s)
                spacing: Math.max(4, 8 * previewFrame.s)

                Rectangle {
                    width: Math.max(20, 44 * previewFrame.s)
                    height: Math.max(10, 26 * previewFrame.s)
                    radius: Math.max(4, 9 * previewFrame.s)
                    color: Qt.rgba(0.055, 0.067, 0.090, 0.45)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.22)

                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width * 0.56
                        height: parent.height * 0.42
                        radius: 2
                        color: Qt.rgba(1, 1, 1, 0.78)
                    }
                }

                Rectangle {
                    visible: LockServices.Theme.notifsEnabled
                    width: Math.max(14, 26 * previewFrame.s)
                    height: Math.max(10, 26 * previewFrame.s)
                    radius: Math.max(4, 9 * previewFrame.s)
                    color: Qt.rgba(0.055, 0.067, 0.090, 0.45)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.22)

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "notifications"
                        color: "#FFFFFF"
                        fontStyle: Tokens.font.icon.small
                        scale: Math.max(0.45, Math.min(0.75, previewFrame.s * 1.4))
                    }
                }
            }

            // REST STATE PREVIEW
            Item {
                anchors.fill: parent
                opacity: root.previewUnlockMode ? 0.0 : 1.0
                visible: opacity > 0.01

                Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

                Column {
                    anchors.top: parent.top
                    anchors.topMargin: Math.max(16, previewFrame.height * 0.11)
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Math.max(-2, -6 * previewFrame.s)

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Math.max(1, 3 * previewFrame.s)

                        Text {
                            text: Qt.formatDateTime(previewClock.date, LockServices.Theme.clock24Hour ? "hh" : "h")
                            font.family: LockServices.Theme.clockFontFamily
                            font.pixelSize: Math.max(16, Math.round(84 * previewFrame.s))
                            font.weight: Font.Bold
                            color: "#FFFFFF"
                        }

                        Text {
                            id: previewColon
                            text: ":"
                            font.family: LockServices.Theme.clockFontFamily
                            font.pixelSize: Math.max(15, Math.round(76 * previewFrame.s))
                            font.weight: Font.Medium
                            color: LockServices.Theme.primary
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: -Math.max(1, 5 * previewFrame.s)

                            SequentialAnimation on opacity {
                                running: root.visible && !root.previewUnlockMode
                                loops: Animation.Infinite
                                onRunningChanged: {
                                    if (!running)
                                        previewColon.opacity = 0.96;
                                }
                                NumberAnimation { to: 0.35; duration: 950; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 0.96; duration: 950; easing.type: Easing.InOutSine }
                            }
                        }

                        Text {
                            text: Qt.formatDateTime(previewClock.date, "mm")
                            font.family: LockServices.Theme.clockFontFamily
                            font.pixelSize: Math.max(16, Math.round(84 * previewFrame.s))
                            font.weight: Font.Bold
                            color: Qt.rgba(1, 1, 1, 0.86)
                        }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Math.max(4, 12 * previewFrame.s)

                        Rectangle {
                            width: Math.max(6, 20 * previewFrame.s)
                            height: 1
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(1, 1, 1, 0.42)
                        }

                        Text {
                            text: Qt.formatDateTime(previewClock.date, "ddd · MMM dd, yyyy").toUpperCase()
                            font.family: LockServices.Theme.monoFontFamily
                            font.pixelSize: Math.max(6, Math.round(11 * previewFrame.s * 1.45))
                            font.letterSpacing: Math.max(0.6, 2.0 * previewFrame.s)
                            color: Qt.rgba(1, 1, 1, 0.90)
                        }

                        Rectangle {
                            width: Math.max(6, 20 * previewFrame.s)
                            height: 1
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(1, 1, 1, 0.42)
                        }
                    }
                }

                Text {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Math.max(10, 48 * previewFrame.s)
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Tr.tr("Press any key")
                    font.family: LockServices.Theme.fontFamily
                    font.pixelSize: Math.max(7, Math.round(12 * previewFrame.s * 1.4))
                    color: Qt.rgba(1, 1, 1, 0.88)
                }
            }

            // UNLOCK STATE PREVIEW
            Item {
                anchors.fill: parent
                opacity: root.previewUnlockMode ? 1.0 : 0.0
                visible: opacity > 0.01

                Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

                Column {
                    anchors.centerIn: parent
                    spacing: Math.max(4, 10 * previewFrame.s)

                    Rectangle {
                        id: heroAvatarCircle
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.max(32, Math.round(120 * previewFrame.s))
                        height: width
                        radius: width / 2
                        color: Qt.rgba(0.055, 0.067, 0.090, 0.45)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, heroAvatarImg.status === Image.Ready ? 0.34 : 0.24)

                        MaterialIcon {
                            anchors.centerIn: parent
                            visible: heroAvatarImg.status !== Image.Ready
                            text: "person"
                            color: Qt.rgba(1, 1, 1, 0.88)
                            fontStyle: Tokens.font.icon.medium
                        }

                        // Flat sibling mask (avoids nested MultiEffect gotcha)
                        Rectangle {
                            id: heroAvatarMask
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: width / 2
                            visible: false
                            layer.enabled: true
                        }

                        Image {
                            id: heroAvatarImg
                            anchors.fill: parent
                            anchors.margins: 1
                            source: root.heroAvatarSource
                            sourceSize.width: 128
                            sourceSize.height: 128
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            mipmap: true
                            asynchronous: true
                            visible: false
                            onStatusChanged: {
                                if (status === Image.Error && root.heroAvatarIdx + 1 < LockServices.Theme.avatarCandidates.length)
                                    root.heroAvatarIdx++;
                            }
                        }

                        MultiEffect {
                            anchors.fill: heroAvatarImg
                            source: heroAvatarImg
                            maskEnabled: true
                            maskSource: heroAvatarMask
                            visible: heroAvatarImg.status === Image.Ready
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: LockServices.Theme.displayName
                        font.family: LockServices.Theme.fontFamily
                        font.pixelSize: Math.max(8, Math.round(16 * previewFrame.s * 1.45))
                        font.weight: Font.Bold
                        color: "#FFFFFF"
                        style: Text.Raised
                        styleColor: Qt.rgba(0, 0, 0, 0.55)
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Math.max(2, 5 * previewFrame.s)

                        Rectangle {
                            width: Math.max(64, Math.round(200 * previewFrame.s))
                            height: Math.max(12, Math.round(30 * previewFrame.s))
                            radius: Math.max(4, Math.round(10 * previewFrame.s))
                            color: Qt.rgba(1, 1, 1, 0.16)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.28)

                            Row {
                                anchors.centerIn: parent
                                spacing: Math.max(2, 4 * previewFrame.s)
                                Repeater {
                                    model: 6
                                    Rectangle {
                                        width: Math.max(2.5, 5 * previewFrame.s)
                                        height: width
                                        radius: width / 2
                                        color: Qt.rgba(1, 1, 1, 0.85)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: Math.max(12, Math.round(30 * previewFrame.s))
                            height: width
                            radius: Math.max(4, Math.round(10 * previewFrame.s))
                            color: Qt.rgba(1, 1, 1, 0.22)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.28)
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.previewUnlockMode = !root.previewUnlockMode
            }
        }

        // === HERO ACTION BUTTON ROW (mirrors WallpaperAndStyle.qml) ===
        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.medium
            Layout.bottomMargin: Tokens.spacing.medium
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: root.previewUnlockMode ? "schedule" : "lock_open"
                text: root.previewUnlockMode ? Tr.tr("Rest view") : Tr.tr("Unlock view")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: root.previewUnlockMode = !root.previewUnlockMode
            }

            IconTextButton {
                icon: "wallpaper"
                text: Tr.tr("Wallpapers")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: root.nState.openSubPage(2) // LockWallpaperSelect
            }

            IconTextButton {
                icon: "account_circle"
                text: Tr.tr("Avatar")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: avatarDialog.open()
            }
        }

        // === Wallpaper & Atmosphere ===
        SectionHeader {
            first: true
            text: Tr.tr("Wallpaper & atmosphere")
        }

        SliderRow {
            first: true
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
            from: 0
            to: 0.85
            value: LockServices.Theme.dimAmount
            onMoved: v => LockServices.Theme.updateConfig({ dimAmount: v })
        }

        SliderRow {
            last: true
            icon: "contrast"
            label: Tr.tr("Unlock dim amount")
            valueLabel: Math.round(LockServices.Theme.activeDimAmount * 100) + "%"
            from: 0
            to: 0.90
            value: LockServices.Theme.activeDimAmount
            onMoved: v => LockServices.Theme.updateConfig({ activeDimAmount: v })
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

        ToggleRow {
            text: Tr.tr("Same as login username")
            subtext: Tr.tr("Use system login name (%1)").arg(LockServices.Theme.currentUser)
            checked: LockServices.Theme.useLoginName
            onToggled: LockServices.Theme.updateConfig({ useLoginName: checked })
        }

        TextFieldRow {
            enabled: !LockServices.Theme.useLoginName
            opacity: enabled ? 1 : 0.5
            label: Tr.tr("Display name")
            subtext: LockServices.Theme.useLoginName
                ? Tr.tr("Locked to login username")
                : Tr.tr("Shown below your avatar on the unlock screen")
            value: LockServices.Theme.useLoginName ? LockServices.Theme.currentUser : LockServices.Theme.userName
            placeholderText: LockServices.Theme.currentUser
            onEditingFinished: v => {
                if (!LockServices.Theme.useLoginName && v !== LockServices.Theme.userName)
                    LockServices.Theme.updateConfig({ userName: v });
            }
        }

        // Avatar preview & picker card
        ConnectedRect {
            Layout.fillWidth: true
            implicitHeight: avatarCardRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: avatarCardRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                // Circular avatar preview (clickable to pick image)
                Rectangle {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    radius: 28
                    color: Colours.palette.m3surfaceContainerHigh
                    border.width: 1
                    border.color: Colours.palette.m3outlineVariant

                    MaterialIcon {
                        anchors.centerIn: parent
                        visible: cardAvatarImg.status !== Image.Ready
                        text: "person"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.large
                    }

                    Rectangle {
                        id: cardAvatarMask
                        anchors.fill: parent
                        anchors.margins: 1
                        radius: width / 2
                        visible: false
                        layer.enabled: true
                    }

                    Image {
                        id: cardAvatarImg
                        anchors.fill: parent
                        anchors.margins: 1
                        source: root.cardAvatarSource
                        sourceSize.width: 112
                        sourceSize.height: 112
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                        asynchronous: true
                        visible: false
                        onStatusChanged: {
                            if (status === Image.Error && root.cardAvatarIdx + 1 < LockServices.Theme.avatarCandidates.length)
                                root.cardAvatarIdx++;
                        }
                    }

                    MultiEffect {
                        anchors.fill: cardAvatarImg
                        source: cardAvatarImg
                        maskEnabled: true
                        maskSource: cardAvatarMask
                        visible: cardAvatarImg.status === Image.Ready
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: avatarDialog.open()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("User avatar")
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.autoDetectAvatar
                            ? (cardAvatarImg.status === Image.Ready
                                ? Tr.tr("Auto-detected (%1)").arg(root.baseName(LockServices.Theme.avatarCandidates[root.cardAvatarIdx] || ""))
                                : Tr.tr("Auto-detect (~/.face) — none found"))
                            : (root.baseName(LockServices.Theme.customAvatar) || LockServices.Theme.customAvatar)
                        color: Colours.palette.m3outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                IconButton {
                    visible: !root.autoDetectAvatar
                    type: IconButton.Text
                    isRound: true
                    icon: "restart_alt"
                    font: Tokens.font.icon.medium
                    onClicked: LockServices.Theme.updateConfig({ avatar: "" })
                }

                IconTextButton {
                    icon: "folder_open"
                    text: Tr.tr("Pick")
                    type: IconTextButton.Tonal
                    isRound: true
                    onClicked: avatarDialog.open()
                }
            }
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
                : (root.faillockUnlockSeconds === 0
                    ? Tr.tr("%1 tries · until TTY reset").arg(root.faillockDeny)
                    : Tr.tr("%1 tries · %2").arg(root.faillockDeny).arg(root.formatUnlockTime(root.faillockUnlockSeconds)))
        }

        InfoRow {
            icon: "fingerprint"
            label: Tr.tr("Fingerprint unlock")
            subtext: Tr.tr("fprintd only (no camera unlock)")
            value: root.fprintInstalled ? Tr.tr("Enrolled") : Tr.tr("Not enrolled")
        }

        RowButton {
            icon: "lock"
            text: Tr.tr("Lock now")
            subtext: Tr.tr("Lock the current session immediately")
            onClicked: Quickshell.execDetached(["caelestia", "shell", "ipc", "call", "lock", "lock"])
        }

        RowButton {
            icon: "visibility"
            text: Tr.tr("Open full-screen preview")
            subtext: Tr.tr("Launch standalone interactive preview window without locking")
            onClicked: Quickshell.execDetached(["quickshell", "-p", (Quickshell.env("HOME") || "/home/Aarnav") + "/Projects/custom-greeter"])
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

        // === Cold-Boot Greeter Sync ===
        SectionHeader {
            text: Tr.tr("Cold-boot greeter")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Sync changes to greeter")
            subtext: LockServices.GreeterSync.statusText.length > 0
                ? LockServices.GreeterSync.statusText
                : Tr.tr("Uses root-owned /usr/local/lib/custom-greeter/install-greeter.sh via pkexec")
            checked: LockServices.Theme.syncToGreeter
            onToggled: LockServices.Theme.updateConfig({ syncToGreeter: checked })
        }

        StepperRow {
            enabled: LockServices.Theme.syncToGreeter
            opacity: enabled ? 1 : 0.5
            label: Tr.tr("Sync delay")
            subtext: Tr.tr("Wait after your last change before syncing (seconds)")
            value: LockServices.Theme.greeterSyncDelaySeconds
            from: 2
            to: 30
            stepSize: 1
            onMoved: v => LockServices.Theme.updateConfig({ greeterSyncDelaySeconds: v })
        }

        RowButton {
            last: true
            icon: "sync"
            disabled: LockServices.GreeterSync.running
            text: LockServices.GreeterSync.running ? Tr.tr("Syncing to greeter…") : Tr.tr("Sync greeter now")
            subtext: Tr.tr("Copies validated visual settings & image assets to /usr/share/custom-greeter/")
            onClicked: LockServices.GreeterSync.runNow()
        }

        // === Sync info note ===
        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            text: Tr.tr("Changes sync live with modules/lock/custom/config.json in both directions. Cold-boot greetd stays separate unless synced via the root-owned helper.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }
    }
}
