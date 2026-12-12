import Foundation
import UserNotifications
import SafegramCore

// Safegram logic called from NotificationService.swift (`NotificationContent.generate()`). Moved out of the upstream
// file verbatim (see ios/SAFEGRAM_HOOKS.md).

/// Masks a notification from a chat hidden in the Safegram Vault (silent, disguised or "New message", per the vault's
/// notification mode). true: `content` was masked and is the final content.
///
/// The chat is the one in `userInfo["peerId"]` (the chat the notification opens), not the message's sender: the
/// sender is only known when names show on the lock screen, and in a group it is the author, not the hidden chat.
/// The decision is `SafegramHiddenChatsManager.notificationMask` (SafegramCore, unit-tested).
func safegramMaskHiddenChatNotification(_ content: UNMutableNotificationContent, userInfo: [AnyHashable: Any]) -> Bool {
    let chatPeerId = SafegramHiddenChatsManager.notificationChatPeerId(userInfo)
    guard let mask = SafegramHiddenChatsManager.shared.notificationMask(chatPeerId: chatPeerId) else {
        return false
    }
    content.title = mask.title
    content.body = mask.body
    content.sound = mask.playsSound ? .default : nil
    return true
}
