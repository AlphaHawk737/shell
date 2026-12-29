import QtQuick
import "../services"

// Expressive abstract canvas art background — organic paint splashes, sweeping brush strokes,
// translucent gouache blobs, and fine splatters over a rich gallery canvas.
// Palette harmonizes with Caelestia's scheme.json. Seeded deterministically per wallpaper (0% CPU loop).
Item {
    id: root

    property bool unlocked: false
    property bool suspended: false

    // Harmonious vibrant palette anchored to Theme.primary
    readonly property real baseHue: {
        const h = Theme.primary.hslHue;
        return (isNaN(h) || h < 0) ? 0.58 : h;
    }
    readonly property color bgDeep: Qt.hsla((baseHue + 0.04) % 1.0, 0.36, 0.14, 1.0)
    readonly property color bgMid: Qt.hsla((baseHue + 0.92) % 1.0, 0.32, 0.22, 1.0)
    readonly property var palette: [
        Qt.hsla(baseHue, 0.82, 0.62, 1.0),                    // vivid primary
        Qt.hsla((baseHue + 0.14) % 1.0, 0.84, 0.60, 1.0),     // electric analog
        Qt.hsla((baseHue + 0.36) % 1.0, 0.86, 0.64, 1.0),     // lively coral/magenta
        Qt.hsla((baseHue + 0.48) % 1.0, 0.90, 0.64, 1.0),     // warm amber/gold
        Qt.hsla((baseHue + 0.72) % 1.0, 0.78, 0.58, 1.0),     // teal/emerald
        Qt.hsla((baseHue + 0.86) % 1.0, 0.76, 0.66, 1.0)      // bright lavender/sky
    ]

    // Simple deterministic PRNG so each wallpaper gets its own consistent composition
    function hashString(str) {
        let h = 2166136261;
        const s = str || "default";
        for (let i = 0; i < s.length; i++) {
            h ^= s.charCodeAt(i);
            h = Math.imul(h, 16777619);
        }
        return h >>> 0;
    }

    function makeRng(seed) {
        let a = seed >>> 0;
        return function() {
            a |= 0; a = (a + 0x6D2B79F5) | 0;
            let t = Math.imul(a ^ (a >>> 15), 1 | a);
            t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
        };
    }

    scale: root.unlocked ? 1.03 : 1.0
    Behavior on scale {
        NumberAnimation { duration: 1300; easing.type: Easing.OutQuint }
    }

    Connections {
        target: Theme
        function onPrimaryChanged(): void { artCanvas.requestPaint(); }
        function onWallpaperPathChanged(): void { artCanvas.requestPaint(); }
    }

    Canvas {
        id: artCanvas
        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Component.onCompleted: requestPaint()

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            if (w <= 0 || h <= 0)
                return;
            ctx.clearRect(0, 0, w, h);

            const rng = root.makeRng(root.hashString(Theme.wallpaperPath));
            const pal = root.palette;

            // 1. Rich gallery canvas base
            const baseGrad = ctx.createLinearGradient(0, 0, w, h);
            baseGrad.addColorStop(0.0, root.bgDeep.toString());
            baseGrad.addColorStop(0.5, root.bgMid.toString());
            baseGrad.addColorStop(1.0, root.bgDeep.toString());
            ctx.fillStyle = baseGrad;
            ctx.fillRect(0, 0, w, h);

            // 2. Subtle woven canvas texture lines
            ctx.strokeStyle = "rgba(255,255,255,0.022)";
            ctx.lineWidth = 1;
            for (let y = 0; y < h; y += 6) {
                ctx.beginPath();
                ctx.moveTo(0, y);
                ctx.lineTo(w, y);
                ctx.stroke();
            }

            // Helper: organic irregular paint blob (smooth closed curve)
            function drawSplashBlob(cx, cy, rx, ry, rot, colA, colB, alpha) {
                const pts = 11;
                const anchors = [];
                for (let i = 0; i < pts; i++) {
                    const ang = (i / pts) * Math.PI * 2;
                    const jitter = 0.62 + rng() * 0.72;
                    anchors.push({
                        x: Math.cos(ang) * rx * jitter,
                        y: Math.sin(ang) * ry * jitter
                    });
                }

                ctx.save();
                ctx.translate(cx, cy);
                ctx.rotate(rot);

                ctx.beginPath();
                const last = anchors[pts - 1];
                const first = anchors[0];
                ctx.moveTo((last.x + first.x) / 2, (last.y + first.y) / 2);
                for (let i = 0; i < pts; i++) {
                    const curr = anchors[i];
                    const next = anchors[(i + 1) % pts];
                    ctx.quadraticCurveTo(curr.x, curr.y, (curr.x + next.x) / 2, (curr.y + next.y) / 2);
                }
                ctx.closePath();

                const g = ctx.createRadialGradient(-rx * 0.25, -ry * 0.25, Math.min(rx, ry) * 0.08, 0, 0, Math.max(rx, ry) * 1.15);
                g.addColorStop(0.0, Qt.rgba(colA.r, colA.g, colA.b, alpha).toString());
                g.addColorStop(0.65, Qt.rgba(colB.r, colB.g, colB.b, alpha * 0.78).toString());
                g.addColorStop(1.0, Qt.rgba(colB.r, colB.g, colB.b, 0.0).toString());
                ctx.fillStyle = g;
                ctx.fill();
                ctx.restore();
            }

            // 3. Large background pigment washes (lively layered splashes)
            const blobCount = 7;
            for (let i = 0; i < blobCount; i++) {
                const cx = (0.08 + rng() * 0.84) * w;
                const cy = (0.10 + rng() * 0.80) * h;
                const rx = (0.16 + rng() * 0.24) * w;
                const ry = (0.18 + rng() * 0.26) * h;
                const colA = pal[Math.floor(rng() * pal.length)];
                const colB = pal[Math.floor(rng() * pal.length)];
                drawSplashBlob(cx, cy, rx, ry, rng() * Math.PI, colA, colB, 0.42 + rng() * 0.22);
            }

            // 4. Expressive sweeping brush strokes across the canvas
            for (let i = 0; i < 6; i++) {
                const col = pal[Math.floor(rng() * pal.length)];
                const x1 = (rng() * 0.4 - 0.1) * w;
                const y1 = (0.1 + rng() * 0.8) * h;
                const x2 = (0.7 + rng() * 0.45) * w;
                const y2 = (0.1 + rng() * 0.8) * h;
                const cx1 = (0.25 + rng() * 0.25) * w;
                const cy1 = (0.05 + rng() * 0.9) * h;
                const cx2 = (0.50 + rng() * 0.25) * w;
                const cy2 = (0.05 + rng() * 0.9) * h;
                const strokeW = 14 + rng() * 44;

                ctx.save();
                ctx.lineCap = "round";
                ctx.globalAlpha = 0.22 + rng() * 0.24;
                ctx.strokeStyle = col.toString();
                ctx.lineWidth = strokeW;
                ctx.beginPath();
                ctx.moveTo(x1, y1);
                ctx.bezierCurveTo(cx1, cy1, cx2, cy2, x2, y2);
                ctx.stroke();

                // Dry-brush bright highlight streak
                ctx.globalAlpha = 0.14 + rng() * 0.16;
                ctx.strokeStyle = "#ffffff";
                ctx.lineWidth = Math.max(1.5, strokeW * 0.10);
                ctx.beginPath();
                ctx.moveTo(x1 + 8, y1 - strokeW * 0.18);
                ctx.bezierCurveTo(cx1 + 8, cy1 - strokeW * 0.18, cx2 + 8, cy2 - strokeW * 0.18, x2 + 8, y2 - strokeW * 0.18);
                ctx.stroke();
                ctx.restore();
            }

            // 5. Mid-size crisp gouache splash accents
            for (let i = 0; i < 6; i++) {
                const cx = (0.12 + rng() * 0.76) * w;
                const cy = (0.12 + rng() * 0.76) * h;
                const r = (0.04 + rng() * 0.07) * Math.min(w, h);
                const colA = pal[Math.floor(rng() * pal.length)];
                const colB = pal[(Math.floor(rng() * pal.length))];
                drawSplashBlob(cx, cy, r * (1.0 + rng() * 0.6), r * (0.8 + rng() * 0.5), rng() * Math.PI, colA, colB, 0.52);
            }

            // 6. Energetic paint splatters & fine droplets radiating around splash zones
            const clusters = 5;
            for (let c = 0; c < clusters; c++) {
                const kx = (0.10 + rng() * 0.80) * w;
                const ky = (0.12 + rng() * 0.76) * h;
                const col = pal[Math.floor(rng() * pal.length)];
                const drops = 18 + Math.floor(rng() * 18);

                for (let d = 0; d < drops; d++) {
                    const ang = rng() * Math.PI * 2;
                    const dist = (10 + Math.pow(rng(), 1.4) * 180);
                    const dx = kx + Math.cos(ang) * dist;
                    const dy = ky + Math.sin(ang) * dist;
                    const dr = 1.2 + Math.pow(rng(), 2.2) * 8.5;

                    ctx.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.36 + rng() * 0.44).toString();
                    ctx.beginPath();
                    ctx.arc(dx, dy, dr, 0, Math.PI * 2, false);
                    ctx.fill();
                }

                // Crisp white micro-speck highlights
                for (let d = 0; d < 8; d++) {
                    const dx = kx + (rng() - 0.5) * 220;
                    const dy = ky + (rng() - 0.5) * 220;
                    const dr = 0.8 + rng() * 2.2;
                    ctx.fillStyle = "rgba(255,255,255," + (0.25 + rng() * 0.4).toFixed(2) + ")";
                    ctx.beginPath();
                    ctx.arc(dx, dy, dr, 0, Math.PI * 2, false);
                    ctx.fill();
                }
            }
        }
    }

    // Soft readability veil on Unlock (vivid & gallery-bright on Rest!)
    Rectangle {
        anchors.fill: parent
        color: "#0b0e16"
        opacity: root.unlocked ? 0.28 : 0.12
        Behavior on opacity {
            NumberAnimation { duration: 1100; easing.type: Easing.OutCubic }
        }
    }

    // Gentle framing vignette so white clock & UI stay sharp against bright splashes
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.22) }
            GradientStop { position: 0.35; color: "transparent" }
            GradientStop { position: 0.72; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.28) }
        }
    }
}
