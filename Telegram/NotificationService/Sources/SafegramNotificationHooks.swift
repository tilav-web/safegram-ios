import Foundation
import UserNotifications
import SafegramCore

// Safegram logic called from NotificationService.swift (`NotificationContent.generate()`). Moved out of the upstream
// file verbatim (see ios/SAFEGRAM_HOOKS.md).

/// Masks a notification from a chat hidden in the Safegram Vault (silent, disguised or "New message", per the vault's
/// notification mode). true: `content` was masked and is the final content.
func safegramMaskHiddenChatNotification(_ content: UNMutableNotificationContent, senderPeerId: Int64?) -> Bool {
    if let senderPeerId = senderPeerId,
       SafegramHiddenChatsManager.shared.isPeerHidden(senderPeerId) {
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
