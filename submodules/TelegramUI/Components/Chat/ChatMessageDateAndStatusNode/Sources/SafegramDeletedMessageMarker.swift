import Foundation
import TelegramCore
import AccountContext
import SafegramCore

// Safegram: Anti-Delete's marker. A message someone else deleted and this device kept (`SafegramHistoryManager`) shows
// a trash sign before its time, as Safegram Android does (ChatMessageCell, `msg_delete` span). Every other message's
// time text is returned unchanged, so its layout does not change. Hook: the last line of
// `stringForMessageTimestampStatus` (see ios/SAFEGRAM_HOOKS.md).

/// `dateText` with the marker in front when the message was kept after being deleted by someone else.
func safegramDeletedMessageMarkerDateText(context: AccountContext, message: EngineMessage, dateText: String) -> String {
    guard message.id.namespace == Namespaces.Message.Cloud else {
        return dateText
    }
    if SafegramHistoryManager.shared.isMessagePreservedAfterDelete(accountId: context.account.peerId.toInt64(), peerId: message.id.peerId.toInt64(), messageId: message.id.id) {
        return "\u{1F5D1} " + dateText
    }
    return dateText
}
