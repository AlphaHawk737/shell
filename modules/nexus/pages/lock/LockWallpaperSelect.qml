pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common
import "../../../lock/custom/services" as LockServices

PageBase {
    id: root

    title: Tr.tr("Lock screen wallpapers")
    isSubPage: true

    readonly property string normalizedWallsDir: Paths.wallsdir.replace(/\/+$/, "")
    // Filter strictly to static supported image files (no videos/GIFs!)
    readonly property var validWalls: {
        const all = Wallpapers.list || [];
        return all.filter(w => w && Images.isValidImageByName(String(w.name || "").toLowerCase()));
    }
    readonly property string activeWallPath: LockServices.Theme.customBackground.trim()
    readonly property var gridItems: {
        const baseDir = root.normalizedWallsDir;
        const categories = Object.create(null);
        const list = [];
        for (const w of root.validWalls) {
            const pdir = String(w.parentDir || "").replace(/\/+$/, "");
            if (pdir !== baseDir) {
                const category = Wallpapers.getCategoryFor(w);
                if (category && (!(category in categories) || categories[category].name.localeCompare(w.name) > 0))
                    categories[category] = w;
            } else {
                list.push(w);
            }
        }
        for (const k of Object.keys(categories))
            list.push(categories[k]);
        list.sort((a, b) => ((String(a.parentDir || "").replace(/\/+$/, "") === baseDir) - (String(b.parentDir || "").replace(/\/+$/, "") === baseDir)) || a.name.localeCompare(b.name));
        return list;
    }
    readonly property var paddedGridItems: {
        const out = gridItems.slice();
        if (out.length === 0)
            return [];
        while (out.length < Config.nexus.wallpapersPerRow)
            out.push(null);
        return out;
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        FileDialog {
            id: browseDialog

            title: Tr.tr("Select lock screen wallpaper")
            filterLabel: Tr.tr("Image files")
            filters: Images.validImageExtensions
            onAccepted: path => {
                LockServices.Theme.updateConfig({ background: path });
                root.nState.closeSubPage();
            }
        }

        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.medium
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "photo_library"
                text: Tr.tr("Browse")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: browseDialog.open()
            }

            IconTextButton {
                icon: "shuffle"
                text: Tr.tr("Random")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: IconTextButton.Tonal
                disabled: root.validWalls.length === 0
                onClicked: {
                    const pool = root.validWalls.filter(w => String(w.path) !== root.activeWallPath);
                    const list = pool.length > 0 ? pool : root.validWalls;
                    if (list.length > 0) {
                        const idx = Math.floor(Math.random() * list.length);
                        LockServices.Theme.updateConfig({ background: String(list[idx].path) });
                        root.nState.closeSubPage();
                    }
                }
            }

            IconTextButton {
                icon: "sync"
                text: Tr.tr("Follow desktop")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: root.activeWallPath.length === 0 ? IconTextButton.Filled : IconTextButton.Tonal
                onClicked: {
                    LockServices.Theme.updateConfig({ background: "" });
                    root.nState.closeSubPage();
                }
            }
        }

        WallItem {
            imgHeight: Math.round(width * 0.3)
            radius: Tokens.rounding.extraLarge
            source: Quickshell.shellPath("assets/wallpaper.webp")
            text: Tr.tr("Featured wallpaper")
            fillLabel: false
            onClicked: {
                LockServices.Theme.updateConfig({ background: Quickshell.shellPath("assets/wallpaper.webp") });
                root.nState.closeSubPage();
            }
        }

        StyledText {
            Layout.topMargin: Tokens.spacing.large
            text: Tr.tr("Local wallpapers")
            font: Tokens.font.title.small
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.gridItems.length > 0

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                model: root.paddedGridItems

                WallItem {
                    required property FileSystemEntry modelData

                    opacity: modelData ? 1 : 0
                    enabled: !!modelData

                    source: String(modelData?.path ?? "")
                    text: {
                        if (!modelData)
                            return "";
                        const pdir = String(modelData.parentDir || "").replace(/\/+$/, "");
                        if (pdir !== root.normalizedWallsDir) {
                            const category = Wallpapers.getCategoryFor(modelData);
                            return category ? (category.slice(0, 1).toUpperCase() + category.slice(1)) : modelData.name;
                        }
                        return modelData.name;
                    }
                    onClicked: {
                        if (!modelData)
                            return;
                        const pdir = String(modelData.parentDir || "").replace(/\/+$/, "");
                        if (pdir !== root.normalizedWallsDir) {
                            root.nState.selectedWallpaperCategory = Wallpapers.getCategoryFor(modelData);
                            root.nState.openSubPage(3); // LockWallpaperCategory
                        } else {
                            LockServices.Theme.updateConfig({ background: String(modelData.path) });
                            root.nState.closeSubPage();
                        }
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true

            asynchronous: true
            active: root.gridItems.length === 0
            visible: active

            sourceComponent: StyledRect {
                color: Colours.tPalette.m3surfaceContainer
                radius: Tokens.rounding.extraLarge
                implicitHeight: noWallsLayout.implicitHeight + Tokens.padding.extraExtraLarge * 2

                ColumnLayout {
                    id: noWallsLayout

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "hide_image"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("No local image wallpapers found")
                        color: Colours.palette.m3outline
                        font: Tokens.font.title.small
                    }

                    IconTextButton {
                        Layout.alignment: Qt.AlignHCenter
                        icon: "photo_library"
                        text: Tr.tr("Browse files")
                        type: IconTextButton.Tonal
                        isRound: true
                        onClicked: browseDialog.open()
                    }
                }
            }
        }
    }
}
