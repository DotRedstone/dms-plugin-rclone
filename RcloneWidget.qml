import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "components"
import "RcloneLogic.js" as Logic
import "UiText.js" as UiText

PluginComponent {
    id: root

    readonly property bool registered: pluginService !== null && pluginId === "rclone"
    readonly property string lang: UiText.language(pluginData.language, Qt.locale().name)
    readonly property var monitor: RcloneMonitor
    readonly property var live: monitor.live
    readonly property bool warning: monitor.online && (monitor.problem || monitor.folderError || !monitor.queueAvailable || !!monitor.gateway?.alarm)
    readonly property color tone: monitor.online ? (warning ? Theme.warning : Theme.primary)
        : monitor.state === "connecting" ? Theme.surfaceVariantText : Theme.error
    readonly property string symbol: {
        if (!monitor.online)
            return monitor.state === "connecting" ? "cloud" : "cloud_off";
        if (live.active) {
            if (live.other.length || (live.upload.length > live.waiting && live.download.length))
                return "swap_vert";
            return live.download.length ? "arrow_downward" : "arrow_upward";
        }
        if (!warning && monitor.workingFolders)
            return "sync";
        return warning ? "warning" : (live.waiting || monitor.gateway?.pending) ? "schedule" : "cloud";
    }
    readonly property string progress: live.percent < 0 ? "" : live.percent + "%"
    readonly property string speed: Logic.rate(live.speed, true)
    readonly property string label: {
        if (pluginData.display === "icon")
            return "";
        if (live.active)
            return (progress ? progress + " · " : "") + speed;
        if (live.waiting)
            return String(live.waiting);
        if (monitor.online && monitor.gateway?.pending)
            return String(monitor.gateway.pending);
        if (monitor.online && monitor.workingFolders && !warning)
            return String(monitor.workingFolders);
        return pluginData.display === "always" ? UiText.tr(lang, monitor.online ? "idleState" : monitor.state) : "";
    }

    onRegisteredChanged: {
        if (registered)
            monitor.attach(root);
        else
            monitor.detach(root);
    }
    Component.onCompleted: {
        if (registered)
            monitor.attach(root);
    }
    Component.onDestruction: RcloneMonitor.detach(root)
    onInteractionActiveChanged: {
        if (interactionActive)
            monitor.refresh();
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS
            DIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: root.symbol
                color: root.tone
                size: root.iconSize
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0
                text: root.label
                color: Theme.surfaceText
                font.pixelSize: root.textSize
                font.weight: Font.Medium
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXXS
            DIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: root.symbol
                color: root.tone
                size: root.iconSize
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(root.iconSize, root.widgetThickness)
                visible: root.label.length > 0
                text: root.live.active ? [root.progress, root.speed].filter(Boolean).join("\n") : root.label
                color: Theme.surfaceText
                font.pixelSize: Theme.fontSizeSmall
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit
                wrapMode: Text.NoWrap
                minimumPixelSize: 7
                elide: Text.ElideRight
            }
        }
    }

    popoutWidth: 456
    popoutContent: Component {
        MonitorPanel {
            monitor: root.monitor
            lang: root.lang
            viewportHeight: Math.max(260, Math.min(640,
                (root.parentScreen?.height || 1080) - root.barThickness - root.barSpacing - 150))
        }
    }
}
