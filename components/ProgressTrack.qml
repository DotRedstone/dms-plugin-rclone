import QtQuick
import qs.Common

Rectangle {
    id: track
    required property real fraction
    height: 6
    radius: height / 2
    color: Theme.surfaceContainerHighest
    Rectangle {
        width: track.width * track.fraction
        height: parent.height
        radius: parent.radius
        color: Theme.primary
    }
}
