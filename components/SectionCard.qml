import QtQuick
import qs.Common
import qs.DCommon.Widgets

Rectangle {
    id: card
    property string title: ""
    property string icon: ""
    property string detail: ""
    default property alias contents: body.data
    implicitHeight: body.implicitHeight + 2 * Theme.spacingM
    radius: Theme.cornerRadiusL
    color: Theme.cardSurface

    Column {
        id: body
        x: Theme.spacingM
        y: Theme.spacingM
        width: Math.max(0, card.width - 2 * x)
        spacing: Theme.spacingS
        Row {
            visible: !!card.title
            width: parent.width
            spacing: Theme.spacingS
            DIcon {
                name: card.icon
                color: Theme.primary
                size: Theme.iconSizeSmall
                anchors.verticalCenter: parent.verticalCenter
            }
            StyledText {
                text: card.title
                color: Theme.surfaceText
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontSizeMedium
                anchors.verticalCenter: parent.verticalCenter
            }
            StyledText {
                text: card.detail
                color: Theme.surfaceVariantText
                font.pixelSize: Theme.fontSizeSmall
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
