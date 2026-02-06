import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import StatusQ.Core
import StatusQ.Controls
import StatusQ.Core.Theme

Control {
    id: root

    readonly property alias styleButton: styleButton
    readonly property alias cameraButton: cameraButton
    readonly property alias imageButton: imageButton
    readonly property alias tokenButton: tokenButton
    readonly property alias emojiButton: emojiButton
    readonly property alias mentionButton: mentionButton
    readonly property alias boldButton: boldButton
    readonly property alias italicButton: italicButton
    readonly property alias strikeThroughButton: strikeThroughButton
    readonly property alias codeButton: codeButton
    readonly property alias quoteButton: quoteButton

    readonly property alias sendButton: sendButton

    component ChatIcon: AbstractButton {
        id: chatIconRoot

        padding: Theme.halfPadding / 2

        background: Rectangle {
            radius: Theme.radius

            color: checked ? Theme.palette.baseColor5
                           : StatusColors.transparent
            border.color: checked ? Theme.palette.primaryColor1
                                  : Theme.palette.baseColor3
        }

        contentItem: Item {

            implicitWidth: icon.width
            implicitHeight: icon.height

            StatusIcon {
                id: icon

                icon: chatIconRoot.icon.name
                width: 24 + Math.max(0, Theme.fontSizeOffset * 2)
                height: width

                color: chatIconRoot.checked ? Theme.palette.primaryColor1
                                           : "#647084"
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor

            onPressed: (mouse) => {
                chatIconRoot.toggle()
                mouse.accepted = false
            }

            onClicked: (mouse) => {
                mouse.accepted = false
            }
        }
    }

    QtObject {
        id: d

        readonly property int padding: root.Theme.padding * 3 / 4
    }

    contentItem: RowLayout {
        spacing: d.padding

        Flow {
            id: flow

            Layout.preferredWidth: {
                const visibleChildrenCount = visibleChildren.length
                return styleButton.width * visibleChildrenCount
                        + spacing * (visibleChildrenCount - 1)
            }

            Layout.minimumWidth: styleButton.width * 2 + spacing

            Layout.fillWidth: true

            spacing: d.padding

            ChatIcon {
                id: styleButton

                icon.name: "chat/style"
            }

            ChatIcon {
                id: cameraButton

                visible: !styleButton.checked
                icon.name: "chat/camera"
            }

            ChatIcon {
                id: imageButton

                visible: !styleButton.checked
                icon.name: "chat/image"
            }

            ChatIcon {
                id: tokenButton

                visible: !styleButton.checked
                icon.name: "chat/token"
            }

            ChatIcon {
                id: emojiButton

                visible: !styleButton.checked
                icon.name: "chat/smile"
            }

            ChatIcon {
                id: mentionButton

                visible: !styleButton.checked
                icon.name: "chat/mention"
            }

            ChatIcon {
                id: boldButton

                visible: styleButton.checked
                icon.name: "chat/bold"
            }

            ChatIcon {
                id: italicButton

                visible: styleButton.checked
                icon.name: "chat/italic"
            }

            ChatIcon {
                id: strikeThroughButton

                visible: styleButton.checked
                icon.name: "chat/strikethrough"
            }

            ChatIcon {
                id: codeButton

                visible: styleButton.checked
                icon.name: "chat/code"
            }

            ChatIcon {
                id: quoteButton

                visible: styleButton.checked
                icon.name: "chat/quote"
            }
        }

        // keep space for the send button in the layout even
        // if not visible
        Item {
            Layout.preferredWidth: sendButton.width
            Layout.preferredHeight: sendButton.height

            StatusButton {
                id: sendButton

                icon.name: "chat/up"
                icon.color: Theme.palette.baseColor3


                size: StatusBaseButton.Size.Large

                focusPolicy: Qt.NoFocus
                isRoundIcon: true
                normalColor: Theme.palette.primaryColor1
                disabledColor: normalColor
                opacity: enabled ? 1 : 0.4
                hoverColor: Theme.palette.primaryColor1
            }
        }
    }
}
