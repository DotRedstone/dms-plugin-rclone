import QtQuick
import Quickshell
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
    readonly property var activity: monitor.activity
    readonly property bool masked: !!monitor.settings.mask
    property bool failuresOnly: false
    property int historyLimit: 4
    readonly property var historyRows: failuresOnly ? monitor.failedRows : monitor.recent
    readonly property var gateway: monitor.gateway
    readonly property var quota: gateway ? gateway.quota : monitor.quota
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

            Flow {
                width: parent.width
                visible: panel.monitor.book.items.length > 1
                spacing: Theme.spacingXS
                Repeater {
                    model: panel.monitor.book.items
                    Action {
                        required property var modelData
                        required property int index
                        readonly property bool selected: panel.monitor.book.index === index
                        text: panel.masked ? "#" + (index + 1) : modelData.label || panel.t("defaultProfile")
                        backgroundColor: selected ? Theme.primaryContainer : Theme.chipSurface
                        textColor: selected ? Theme.onPrimaryContainer : Theme.surfaceText
                        enabled: !panel.monitor.busy
                        onClicked: panel.monitor.selectProfile(index)
                    }
                }
            }
            SectionCard {
                width: parent.width
                color: Theme.surfaceContainerHigh
                Row {
                    width: parent.width
                    spacing: Theme.spacingS
                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: panel.monitor.online ? "computer" : "cloud_off"
                        color: panel.monitor.online ? Theme.primary : Theme.error
                        size: Theme.iconSize
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: panel.monitor.direct && panel.monitor.online ? panel.t("driveDirect")
                            : (panel.gateway ? panel.t("localStage") + " · " : "") + panel.t(panel.monitor.state)
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Font.DemiBold
                        color: Theme.surfaceText
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: panel.monitor.online && panel.monitor.problem
                        text: panel.t(panel.monitor.currentIssue || "issue")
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
                                color: modelData === "up" ? Theme.primary : Theme.tertiary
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
                Note {
                    visible: panel.monitor.samples.length > 0
                    text: panel.t("graph")
                }
                SpeedGraph {
                    width: parent.width
                    samples: panel.monitor.samples
                    visible: samples.length > 0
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
                        visible: panel.monitor.direct
                        iconName: "open_in_new"
                        text: panel.t("openDrive")
                        onClicked: Quickshell.execDetached(["xdg-open", "https://drive.google.com/drive/my-drive"])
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
                    visible: panel.monitor.online && panel.monitor.queueAvailable && !panel.live.active && !panel.live.waiting
                    text: panel.activity ? panel.t("idleAll") : panel.gateway ? panel.t("stageIdle") : panel.t(panel.monitor.folders.length ? "folderIdle" : "empty")
                }
                Note {
                    visible: panel.monitor.online && panel.monitor.cacheBytes !== null
                    text: panel.t("localCache") + "  " + Logic.bytes(panel.monitor.cacheBytes || 0)
                }
            }

            SectionCard {
                width: parent.width
                visible: !!panel.activity || panel.monitor.historyAvailable || panel.monitor.total.days > 0
                title: panel.t(panel.monitor.period)
                icon: "today"
                detail: panel.monitor.total.count + " " + panel.t("counted")
                Flow {
                    width: parent.width
                    spacing: Theme.spacingXS
                    Repeater {
                        model: ["today", "week", "month"]
                        Action {
                            required property string modelData
                            readonly property bool selected: panel.monitor.period === modelData
                            text: panel.t(modelData)
                            backgroundColor: selected ? Theme.primaryContainer : Theme.chipSurface
                            textColor: selected ? Theme.onPrimaryContainer : Theme.surfaceText
                            onClicked: panel.monitor.period = modelData
                        }
                    }
                }
                Row {
                    width: parent.width
                    Repeater {
                        model: ["upload", "download"]
                        delegate: Column {
                            required property string modelData
                            width: parent.width / 2
                            Note { text: panel.t(modelData === "upload" ? "todayUp" : "todayDown") }
                            StyledText {
                                text: Logic.bytes(panel.monitor.total[modelData])
                                color: Theme.primary
                                font.pixelSize: Theme.fontSizeLarge
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }
                Note {
                    visible: !panel.activity || panel.monitor.period !== "today"
                    text: panel.t("observedOnly") + " · " + panel.t("observed") + " " + panel.monitor.total.days
                }
                Note {
                    visible: !!panel.activity?.since && panel.monitor.period === "today"
                    text: panel.t("since") + " " + Qt.formatDateTime(new Date((panel.activity?.since || 0) * 1000), "hh:mm")
                        + (panel.activity?.partial ? " · " + panel.t("partial") : "")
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
                            masked: panel.masked
                            canRetry: panel.monitor.online && !panel.monitor.polling && !panel.monitor.busy
                            onRetryRequested: panel.monitor.retry(entry)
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
                title: panel.t("history")
                icon: "history"
                detail: panel.activity ? String(panel.historyRows.length) : panel.monitor.online && panel.monitor.historyAvailable ? ""
                    : panel.t(panel.monitor.recent.length ? "cached" : "unavailable")
                Flow {
                    width: parent.width
                    spacing: Theme.spacingXS
                    Action {
                        visible: panel.failuresOnly || panel.monitor.failedRows.length > 0
                        text: panel.failuresOnly ? panel.t("showAll") : panel.t("showFailures") + " · " + panel.monitor.failedRows.length
                        onClicked: {
                            panel.failuresOnly = !panel.failuresOnly;
                            panel.historyLimit = 4;
                        }
                    }
                    Action {
                        visible: panel.monitor.unread
                        text: panel.t("markRead")
                        onClicked: panel.monitor.acknowledgeFailures()
                    }
                }
                Note {
                    visible: panel.monitor.direct && !panel.activity
                    text: panel.t("noActivity")
                }
                Note {
                    visible: !!(panel.activity || panel.monitor.historyAvailable) && !panel.historyRows.length
                    text: panel.t(panel.failuresOnly ? "noFailures" : "noHistory")
                }
                Repeater {
                    model: Math.min(panel.historyLimit, panel.historyRows.length)
                    delegate: TransferRow {
                        required property int index
                        width: parent.width
                        lang: panel.lang
                        historical: true
                        masked: panel.masked
                        entry: panel.historyRows[index] || ({ name: "" })
                        acknowledged: panel.monitor.acknowledged.includes(entry.failureId)
                    }
                }
                Action {
                    visible: panel.historyRows.length > panel.historyLimit
                    text: panel.t("more") + " (+" + (panel.historyRows.length - panel.historyLimit) + ")"
                    onClicked: panel.historyLimit = 30
                }
            }

            SectionCard {
                width: parent.width
                visible: panel.monitor.folders.length > 0
                title: panel.t("folders")
                icon: "folder_copy"
                detail: panel.monitor.workingFolders ? panel.t("phase_sync") + " · " + panel.monitor.workingFolders : ""
                Repeater {
                    model: panel.monitor.folders
                    delegate: Column {
                        required property var modelData
                        width: parent.width
                        spacing: Theme.spacingXS
                        Row {
                            width: parent.width
                            spacing: Theme.spacingS
                            DIcon {
                                name: modelData.stage === "error" ? "warning" : modelData.active ? "sync"
                                    : modelData.stage === "ok" || modelData.stage === "mounted" ? "check_circle" : "schedule"
                                size: Theme.iconSizeSmall
                                color: status.color
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            StyledText {
                                width: Math.max(0, parent.width - Theme.iconSizeSmall - status.width - 2 * parent.spacing)
                                textFormat: Text.PlainText
                                text: (panel.masked ? panel.t("hidden") : modelData.name) + " · " + panel.t("folder_" + modelData.mode)
                                elide: Text.ElideRight
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceText
                            }
                            StyledText {
                                id: status
                                width: Math.min(implicitWidth, parent.width * 0.56)
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                font.pixelSize: Theme.fontSizeSmall
                                color: modelData.stage === "error" ? Theme.error
                                    : modelData.active ? Theme.primary : Theme.surfaceVariantText
                                text: {
                                    const row = modelData;
                                    const label = panel.t(row.mode === "backup" && row.stage === "ok" ? "lastCheck" : "phase_" + row.stage);
                                    if (row.stage === "ok" && row.last)
                                        return label + " " + Qt.formatDateTime(new Date(row.last * 1000), "MM-dd hh:mm");
                                    if (row.stage === "writing" || row.stage === "deferred")
                                        return label + " " + row.waiting;
                                    if (row.active && row.total)
                                        return label + " " + row.done + "/" + row.total;
                                    return label;
                                }
                            }
                        }
                        ProgressTrack {
                            visible: modelData.size > 0
                            width: parent.width
                            fraction: modelData.fraction
                        }
                        Note {
                            visible: modelData.size > 0
                            text: Logic.bytes(modelData.sent) + " / " + Logic.bytes(modelData.size)
                                + (modelData.speed ? " · " + Logic.rate(modelData.speed) : "")
                        }
                    }
                }
            }

            SectionCard {
                id: upstream
                readonly property var status: panel.gateway || ({})
                readonly property bool known: !!panel.gateway && status.alarm !== "unknown"
                width: parent.width
                visible: !!panel.gateway
                title: panel.t("upstream")
                icon: status.alarm ? "warning" : "cloud_upload"
                detail: known ? panel.t("sampled") + " " + Qt.formatTime(new Date(status.at * 1000), "hh:mm") : ""
                Note {
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Font.DemiBold
                    color: upstream.status.alarm ? Theme.error : Theme.primary
                    text: panel.t(({ rate: "stageRate", retry: "stageRetry", error: "stageError",
                        full: "stageFull", unknown: "stageUnknown" })[upstream.status.alarm]
                        || (upstream.status.pending ? "stageBusy" : "stageIdle"))
                }
                Note {
                    visible: upstream.known && !!upstream.status.pending
                    text: panel.t("working") + " " + (upstream.status.active || 0) + "   ·   "
                        + panel.t("queuedCount") + " " + (upstream.status.waiting || 0)
                        + "   ·   " + Logic.bytes(upstream.status.bytes || 0)
                }
                Note {
                    visible: upstream.known && !!(upstream.status.temporary || upstream.status.retries)
                    text: panel.t("temporaryParts") + " " + (upstream.status.temporary || 0)
                        + "   ·   " + panel.t("maxRetries") + " " + (upstream.status.retries || 0)
                }
                Action {
                    visible: !!upstream.status.drive
                    iconName: "open_in_new"
                    text: panel.t("openDrive")
                    onClicked: Quickshell.execDetached(["xdg-open", "https://drive.google.com/drive/my-drive"])
                }
            }

            SectionCard {
                width: parent.width
                title: panel.t(panel.gateway || panel.monitor.direct ? "cloudSpace" : "storage")
                detail: panel.quota?.at ? panel.t("sampled") + " " + Qt.formatTime(new Date(panel.quota.at * 1000), "hh:mm") : ""
                icon: "hard_drive"
                Note {
                    text: panel.masked ? panel.t("hidden") : panel.monitor.mount || "—"
                    maximumLineCount: 1
                    elide: Text.ElideMiddle
                }
                ProgressTrack {
                    width: parent.width
                    visible: !!panel.quota && !panel.quota.unmetered
                    fraction: panel.quota?.fraction || 0
                }
                Note {
                    text: !panel.quota ? panel.t(panel.gateway ? "quotaMissing" : "noMount") : panel.quota.unmetered ? panel.t("unmetered")
                        : panel.t("used") + " " + Logic.bytes(panel.quota.used) + " / " + Logic.bytes(panel.quota.total)
                            + " · " + panel.t("free") + " " + Logic.bytes(panel.quota.free)
                }
            }

        }
    }
}
