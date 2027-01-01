pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "../../../lock/custom/services" as LockServices

PageBase {
    id: root

    title: Tr.tr("Privacy filter lists")
    isSubPage: true

    Component.onDestruction: LockServices.Theme.flushPendingConfig()

    component FilterListSection: ColumnLayout {
        id: section

        required property string heading
        required property string description
        required property string configKey
        required property var items
        required property var defaultItems
        required property string placeholder
        property bool first: false

        property string feedbackText: ""
        property bool confirmReset: false

        Timer {
            id: resetTimer
            interval: 4000
            onTriggered: section.confirmReset = false
        }

        function addItem(raw: string): void {
            const val = (raw || "").trim().toLowerCase();
            if (!val)
                return;
            const next = (section.items || []).slice();
            if (next.indexOf(val) !== -1) {
                section.feedbackText = Tr.tr("Already in list");
                addInput.clear();
                return;
            }
            section.feedbackText = "";
            next.push(val);
            const notifsPatch = ({});
            notifsPatch[section.configKey] = next;
            LockServices.Theme.updateConfig({ notifications: notifsPatch }, false);
            addInput.clear();
        }

        function removeItem(idx: int): void {
            const next = (section.items || []).slice();
            if (idx < 0 || idx >= next.length)
                return;
            next.splice(idx, 1);
            const notifsPatch = ({});
            notifsPatch[section.configKey] = next;
            LockServices.Theme.updateConfig({ notifications: notifsPatch }, false);
        }

        function resetSection(): void {
            if (!section.confirmReset) {
                section.confirmReset = true;
                resetTimer.restart();
                return;
            }
            resetTimer.stop();
            section.confirmReset = false;
            const notifsPatch = ({});
            notifsPatch[section.configKey] = (section.defaultItems || []).slice();
            LockServices.Theme.updateConfig({ notifications: notifsPatch }, false);
        }

        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall / 2

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: section.first ? 0 : Tokens.spacing.largeIncreased
            Layout.bottomMargin: Tokens.spacing.extraSmall
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: Tr.tr("%1 (%2)").arg(section.heading).arg((section.items || []).length)
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: section.description
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                    wrapMode: Text.WordWrap
                }
            }

            TextButton {
                type: TextButton.Text
                isRound: true
                text: section.confirmReset ? Tr.tr("Confirm?") : Tr.tr("Reset")
                onClicked: section.resetSection()
            }
        }

        Repeater {
            model: section.items || []

            delegate: ConnectedRect {
                id: entryRow

                required property var modelData
                required property int index

                first: index === 0
                Layout.fillWidth: true
                implicitHeight: rowContent.implicitHeight + Tokens.padding.small * 2

                RowLayout {
                    id: rowContent

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.medium
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: String(entryRow.modelData)
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    IconButton {
                        type: IconButton.Text
                        isRound: true
                        icon: "close"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.icon.medium
                        label.fill: 0
                        onClicked: section.removeItem(entryRow.index)
                    }
                }
            }
        }

        ConnectedRect {
            first: (section.items || []).length === 0
            last: true
            Layout.fillWidth: true
            implicitHeight: addRow.implicitHeight + Tokens.padding.small * 2

            RowLayout {
                id: addRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: addInput

                    Layout.fillWidth: true
                    verticalPadding: Tokens.padding.small
                    placeholderText: section.feedbackText.length > 0 ? section.feedbackText : section.placeholder
                    onTextEdited: section.feedbackText = ""
                    onAccepted: section.addItem(text)
                }

                IconButton {
                    type: IconButton.Tonal
                    isRound: true
                    icon: "add"
                    font: Tokens.font.icon.medium
                    disabled: addInput.text.trim().length === 0
                    onClicked: section.addItem(addInput.text)
                }
            }
        }
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            text: Tr.tr("Matching is exact and case-insensitive. Priority: private keywords > private apps > safe apps. Both app name and icon name are checked.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        FilterListSection {
            first: true
            heading: Tr.tr("Safe apps")
            description: Tr.tr("Allowlisted apps whose alerts may be shown on the lock screen")
            configKey: "safeApps"
            items: LockServices.Theme.safeApps
            defaultItems: LockServices.Theme.defaultSafeApps
            placeholder: Tr.tr("Add safe app name (e.g. spotify)")
        }

        FilterListSection {
            heading: Tr.tr("Private apps")
            description: Tr.tr("Blocklisted apps hidden from the lock screen drawer")
            configKey: "privateApps"
            items: LockServices.Theme.privateApps
            defaultItems: LockServices.Theme.defaultPrivateApps
            placeholder: Tr.tr("Add private app name (e.g. teams)")
        }

        FilterListSection {
            heading: Tr.tr("Private keywords")
            description: Tr.tr("Sensitive words that hide matching notifications")
            configKey: "privateKeywords"
            items: LockServices.Theme.privateKeywords
            defaultItems: LockServices.Theme.defaultPrivateKeywords
            placeholder: Tr.tr("Add keyword (e.g. invoice)")
        }
    }
}
