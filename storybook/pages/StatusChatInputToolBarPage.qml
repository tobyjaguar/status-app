import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import utils
import shared.status

Item {
    id: root

    StatusChatInputToolBar {
        id: chatToolbar

        sendButton.visible: sendButtonVisibleCheckBox.checked

        width: widthSlider.value || undefined

        anchors.centerIn: parent
    }

    Tracer {
        anchors.fill: chatToolbar
        anchors.margins: -10
    }

    ColumnLayout {
        RowLayout {
            Slider {
                id: widthSlider

                from: 0
                to: 500
                stepSize: 1
            }

            Label {
                text: "width: " + (widthSlider.value || "implicit")
            }
        }

        CheckBox {
            id: sendButtonVisibleCheckBox

            text: "send button visible"
            checked: true
        }
    }
}

// category: Controls
// status: good
