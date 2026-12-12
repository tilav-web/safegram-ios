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
func safegramMaskHiddenChatNotification(_ content: UNMutableNotificationContent, userInfo: [AnyHashable: Any]) -> Bool {
    if let chatPeerId = safegramNotificationChatPeerId(userInfo),
       SafegramHiddenChatsManager.shared.isPeerHidden(chatPeerId) {
        let mgr = SafegramHiddenChatsManager.shared
        switch mgr.notificationMode {
        case .silent:
            content.title = ""
            content.body = ""
            content.sound = nil
            return true
        case .disguised:
            content.title = mgr.disguisedNotificationTitle
            content.body = mgr.disguisedNotificationBody
            content.sound = .default
            return true
        case .hiddenPreview:
            content.title = "Safegram"
            content.body = SafegramConfig.tr(uz: "Yangi xabar", ru: "Новое сообщение", en: "New message")
            content.sound = .default
            return true
        }
    }
    return false
}

/// The chat a notification belongs to, as `NotificationService` stores it in `userInfo["peerId"]` (`PeerId.toInt64()`).
func safegramNotificationChatPeerId(_ userInfo: [AnyHashable: Any]) -> Int64? {
    if let string = userInfo["peerId"] as? String {
        return Int64(string)
    }
    return userInfo["peerId"] as? Int64
}
