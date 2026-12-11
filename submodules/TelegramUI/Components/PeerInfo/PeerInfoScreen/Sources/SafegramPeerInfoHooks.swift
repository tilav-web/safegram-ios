import Foundation
import UIKit
import TelegramCore

// Safegram logic called from PeerInfoProfileItems.swift (`infoItems`). Moved out of the upstream file verbatim
// (see ios/SAFEGRAM_HOOKS.md).

/// The "ID" row Show Chat ID adds to a user's or channel's profile: the raw id with the photo's datacenter
/// (" • DCn") when known; a tap copies the raw id.
func safegramPeerIdInfoItem(id: AnyHashable, rawIdText: String, profileImageRepresentations: [TelegramMediaImageRepresentation], interaction: PeerInfoInteraction) -> PeerInfoScreenLabeledValueItem {
    let dcSuffix: String
    if let rep = profileImageRepresentations.first, let res = rep.resource as? CloudPeerPhotoSizeMediaResource {
        dcSuffix = " • DC\(res.datacenterId)"
    } else {
        dcSuffix = ""
    }
    return PeerInfoScreenLabeledValueItem(
        id: id,
        label: "ID",
        text: "\(rawIdText)\(dcSuffix)",
        textColor: .primary,
        action: { _, _ in
            UIPasteboard.general.string = rawIdText
        },
        longTapAction: nil,
        contextAction: nil,
        requestLayout: { animated in
            interaction.requestLayout(animated)
        }
    )
}
