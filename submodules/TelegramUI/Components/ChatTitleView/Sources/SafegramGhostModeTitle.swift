import Foundation
import UIKit
import ChatTitleActivityNode
import SafegramCore

// Safegram: Ghost Mode's indicator in a chat's title. While Ghost Mode is on, the subtitle of a chat with a peer
// ("last seen …", "5 members") starts with a ghost, so it is clear that reading here sends no read receipts.
// Typing and other activities, and every title with Ghost Mode off, are unchanged. Hook: one line in
// `ChatTitleView.updateStatus` (see ios/SAFEGRAM_HOOKS.md).

func safegramGhostModeTitleState(_ state: ChatTitleActivityNodeState, titleContent: ChatTitleContent?) -> ChatTitleActivityNodeState {
    guard SafegramConfig.shared.isGhostModeActive, let titleContent = titleContent, case .peer = titleContent else {
        return state
    }
    guard case let .info(text, type) = state, text.length != 0 else {
        return state
    }
    let updated = NSMutableAttributedString(string: "\u{1F47B} ", attributes: text.attributes(at: 0, effectiveRange: nil))
    updated.append(text)
    return .info(updated, type)
}
