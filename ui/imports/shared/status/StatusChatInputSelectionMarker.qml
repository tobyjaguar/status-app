import QtQuick

Item {
    id: root

    required property rect selectionStartRect
    required property rect selectionEndRect

    property color color: "#007AFF"

    visible: selectionStartRect !== selectionEndRect

    QtObject {
        id: d

        readonly property int markerSize: 12
    }

    Rectangle {
        width: 2

        color: root.color

        Rectangle {
            color: root.color

            width: d.markerSize
            height: d.markerSize
            radius: d.markerSize / 2

            anchors.bottom: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
        }

        x: selectionStartRect.x
        y: selectionStartRect.y
        height: selectionStartRect.height
    }

    Rectangle {
        width: 2

        color: root.color

        Item {
            width: d.markerSize
            height: d.markerSize / 2

            clip: true

            anchors.top: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter

            Rectangle {
                color: root.color

                width: 12
                height: 12
                radius: 6
            }
        }

        x: selectionEndRect.x
        y: selectionEndRect.y
        height: selectionEndRect.height
    }
}
