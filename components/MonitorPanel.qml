import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "../RcloneLogic.js" as Logic
import "../UiText.js" as UiText

PopoutComponent {
    id: panel
    required property var monitor
    required property string lang
    required property int viewportHeight
    readonly property var live: monitor.live
    readonly property var quota: monitor.quota
    readonly property var limit: monitor.bandwidth
    function t(key) { return UiText.tr(lang, key); }

    headerText: t("title")
    headerActions: Component {
        DActionButton {
            buttonSize: Theme.buttonHeightXS
            iconSize: Theme.iconSizeSmall
            iconName: "refresh"
            tooltipText: panel.t("refresh")
            onClicked: panel.monitor.refresh()
        }
    }

    onImplicitHeightChanged: {
        if (parentPopout?.shouldBeVisible)
            Qt.callLater(() => parentPopout?.updateSurfacePosition());
    }

    component Note: StyledText {
        width: parent.width
        font.pixelSize: Theme.fontSizeSmall
        textFormat: Text.PlainText
        color: Theme.surfaceVariantText
        wrapMode: Text.Wrap
    }

    component Action: DButton {
        buttonHeight: Theme.buttonHeightXS
        backgroundColor: Theme.chipSurface
        textColor: Theme.surfaceText
        minimumWidth: 0
        maximumWidth: panel.width - 2 * Theme.spacingM
        horizontalPadding: Theme.spacingS
    }

    DFlickable {
        id: view
        width: parent.width
        height: Math.min(body.implicitHeight, panel.viewportHeight)
        contentWidth: width
        contentHeight: body.implicitHeight
        interactive: contentHeight > height
        clip: true

        Column {
            id: body
            width: view.width
            spacing: Theme.spacingS

            SectionCard {
                width: parent.width
                color: Theme.surfaceContainerHigh
                Row {
                    width: parent.width
                    spacing: Theme.spacingS
                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: panel.monitor.online ? "cloud_done" : "cloud_off"
                        color: panel.monitor.online ? Theme.primary : Theme.error
                        size: Theme.iconSize
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: panel.t(panel.monitor.state)
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Font.DemiBold
                        color: Theme.surfaceText
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: panel.monitor.online && panel.monitor.problem
                        text: panel.t("issue")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.warning
                    }
                }
                Note {
                    visible: !panel.monitor.online
                    text: panel.t(panel.monitor.state === "auth" ? "authGuide" : "guide")
                }
                Row {
                    width: parent.width
                    visible: panel.monitor.online
                    Repeater {
                        model: ["up", "down"]
                        delegate: Row {
                            required property string modelData
                            width: parent.width / 2
                            spacing: Theme.spacingXS
                            DIcon {
                                name: modelData === "up" ? "arrow_upward" : "arrow_downward"
                                color: Theme.primary
                                size: Theme.iconSize
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            StyledText {
                                text: Logic.rate(panel.live[modelData])
                                color: Theme.surfaceText
                                font.pixelSize: Theme.fontSizeLarge
                                font.weight: Font.Medium
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                }
                Flow {
                    width: parent.width
                    spacing: Theme.spacingXS
                    Action {
                        iconName: "folder_open"
                        text: panel.t("open")
                        enabled: !!panel.monitor.mount
                        onClicked: panel.monitor.openFolder()
                    }
                    Action {
                        text: panel.t("forget")
                        tooltipText: panel.t("forgetTip")
                        enabled: panel.monitor.online && !panel.monitor.busy
                        onClicked: panel.monitor.request("forget")
                    }
                    Action {
                        iconName: "speed"
                        text: panel.limit?.active ? panel.t("unlimited")
                            : panel.t("limit") + (panel.limit ? " " + panel.monitor.preset : "")
                        tooltipText: panel.limit?.active ? panel.limit.rate : panel.t("presetHint")
                        backgroundColor: panel.limit?.active ? Theme.primary : Theme.chipSurface
                        textColor: panel.limit?.active ? Theme.primaryText : Theme.surfaceText
                        enabled: panel.monitor.online && !!panel.limit && !panel.monitor.busy
                        onClicked: panel.monitor.request("limit")
                    }
                }
                Note {
                    visible: !!panel.monitor.notice
                    text: panel.t(panel.monitor.notice)
                    color: panel.monitor.notice === "failed" ? Theme.error : Theme.primary
                }
                Note {
                    visible: panel.monitor.online && !panel.monitor.queueAvailable
                    text: panel.t("missingQueue")
                    color: Theme.warning
                }
                Note {
                    visible: panel.monitor.online && !panel.live.active && !panel.live.waiting
                    text: panel.t("empty")
                }
            }

            Repeater {
                model: ["upload", "download", "other"]
                delegate: SectionCard {
                    id: group
                    required property string modelData
                    readonly property var entries: panel.live[modelData]
                    property int shown: 30
                    onVisibleChanged: {
                        if (!visible)
                            shown = 30;
                    }
                    width: body.width
                    visible: entries.length > 0
                    title: panel.t(modelData)
                    icon: modelData === "upload" ? "cloud_upload" : modelData === "download" ? "cloud_download" : "swap_horiz"
                    detail: String(entries.length)
                    Repeater {
                        model: Math.min(group.shown, group.entries.length)
                        delegate: TransferRow {
                            required property int index
                            width: parent.width
                            lang: panel.lang
                            entry: group.entries[index] || ({ name: "" })
                        }
                    }
                    Action {
                        visible: group.entries.length > group.shown
                        text: panel.t("more") + " (+" + Math.min(30, group.entries.length - group.shown) + ")"
                        onClicked: group.shown += 30
                    }
                }
            }

            SectionCard {
                width: parent.width
                title: panel.t("storage")
                icon: "hard_drive"
                Note {
                    text: panel.monitor.mount || "—"
                    maximumLineCount: 1
                    elide: Text.ElideMiddle
                }
                ProgressTrack {
                    width: parent.width
                    visible: !!panel.quota && !panel.quota.unmetered
                    fraction: panel.quota?.fraction || 0
                }
                Note {
                    text: !panel.quota ? panel.t("noMount") : panel.quota.unmetered ? panel.t("unmetered")
                        : panel.t("used") + " " + Logic.bytes(panel.quota.used) + " / " + Logic.bytes(panel.quota.total)
                            + " · " + panel.t("free") + " " + Logic.bytes(panel.quota.free)
                }
            }

            SectionCard {
                width: parent.width
                title: panel.t("history")
                icon: "history"
                detail: panel.monitor.online && panel.monitor.historyAvailable ? ""
                    : panel.t(panel.monitor.recent.length ? "cached" : "unavailable")
                Note {
                    visible: panel.monitor.online && panel.monitor.historyAvailable && !panel.monitor.recent.length
                    text: panel.t("noHistory")
                }
                Repeater {
                    model: panel.monitor.recent.length
                    delegate: TransferRow {
                        required property int index
                        width: parent.width
                        lang: panel.lang
                        historical: true
                        entry: panel.monitor.recent[index] || ({ name: "" })
                    }
                }
            }
        }
    }
}
