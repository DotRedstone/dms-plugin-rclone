import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "../RcloneLogic.js" as Logic
import "../UiText.js" as UiText

Column {
    id: row
    required property var entry
    required property string lang
    property bool historical: false
    spacing: Theme.spacingXS
    function t(key) { return UiText.tr(lang, key); }

    Row {
        width: parent.width
        spacing: Theme.spacingS
        DIcon {
            id: glyph
            anchors.verticalCenter: parent.verticalCenter
            name: row.historical ? (row.entry.error ? "error" : "check_circle")
                : row.entry.waiting ? "schedule" : row.entry.kind === "upload" ? "north_east"
                : row.entry.kind === "download" ? "south_west" : "swap_horiz"
            color: row.entry.error ? Theme.error : row.entry.waiting ? Theme.warning : Theme.primary
            size: Theme.iconSizeSmall
            Accessible.name: row.t(row.entry.error ? "error" : row.historical ? "done" : row.entry.kind)
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width - glyph.width - status.width - 2 * parent.spacing)
            textFormat: Text.PlainText
            text: row.entry.name
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.surfaceText
            elide: Text.ElideMiddle
            maximumLineCount: 1
        }
        StyledText {
            id: status
            anchors.verticalCenter: parent.verticalCenter
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            text: row.historical ? Logic.bytes(row.entry.size)
                : row.t(row.entry.waiting ? "waiting" : row.entry.kind === "other" ? "transferring" : row.entry.kind + "ing")
        }
    }

    ProgressTrack {
        width: parent.width
        visible: !row.historical && row.entry.size > 0
        fraction: row.entry.fraction || 0
    }

    StyledText {
        width: parent.width
        textFormat: Text.PlainText
        font.pixelSize: Theme.fontSizeSmall
        color: row.entry.error ? Theme.error : Theme.surfaceVariantText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        text: {
            const x = row.entry;
            if (row.historical)
                return (x.time ? Qt.formatDateTime(new Date(x.time), "MM-dd hh:mm") + " · " : "") + (x.error || row.t("done"));
            if (x.waiting)
                return Logic.bytes(x.size) + " · " + row.t("delay") + " " + Logic.eta(x.eta);
            return Logic.bytes(x.done) + " / " + Logic.bytes(x.size) + " · " + Logic.rate(x.speed)
                + " · " + row.t("remaining") + " " + Logic.eta(x.eta);
        }
    }
}
