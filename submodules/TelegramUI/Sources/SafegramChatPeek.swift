import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore
import AccountContext
import ChatMessageItemView
import ChatMessageInteractiveFileNode
import ChatMessageInteractiveMediaNode
import ChatMessageInteractiveInstantVideoNode

// Safegram: media in the chat peek (press and hold a chat in a list). Upstream's peek takes every touch for scrolling
// and a tap opens the chat; here a tap on a voice message, its transcription button, a video message, music, a photo,
// a video or a file works in place. The peek never reads the chat (`canReadHistory` is false), as in upstream.
// Playing a voice or video message still tells its sender it was played: nothing is held back here.
// See ios/SAFEGRAM_HOOKS.md.

extension ChatControllerImpl {
    /// The chat is shown as a peek, not as the options preview of a forward, reply or link (also `.previewing`).
    var safegramIsChatPeek: Bool {
        guard case .standard(.previewing) = self.presentationInterfaceState.mode else {
            return false
        }
        if let subject = self.subject, case .messageOptions = subject {
            return false
        }
        return true
    }

    /// A file opens in a screen of the navigation stack, below the peek: the peek closes once it is opened.
    func safegramClosePeekAfterOpening(message: EngineRawMessage) {
        guard self.safegramIsChatPeek, message.media.contains(where: { media in
            if let file = media as? TelegramMediaFile {
                return safegramIsPeekDocument(file)
            }
            return false
        }) else {
            return
        }
        let _ = self.dismissPreviewing?(false)
    }
}

private func safegramIsPeekDocument(_ file: TelegramMediaFile) -> Bool {
    return !file.isVoice && !file.isMusic && !file.isInstantVideo && !file.isVideo && !file.isAnimated
}

/// Whether the message's media may be opened from the peek. View-once and timed media open only inside the chat, and
/// so does everything that leads to another screen (stories, link previews, paid media, ads).
private func safegramCanOpenInPeek(message: EngineRawMessage, canCloseThePeek: Bool) -> Bool {
    if message.containsSecretMedia || message.minAutoremoveOrClearTimeout == viewOnceTimeout {
        return false
    }
    if message.attributes.contains(where: { $0 is AdMessageAttribute }) {
        return false
    }
    var hasMedia = false
    for media in message.media {
        if media is TelegramMediaImage {
            hasMedia = true
        } else if let file = media as? TelegramMediaFile {
            if safegramIsPeekDocument(file) && !canCloseThePeek {
                return false
            }
            hasMedia = true
        } else {
            return false
        }
    }
    return hasMedia
}

/// The view that takes a touch at `point` (in `historyView`'s coordinates) when it is on media the peek can open.
func safegramPeekMediaHitTest(controller: ChatControllerImpl?, historyView: UIView, point: CGPoint, event: UIEvent?) -> UIView? {
    guard let controller, controller.safegramIsChatPeek, let result = historyView.hitTest(point, with: event) else {
        return nil
    }
    var isOnMedia = false
    var current: UIView? = result
    while let view = current, view !== historyView {
        if let node = view.asyncdisplaykit_node {
            if node is ChatMessageInteractiveFileNode || node is ChatMessageInteractiveMediaNode || node is ChatMessageInteractiveInstantVideoNode {
                isOnMedia = true
            } else if let itemNode = node as? ChatMessageItemView {
                guard isOnMedia, let item = itemNode.item else {
                    return nil
                }
                let canCloseThePeek = controller.dismissPreviewing != nil
                for (message, _) in item.content {
                    if !safegramCanOpenInPeek(message: message, canCloseThePeek: canCloseThePeek) {
                        return nil
                    }
                }
                return result
            }
        }
        current = view.superview
    }
    return nil
}
