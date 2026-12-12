import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

// Safegram message actions started from the UI (Ghost Mode's "Mark as read now", Anti-Delete cleanup). Safegram-owned:
// no upstream file calls into this one (see ios/SAFEGRAM_HOOKS.md).

public extension TelegramEngine.Messages {
    /// Ghost Mode's "Mark as read now": reads the chat up to its newest message once. While Hide Read is on, the read
    /// is let through once (`SafegramConfig.markPeerForceReadOnce`, consumed by the Hide Read hook in
    /// `_internal_applyMaxReadIndexInteractively`), exactly as sending a reply does with "Mark read on reply"
    /// (EnqueueMessage.swift). Gives false when the chat has no message to read.
    func safegramForceReadPeer(peerId: EnginePeer.Id) -> Signal<Bool, NoError> {
        let stateManager: AccountStateManager = self.account.stateManager
        return self.account.postbox.transaction { transaction -> Bool in
            guard let topIndex = transaction.getTopPeerMessageIndex(peerId: peerId) else {
                return false
            }
            if SafegramConfig.shared.isHideRead {
                SafegramConfig.shared.markPeerForceReadOnce(peerId.toInt64())
            }
            _internal_applyMaxReadIndexInteractively(transaction: transaction, stateManager: stateManager, index: topIndex)
            return true
        }
    }

    /// Anti-Delete cleanup for messages someone else deleted and this device kept (`SafegramHistoryManager`).
    /// With `deleteLocally`, removes them from this device only, as the state replay would have without Anti-Delete
    /// (they are already gone on the server; nothing is sent). Without it, rewrites them unchanged so their bubbles drop
    /// the "deleted" marker once it is forgotten. Gives the number of stored messages found.
    func safegramApplyPreservedMessagesCleanup(messages: [SafegramPreservedMessageRef], deleteLocally: Bool) -> Signal<Int, NoError> {
        let mediaBox = self.account.postbox.mediaBox
        return self.account.postbox.transaction { transaction -> Int in
            var ids: [MessageId] = []
            for item in messages {
                let id = MessageId(peerId: PeerId(item.peerId), namespace: Namespaces.Message.Cloud, id: item.messageId)
                if transaction.getMessage(id) != nil {
                    ids.append(id)
                }
            }
            if ids.isEmpty {
                return 0
            }
            if deleteLocally {
                _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: ids)
            } else {
                for id in ids {
                    transaction.updateMessage(id, update: { currentMessage in
                        let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                        return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
                    })
                }
            }
            return ids.count
        }
    }
}
