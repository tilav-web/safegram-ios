import Foundation
import UIKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import UndoUI
import SafegramCore
import SafegramUI

// Safegram logic called from PeerInfoProfileItems.swift (`infoItems`). Moved out of the upstream file verbatim
// (see ios/SAFEGRAM_HOOKS.md).

/// The "ID" row Show Chat ID adds to a user's or channel's profile: the raw id with the photo's datacenter
/// (" • DCn") when known; a tap copies the raw id and says so with a "Copied" toast.
func safegramPeerIdInfoItem(id: AnyHashable, rawIdText: String, profileImageRepresentations: [TelegramMediaImageRepresentation], presentationData: PresentationData, interaction: PeerInfoInteraction) -> PeerInfoScreenLabeledValueItem {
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
            let text = SafegramConfig.tr(uz: "ID nusxalandi", ru: "ID скопирован", en: "ID copied", lang: presentationData.strings.baseLanguageCode)
            interaction.getController()?.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: text), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
        },
        longTapAction: nil,
        contextAction: nil,
        requestLayout: { animated in
            interaction.requestLayout(animated)
        }
    )
}

/// The "Stories" row of the Safegram service chat's (888000) profile: its stories of the last 30 days
/// (`presentSafegramStoryHistory`). Nil for every other user.
func safegramServiceStoriesInfoItem(id: AnyHashable, peerId: EnginePeer.Id, context: AccountContext) -> PeerInfoScreenDisclosureItem? {
    guard peerId == safegramServicePeerId else {
        return nil
    }
    return PeerInfoScreenDisclosureItem(
        id: id,
        text: SafegramConfig.tr(uz: "Hikoyalar", ru: "Истории", en: "Stories"),
        action: {
            presentSafegramStoryHistory(context: context)
        }
    )
}
