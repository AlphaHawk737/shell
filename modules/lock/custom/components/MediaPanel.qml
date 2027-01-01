pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Services.Mpris
import "../services"

// Morphing top-left MPRIS Media Pill / Panel (mirrors top-right NotifButton for symmetry):
//   - Rest page (expanded: false): compact 30px-tall pill showing animated equalizer bars + "PLAYING"/"PAUSED"
//     (ZERO track title, artist, or album art leaked or fetched on the Rest screen!)
//   - Unlock page (expanded: true): smoothly morphs into a sleek 356x88 translucent card with art, title,
//     artist, progress bar, and tactile controls.
Item {
    id: root

    property bool active: true
    property bool expanded: false
    onExpandedChanged: {
        if (expanded && player)
            player.positionChanged();
    }
    property var player: {
        const list = Mpris.players.values || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].isPlaying)
                return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property bool hasPlayer: player !== null && (player.trackTitle || "").length > 0
    readonly property bool isPlaying: player !== null && player.isPlaying
    // Show whenever a media player/tab is open (even paused); hide completely when no media is open.
    readonly property bool shouldShow: active && hasPlayer
    readonly property real progress: (player && player.length > 0)
        ? Math.max(0, Math.min(1, player.position / player.length))
        : 0
    // Animate ONLY the ratio, never the pixel width — keeps bar locked to exact playback % while panel resizes!
    property real displayProgress: progress
    Behavior on displayProgress {
        NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
    }

    property int maxCardWidth: 356
    width: expanded ? maxCardWidth : (compactRow.implicitWidth + 24)
    height: expanded ? 88 : 30

    opacity: shouldShow ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on width { NumberAnimation { duration: 960; easing.type: Easing.OutQuint } }
    Behavior on height { NumberAnimation { duration: 900; easing.type: Easing.OutQuint } }
    Behavior on opacity { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }

    Timer {
        interval: 1000
        repeat: true
        running: root.active && root.hasPlayer && root.expanded && root.isPlaying
        onTriggered: {
            if (root.player)
                root.player.positionChanged();
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.expanded ? 12 : 10
        color: Qt.rgba(0.055, 0.067, 0.090, root.expanded ? 0.50 : 0.42)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, root.expanded ? 0.22 : 0.20)
        clip: true

        Behavior on radius { NumberAnimation { duration: 760; easing.type: Easing.OutQuint } }
        Behavior on color { ColorAnimation { duration: 640; easing.type: Easing.OutCubic } }

        // Subtle full-width track behind progress bar (expanded state only)
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 4
            opacity: root.expanded ? 1.0 : 0.0
            color: Qt.rgba(1, 1, 1, 0.16)
            Behavior on opacity { NumberAnimation { duration: 520; easing.type: Easing.OutCubic } }
        }

        // Smooth bottom progress bar — locked strictly to true ratio with NO Behavior on pixel width
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            height: 4
            radius: 2
            width: parent.width * root.displayProgress
            opacity: root.expanded ? 1.0 : 0.0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.92) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.96) }
            }
            Behavior on opacity { NumberAnimation { duration: 520; easing.type: Easing.OutCubic } }
        }

        // === COMPACT REST STATE (privacy-safe: live equalizer + "PLAYING" / "PAUSED" only) ===
        Row {
            id: compactRow
            anchors.centerIn: parent
            spacing: 7
            opacity: root.expanded ? 0.0 : 1.0
            visible: opacity > 0.01

            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

            // 3 smooth animated mini equalizer bars
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Repeater {
                    model: 3
                    delegate: Rectangle {
                        id: eqBar
                        required property int index
                        width: 2
                        radius: 1
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: -5
                        color: index === 1 ? Theme.primary : "#FFFFFF"
                        height: 4

                        SequentialAnimation on height {
                            running: root.active && root.hasPlayer && root.isPlaying && !root.expanded
                            loops: Animation.Infinite
                            onRunningChanged: {
                                if (!running)
                                    eqBar.height = 4;
                            }
                            NumberAnimation {
                                to: eqBar.index === 0 ? 11 : (eqBar.index === 1 ? 13 : 9)
                                duration: eqBar.index === 0 ? 420 : (eqBar.index === 1 ? 340 : 480)
                                easing.type: Easing.InOutSine
                            }
                            NumberAnimation {
                                to: eqBar.index === 0 ? 4 : (eqBar.index === 1 ? 5 : 3)
                                duration: eqBar.index === 0 ? 460 : (eqBar.index === 1 ? 380 : 410)
                                easing.type: Easing.InOutSine
                            }
                        }

                        Behavior on height {
                            enabled: !root.isPlaying
                            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                        }
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.isPlaying ? "PLAYING" : "PAUSED"
                font.family: Theme.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Medium
                font.letterSpacing: 1.0
                color: "#FFFFFF"
            }
        }

        // === EXPANDED UNLOCK STATE (full sleek translucent Media Player) ===
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 10
            opacity: root.expanded ? 1.0 : 0.0
            visible: opacity > 0.01

            transform: Translate {
                x: root.expanded ? 0 : -12
                Behavior on x { NumberAnimation { duration: 840; easing.type: Easing.OutQuint } }
            }
            Behavior on opacity { NumberAnimation { duration: 680; easing.type: Easing.OutCubic } }

            // Rounded album art thumbnail with subtle scale-in
            Rectangle {
                id: artBox
                Layout.preferredWidth: 58
                Layout.preferredHeight: 58
                radius: 10
                color: Qt.rgba(1, 1, 1, 0.12)
                scale: root.expanded ? 1.0 : 0.84
                Behavior on scale { NumberAnimation { duration: 820; easing.type: Easing.OutQuint } }

                Rectangle {
                    id: artMask
                    anchors.fill: parent
                    radius: 10
                    visible: false
                    layer.enabled: true
                }

                Image {
                    id: artImg
                    anchors.fill: parent
                    // Privacy & perf: never fetch remote album art while on the Rest screen or inactive
                    source: (root.expanded && root.active && root.player) ? (root.player.trackArtUrl || "") : ""
                    sourceSize.width: 116
                    sourceSize.height: 116
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    mipmap: false
                    asynchronous: true
                    visible: false
                }

                MultiEffect {
                    anchors.fill: artImg
                    source: artImg
                    maskEnabled: true
                    maskSource: artMask
                    visible: artImg.status === Image.Ready
                    opacity: artImg.status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                }

                Canvas {
                    anchors.centerIn: parent
                    width: 18
                    height: 18
                    visible: artImg.status !== Image.Ready
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.strokeStyle = "rgba(255,255,255,0.88)";
                        ctx.fillStyle = "rgba(255,255,255,0.88)";
                        ctx.lineWidth = 1.5;
                        ctx.beginPath();
                        ctx.moveTo(7, 13);
                        ctx.lineTo(7, 4.5);
                        ctx.lineTo(14.5, 3);
                        ctx.lineTo(14.5, 11.5);
                        ctx.stroke();
                        ctx.beginPath();
                        ctx.arc(5.5, 13.5, 2, 0, Math.PI * 2);
                        ctx.fill();
                        ctx.beginPath();
                        ctx.arc(13, 12, 2, 0, Math.PI * 2);
                        ctx.fill();
                    }
                }
            }

            // Track + artist
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    Layout.fillWidth: true
                    text: root.player ? (root.player.trackTitle || "Unknown") : ""
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: "#FFFFFF"
                    elide: Text.ElideRight
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.38)
                }

                Text {
                    Layout.fillWidth: true
                    text: root.player ? (root.player.trackArtist || "") : ""
                    visible: text.length > 0
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Qt.rgba(1, 1, 1, 0.78)
                    elide: Text.ElideRight
                }
            }

            // Minimal controls: prev / play-pause / next with tactile scale
            Row {
                spacing: 4

                Rectangle {
                    width: 28; height: 28; radius: 7
                    color: prevMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : "transparent"
                    scale: prevMouse.pressed ? 0.88 : (prevMouse.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    Canvas {
                        anchors.centerIn: parent; width: 14; height: 14
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            ctx.fillStyle = "#FFFFFF";
                            ctx.fillRect(2.2, 2.8, 1.6, 8.4);
                            ctx.beginPath();
                            ctx.moveTo(11.4, 2.8); ctx.lineTo(11.4, 11.2); ctx.lineTo(4.6, 7); ctx.closePath();
                            ctx.fill();
                        }
                    }
                    MouseArea {
                        id: prevMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (root.player && root.player.canGoPrevious) root.player.previous(); }
                    }
                }

                Rectangle {
                    width: 32; height: 32; radius: 8
                    color: playMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.28) : Qt.rgba(1, 1, 1, 0.16)
                    scale: playMouse.pressed ? 0.88 : (playMouse.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    Canvas {
                        id: playCanvas
                        anchors.centerIn: parent; width: 14; height: 14
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            ctx.fillStyle = "#FFFFFF";
                            if (root.isPlaying) {
                                ctx.fillRect(3.0, 2.5, 2.6, 9.0);
                                ctx.fillRect(8.4, 2.5, 2.6, 9.0);
                            } else {
                                ctx.beginPath();
                                ctx.moveTo(3.6, 2.2); ctx.lineTo(11.6, 7.0); ctx.lineTo(3.6, 11.8); ctx.closePath();
                                ctx.fill();
                            }
                        }
                        Connections {
                            target: root
                            function onIsPlayingChanged(): void { playCanvas.requestPaint(); }
                        }
                    }
                    MouseArea {
                        id: playMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (root.player && root.player.canTogglePlaying) root.player.togglePlaying(); }
                    }
                }

                Rectangle {
                    width: 28; height: 28; radius: 7
                    color: nextMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : "transparent"
                    scale: nextMouse.pressed ? 0.88 : (nextMouse.containsMouse ? 1.06 : 1.0)
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    Canvas {
                        anchors.centerIn: parent; width: 14; height: 14
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            ctx.fillStyle = "#FFFFFF";
                            ctx.beginPath();
                            ctx.moveTo(2.6, 2.8); ctx.lineTo(2.6, 11.2); ctx.lineTo(9.4, 7); ctx.closePath();
                            ctx.fill();
                            ctx.fillRect(10.2, 2.8, 1.6, 8.4);
                        }
                    }
                    MouseArea {
                        id: nextMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (root.player && root.player.canGoNext) root.player.next(); }
                    }
                }
            }
        }
    }
}
