import QtQuick
import QtQuick.Effects
import "../services"

// Final 4-style dynamic procedural background engine (palette-adaptive via Theme / scheme.json).
// Auto-picks a new random style (never repeating the previous one) whenever Theme.wallpaperPath changes.
// Styles:
//   0 · starfield      (calm)     — 3-layer parallax stars + palette-tinted nebula washes
//   1 · dots           (reactive) — 3D depth-of-field dual-layer dot mesh, cursor bulge/halo & keystroke waves
//   2 · sonar          (reactive) — rotating radar sweep, crosshair/ticks, dual-halo ripples & red target blips
//   3 · constellation  (calm)     — drifting linked node network tinted to active wallpaper palette
Item {
    id: root

    property bool unlocked: false
    property bool suspended: false
    property real cursorX: width * 0.5
    property real cursorY: height * 0.5
    property int passwordLength: 0
    property string mode: Theme.backgroundMode // "dynamic" | "starfield" | "dots" | "sonar" | "constellation"

    readonly property var styleNames: ["starfield", "dots", "sonar", "constellation"]
    property int activeStyleIndex: 0
    property real phase: 0.0
    property var ripples: []
    property var blips: []

    // Smooth cursor tracking for 3D parallax & depth-of-field feel
    readonly property real targetNormX: width > 0 ? (cursorX / width - 0.5) : 0
    readonly property real targetNormY: height > 0 ? (cursorY / height - 0.5) : 0
    property real smoothX: targetNormX
    property real smoothY: targetNormY
    Behavior on smoothX { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }
    Behavior on smoothY { NumberAnimation { duration: 480; easing.type: Easing.OutCubic } }

    // Persistent particle arrays (seeded once — zero per-frame allocations)
    property var stars: []
    property var nodes: []

    function initParticles(): void {
        const s = [];
        for (let i = 0; i < 120; i++) {
            s.push({
                x: Math.random(),
                y: Math.random(),
                layer: (i % 3) + 1,
                size: 0.7 + ((i % 3) * 0.65) + Math.random() * 0.4,
                twinkleOff: Math.random() * Math.PI * 2,
                speed: 0.002 + ((i % 3) * 0.0024)
            });
        }
        stars = s;

        const n = [];
        for (let i = 0; i < 36; i++) {
            n.push({
                x: Math.random(),
                y: Math.random(),
                vx: (Math.random() - 0.5) * 0.016,
                vy: (Math.random() - 0.5) * 0.013,
                r: 1.5 + Math.random() * 1.6,
                tint: i % 4 === 0
            });
        }
        nodes = n;
    }

    function pickRandomStyle(): void {
        if (mode !== "dynamic") {
            const idx = styleNames.indexOf(mode);
            activeStyleIndex = idx >= 0 ? idx : 0;
            return;
        }
        let next = activeStyleIndex;
        let guard = 0;
        while (next === activeStyleIndex && guard < 12) {
            next = Math.floor(Math.random() * styleNames.length);
            guard++;
        }
        activeStyleIndex = next;
    }

    function triggerKeyPulse(): void {
        if (suspended)
            return;
        const now = Date.now();
        if (activeStyleIndex === 1 || activeStyleIndex === 2) {
            const list = ripples.filter(r => now - r.t < 1600);
            list.push({ t: now });
            ripples = list;
        }
        if (activeStyleIndex === 2) {
            // Spawn a random red radar target blip per password character
            const bList = blips.filter(b => now - b.t < 3600);
            bList.push({
                t: now,
                angle: Math.random() * Math.PI * 2,
                dist: 0.20 + Math.random() * 0.68
            });
            blips = bList;
        }
    }

    Component.onCompleted: {
        initParticles();
        pickRandomStyle();
    }
    onModeChanged: pickRandomStyle()

    Connections {
        target: Theme
        function onWallpaperPathChanged(): void {
            if (root.mode === "dynamic")
                root.pickRandomStyle();
        }
    }

    // Single lightweight 30fps loop (pauses completely when DPMS is off!)
    Timer {
        interval: 33
        repeat: true
        running: !root.suspended && root.visible
        onTriggered: {
            const dt = 0.033;
            root.phase += dt;

            if (root.activeStyleIndex === 0) {
                starCanvas.requestPaint();
            } else if (root.activeStyleIndex === 1) {
                const now = Date.now();
                if (root.ripples.length > 0)
                    root.ripples = root.ripples.filter(r => now - r.t < 1600);
                dotsCanvas.requestPaint();
            } else if (root.activeStyleIndex === 2) {
                const now = Date.now();
                if (root.ripples.length > 0)
                    root.ripples = root.ripples.filter(r => now - r.t < 1600);
                if (root.blips.length > 0)
                    root.blips = root.blips.filter(b => now - b.t < 3600);
                sonarCanvas.requestPaint();
            } else if (root.activeStyleIndex === 3) {
                for (let i = 0; i < root.nodes.length; i++) {
                    const nd = root.nodes[i];
                    nd.x += nd.vx * dt;
                    nd.y += nd.vy * dt;
                    if (nd.x < -0.05) nd.x = 1.05;
                    if (nd.x > 1.05) nd.x = -0.05;
                    if (nd.y < -0.05) nd.y = 1.05;
                    if (nd.y > 1.05) nd.y = -0.05;
                }
                constCanvas.requestPaint();
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.surface
    }

    // === 0. Starfield Drift (auto-adapts sky, nebula, and foreground stars to wallpaper palette) ===
    Item {
        anchors.fill: parent
        opacity: root.activeStyleIndex === 0 ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 750; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.darker(Theme.surface, 1.38) }
                GradientStop { position: 0.58; color: Theme.surface }
                GradientStop { position: 1.0; color: Qt.lighter(Theme.surface, 1.38) }
            }
        }

        Rectangle {
            width: parent.width * 0.64; height: width; radius: width / 2
            x: parent.width * 0.54 + root.smoothX * -24
            y: -height * 0.24 + root.smoothY * -18
            color: Theme.primary; opacity: 0.18
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 120 }
        }
        Rectangle {
            width: parent.width * 0.54; height: width; radius: width / 2
            x: -width * 0.14 + root.smoothX * 18
            y: parent.height * 0.50 + root.smoothY * 14
            color: Theme.tertiary; opacity: 0.15
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 120 }
        }

        Canvas {
            id: starCanvas
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const t = root.phase;
                for (let i = 0; i < root.stars.length; i++) {
                    const st = root.stars[i];
                    const parX = root.smoothX * (st.layer * 14);
                    const parY = root.smoothY * (st.layer * 10);
                    const px = (((st.x + t * st.speed) % 1.0) * width + parX + width) % width;
                    const py = (((st.y - t * st.speed * 0.25) % 1.0 + 1.0) % 1.0 * height + parY + height) % height;
                    const twinkle = 0.55 + 0.45 * Math.sin(t * (1.2 + st.layer * 0.4) + st.twinkleOff);
                    const alpha = (0.18 + st.layer * 0.19) * twinkle;
                    ctx.fillStyle = st.layer === 3
                        ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, alpha).toString()
                        : (st.layer === 2
                            ? Qt.rgba(Theme.secondary.r, Theme.secondary.g, Theme.secondary.b, alpha).toString()
                            : ("rgba(255,255,255," + alpha.toFixed(3) + ")"));
                    ctx.beginPath();
                    ctx.arc(px, py, st.size, 0, Math.PI * 2, false);
                    ctx.fill();
                }
            }
        }
    }

    // === 1. Upgraded 3D Dot-Matrix (dual-layer depth-of-field + cursor magnetic bulge + keystroke waves) ===
    Item {
        anchors.fill: parent
        opacity: root.activeStyleIndex === 1 ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 750; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.darker(Theme.surface, 1.32) }
                GradientStop { position: 1.0; color: Theme.surface }
            }
        }

        // Slow drifting ambient light pool underneath
        Rectangle {
            width: parent.width * 0.58; height: width; radius: width / 2
            x: (parent.width - width) * 0.5 + Math.sin(root.phase * 0.24) * parent.width * 0.16 + root.smoothX * 48
            y: (parent.height - height) * 0.40 + Math.cos(root.phase * 0.19) * parent.height * 0.12 + root.smoothY * 36
            color: Theme.primary; opacity: 0.22
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 120 }
        }

        Canvas {
            id: dotsCanvas
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const cx = width * 0.5;
                const cy = height * 0.5;
                const maxD = Math.sqrt(cx * cx + cy * cy) * 1.1;
                const mx = root.cursorX;
                const my = root.cursorY;
                const t = root.phase;
                const now = Date.now();

                // FAR DEPTH-OF-FIELD LAYER (tiny, faint, slow opposite parallax)
                const farStep = 44;
                const farOffX = -root.smoothX * 18 + Math.sin(t * 0.18) * 6;
                const farOffY = -root.smoothY * 14 + Math.cos(t * 0.15) * 5;
                for (let y = farStep / 2; y < height + farStep; y += farStep) {
                    for (let x = farStep / 2; x < width + farStep; x += farStep) {
                        const px = x + farOffX;
                        const py = y + farOffY;
                        ctx.fillStyle = Qt.rgba(Theme.tertiary.r, Theme.tertiary.g, Theme.tertiary.b, 0.08).toString();
                        ctx.beginPath();
                        ctx.arc(px, py, 1.0, 0, Math.PI * 2, false);
                        ctx.fill();
                    }
                }

                // NEAR 3D INTERACTIVE LATTICE (subtle cursor push/bulge + soft glow + wave ripples)
                const step = 30;
                const glowR = 230;
                const fgOffX = root.smoothX * 20;
                const fgOffY = root.smoothY * 14;

                for (let y = step / 2; y < height; y += step) {
                    for (let x = step / 2; x < width; x += step) {
                        const bx = x + fgOffX;
                        const by = y + fgOffY;
                        const dxC = bx - cx;
                        const dyC = by - cy;
                        const dCenter = Math.sqrt(dxC * dxC + dyC * dyC);

                        // Subtle 3D breathing undulation
                        const waveZ = 0.5 + 0.5 * Math.sin(t * 0.85 + bx * 0.0085 - by * 0.007);
                        const dof = Math.max(0.18, 1 - (dCenter / maxD) * 0.72);

                        // Cursor 3D magnetic bulge & glow
                        const dxM = bx - mx;
                        const dyM = by - my;
                        const dMouse = Math.sqrt(dxM * dxM + dyM * dyM);
                        const cFactor = dMouse < glowR ? Math.pow(1 - dMouse / glowR, 1.7) : 0;
                        const push = cFactor * 9.5;
                        const angM = Math.atan2(dyM, dxM);
                        const px = bx + Math.cos(angM) * push;
                        const py = by + Math.sin(angM) * push + (waveZ - 0.5) * 2.2;

                        // Keystroke expanding wave rings
                        let kBoost = 0;
                        for (let i = 0; i < root.ripples.length; i++) {
                            const age = (now - root.ripples[i].t) / 1500;
                            if (age >= 0 && age < 1) {
                                const eased = 1 - Math.pow(1 - age, 2.3);
                                const waveR = eased * Math.max(width, height) * 0.64;
                                const dist = Math.abs(dCenter - waveR);
                                if (dist < 62)
                                    kBoost = Math.max(kBoost, (1 - dist / 62) * (1 - age));
                            }
                        }

                        const boost = Math.max(cFactor, kBoost * 0.95);
                        const alpha = Math.min(0.92, (0.09 + waveZ * 0.09) * dof + boost * 0.68);
                        const r = 1.0 + waveZ * 0.55 * dof + boost * 2.6;

                        // Soft outer halo on strongly lit dots for 3D depth-of-field bloom
                        if (boost > 0.25) {
                            ctx.fillStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, alpha * 0.24).toString();
                            ctx.beginPath();
                            ctx.arc(px, py, r * 2.3, 0, Math.PI * 2, false);
                            ctx.fill();
                        }

                        ctx.fillStyle = boost > 0.14
                            ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, alpha).toString()
                            : ("rgba(255,255,255," + alpha.toFixed(3) + ")");
                        ctx.beginPath();
                        ctx.arc(px, py, r, 0, Math.PI * 2, false);
                        ctx.fill();
                    }
                }
            }
        }
    }

    // === 2. Upgraded Sonar Pulse (radar sweep + crosshair + dual-halo ripples + random RED target blips!) ===
    Item {
        anchors.fill: parent
        opacity: root.activeStyleIndex === 2 ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 750; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.darker(Theme.surface, 1.35) }
                GradientStop { position: 1.0; color: Theme.surfaceContainerHigh }
            }
        }

        // Subtle pulsing radar core glow
        Rectangle {
            width: 340; height: 340; radius: 170
            anchors.centerIn: parent
            color: Theme.primary; opacity: 0.13
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 110 }
        }

        Canvas {
            id: sonarCanvas
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const cx = width * 0.5 + root.smoothX * 14;
                const cy = height * 0.5 + root.smoothY * 10;
                const maxR = Math.max(width, height) * 0.56;
                const angle = root.phase * 0.48;

                // Subtle crosshair axes
                ctx.strokeStyle = "rgba(255,255,255,0.045)";
                ctx.lineWidth = 1;
                ctx.beginPath();
                ctx.moveTo(cx - maxR, cy);
                ctx.lineTo(cx + maxR, cy);
                ctx.moveTo(cx, cy - maxR);
                ctx.lineTo(cx, cy + maxR);
                ctx.stroke();

                // Soft rotating radar sweep wedge
                const sweepSpan = 0.62;
                for (let s = 0; s < 16; s++) {
                    const f = s / 16;
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.arc(cx, cy, maxR, angle - sweepSpan * (1 - f), angle - sweepSpan * (1 - f - 1 / 16), false);
                    ctx.closePath();
                    ctx.fillStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.005 + f * 0.012).toString();
                    ctx.fill();
                }

                // Crisp leading sweep needle
                ctx.strokeStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.28).toString();
                ctx.lineWidth = 1.3;
                ctx.beginPath();
                ctx.moveTo(cx, cy);
                ctx.lineTo(cx + Math.cos(angle) * maxR, cy + Math.sin(angle) * maxR);
                ctx.stroke();

                // Concentric guide rings
                for (let r = 95; r < maxR; r += 95) {
                    ctx.strokeStyle = "rgba(255,255,255,0.08)";
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, Math.PI * 2, false);
                    ctx.stroke();
                }

                // Compass ticks on outer measurement ring
                const tickR = 285;
                ctx.strokeStyle = "rgba(255,255,255,0.16)";
                for (let i = 0; i < 48; i++) {
                    const a = (i / 48) * Math.PI * 2;
                    const len = i % 12 === 0 ? 11 : (i % 4 === 0 ? 7 : 4);
                    ctx.beginPath();
                    ctx.moveTo(cx + Math.cos(a) * (tickR - len), cy + Math.sin(a) * (tickR - len));
                    ctx.lineTo(cx + Math.cos(a) * tickR, cy + Math.sin(a) * tickR);
                    ctx.stroke();
                }

                // Random RED target blips spawned on each password character!
                const now = Date.now();
                for (let i = 0; i < root.blips.length; i++) {
                    const b = root.blips[i];
                    const age = (now - b.t) / 3600;
                    if (age < 0 || age >= 1)
                        continue;
                    const bx = cx + Math.cos(b.angle) * (b.dist * maxR * 0.85);
                    const by = cy + Math.sin(b.angle) * (b.dist * maxR * 0.85);

                    // Brief brightness flare when the sweep passes over the blip
                    let angDiff = ((angle - b.angle) % (Math.PI * 2) + Math.PI * 2) % (Math.PI * 2);
                    const sweepFlare = angDiff < 0.45 ? (1 - angDiff / 0.45) * 0.55 : 0;
                    const alpha = Math.min(1.0, (1 - age) * 0.85 + sweepFlare);
                    const pingR = 5 + ((age * 2.5) % 1.0) * 14;

                    // Pulsing red ring
                    ctx.strokeStyle = Qt.rgba(1.0, 0.28, 0.34, alpha * 0.48).toString();
                    ctx.lineWidth = 1.2;
                    ctx.beginPath();
                    ctx.arc(bx, by, pingR, 0, Math.PI * 2, false);
                    ctx.stroke();

                    // Soft red glow
                    ctx.fillStyle = Qt.rgba(1.0, 0.24, 0.30, alpha * 0.28).toString();
                    ctx.beginPath();
                    ctx.arc(bx, by, 7.5, 0, Math.PI * 2, false);
                    ctx.fill();

                    // Crisp red target dot
                    ctx.fillStyle = Qt.rgba(1.0, 0.32, 0.38, alpha).toString();
                    ctx.beginPath();
                    ctx.arc(bx, by, 2.8, 0, Math.PI * 2, false);
                    ctx.fill();
                }

                // Dual-halo overlapping keystroke ripples from center
                for (let i = 0; i < root.ripples.length; i++) {
                    const age = (now - root.ripples[i].t) / 1500;
                    if (age >= 0 && age < 1) {
                        const eased = 1 - Math.pow(1 - age, 3);
                        const r = 48 + eased * maxR;
                        const alpha = (1 - age) * 0.62;
                        ctx.strokeStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, alpha * 0.32).toString();
                        ctx.lineWidth = 7.5 * (1 - age * 0.4);
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, 0, Math.PI * 2, false);
                        ctx.stroke();
                        ctx.strokeStyle = Qt.rgba(1, 1, 1, alpha).toString();
                        ctx.lineWidth = 1.5;
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, 0, Math.PI * 2, false);
                        ctx.stroke();
                    }
                }
            }
        }
    }

    // === 3. Geometric Constellations (drifting linked node network tinted to wallpaper palette) ===
    Item {
        anchors.fill: parent
        opacity: root.activeStyleIndex === 3 ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 750; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.darker(Theme.surface, 1.22) }
                GradientStop { position: 1.0; color: Theme.surfaceContainerHigh }
            }
        }

        Canvas {
            id: constCanvas
            anchors.fill: parent
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const maxDist = 180;
                const list = root.nodes;
                const offX = root.smoothX * 22;
                const offY = root.smoothY * 16;

                ctx.lineWidth = 1.0;
                for (let i = 0; i < list.length; i++) {
                    const x1 = list[i].x * width + offX;
                    const y1 = list[i].y * height + offY;
                    for (let j = i + 1; j < list.length; j++) {
                        const x2 = list[j].x * width + offX;
                        const y2 = list[j].y * height + offY;
                        const d = Math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
                        if (d < maxDist) {
                            const alpha = (1 - d / maxDist) * 0.30;
                            ctx.strokeStyle = Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, alpha).toString();
                            ctx.beginPath();
                            ctx.moveTo(x1, y1);
                            ctx.lineTo(x2, y2);
                            ctx.stroke();
                        }
                    }
                }

                for (let i = 0; i < list.length; i++) {
                    const x = list[i].x * width + offX;
                    const y = list[i].y * height + offY;
                    const col = list[i].tint ? Theme.tertiary : Theme.primary;
                    ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.24).toString();
                    ctx.beginPath();
                    ctx.arc(x, y, list[i].r * 2.5, 0, Math.PI * 2, false);
                    ctx.fill();
                    ctx.fillStyle = "rgba(255,255,255,0.78)";
                    ctx.beginPath();
                    ctx.arc(x, y, list[i].r, 0, Math.PI * 2, false);
                    ctx.fill();
                }
            }
        }
    }

    // Calibrated dark vignette — guarantees crisp contrast on all 4 styles & palettes
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.24) }
            GradientStop { position: 0.38; color: "transparent" }
            GradientStop { position: 0.72; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.36) }
        }
    }
}
