import QtQuick
import QtQuick.Layouts

import shared.controls

import StatusQ.Core
import StatusQ.Core.Theme
import StatusQ.Components
import StatusQ.Controls.Validators
import StatusQ.Popups.Dialog

import AppLayouts.Wallet.services.dapps

import utils

StatusDialog {
    id: root

    // Property used in to simulate permission statuses
    property alias cameraPermissionDenied: qrCodeScanner.cameraPermissionDenied

    width: 360
    height: 500
    fillHeightOnBottomSheet: true
    leftPadding: Theme.smallPadding
    rightPadding: Theme.smallPadding
    topPadding: 0
    bottomPadding: Theme.bigPadding

    title: qsTr("QR Scanner")
    showHeaderDivider: false

    signal tagFound(int tagType, string tag)

    enum TagType {
        Link,
        Address,
        WCUri
    }

    QtObject {
        id: d

        property string validTag: ""
        property int validTagType
    }

    contentItem: QRCodeScanner {
        id: qrCodeScanner

        Timer {
            interval: 300
            running: !!d.validTag
            repeat: false
            onTriggered: {
                root.tagFound(d.validTagType, d.validTag)
                root.close()
            }
        }

        validators: [
            StatusValidator {
                name: "isValidQR"
                errorMessage: qsTr("We cannot read that QR code.")
                validate: function (tag) {
                    // We accept URLs, addresses and WalletConnect URIs
                    if (Utils.isURL(tag)) {
                        d.validTagType = QRCodeScannerDialog.TagType.Link
                        return true
                    }
                    if (Utils.isValidAddress(tag)) {
                        d.validTagType = QRCodeScannerDialog.TagType.Address
                        return true
                    }
                    if (DAppsHelpers.validURI(tag)) {
                        d.validTagType = QRCodeScannerDialog.TagType.WCUri
                        return true
                    }
                    return false
                }
            }
        ]
        onValidTagFound: tag => {
            d.validTag = tag
        }
    }

    footer: null
}
