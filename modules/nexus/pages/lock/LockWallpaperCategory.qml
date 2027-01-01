pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.services
import qs.utils
import qs.modules.nexus.common
import "../../../lock/custom/services" as LockServices

PageBase {
    id: root

    readonly property string categoryName: String(nState.selectedWallpaperCategory || "")
    title: categoryName ? (categoryName.slice(0, 1).toUpperCase() + categoryName.slice(1)) : Tr.tr("Category")
    isSubPage: true

    readonly property var categoryWalls: {
        if (!categoryName)
            return [];
        return (Wallpapers.list || [])
            .filter(w => w && Images.isValidImageByName(String(w.name || "").toLowerCase()) && Wallpapers.getCategoryFor(w) === categoryName)
            .sort((a, b) => a.name.localeCompare(b.name));
    }
    readonly property var paddedWalls: {
        const out = categoryWalls.slice();
        if (out.length === 0)
            return [];
        while (out.length < Config.nexus.wallpapersPerRow)
            out.push(null);
        return out;
    }

    GridLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth

        columns: Config.nexus.wallpapersPerRow
        rowSpacing: Tokens.spacing.medium
        columnSpacing: Tokens.spacing.large

        Repeater {
            model: root.paddedWalls

            WallItem {
                required property FileSystemEntry modelData

                opacity: modelData ? 1 : 0
                enabled: !!modelData

                source: String(modelData?.path ?? "")
                text: modelData?.name ?? ""
                onClicked: {
                    if (!modelData)
                        return;
                    LockServices.Theme.updateConfig({ background: String(modelData.path) });
                    root.nState.closeSubPage();
                    root.nState.closeSubPage();
                }
            }
        }
    }
}
