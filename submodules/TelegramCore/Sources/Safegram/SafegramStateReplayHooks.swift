import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

// Safegram logic called from the state replay (`State/Sync/StateReplay+Messages.swift`).
// Moved out of the upstream file verbatim so an upstream rebase only has to keep the one-line calls
// (see ios/SAFEGRAM_HOOKS.md). Runs synchronously inside the replay's transaction, as before.
extension ReplayContext {
    /// Incoming threat shield for one added message (`applyAddMessages`): replaces a message carrying a dangerous
    /// file with a sanitized local copy (file dropped, text replaced by the warning) and posts the in-app alert.
    /// Only the local store is changed: nothing is deleted on the server or for the other side, and nothing is
    /// reported off the device.
    func safegramApplyIncomingThreatShield(_ message: inout StoreMessage) {
        let msg = message
        guard msg.flags.contains(.Incoming) && msg.id.peerId != accountPeerId else {
            return
        }
        var detectedVerdict: SafegramFileVerdict?
        for media in msg.media {
            if let file = media as? TelegramMediaFile {
                let verdict = SafegramFileShield.shared.inspectFile(fileName: file.fileName, mimeType: file.mimeType)
                if SafegramFileShield.removesIncomingFile(verdict) {
                    detectedVerdict = verdict
                    break
                }
            }
        }
        guard let verdict = detectedVerdict else {
            return
        }
        let safeMedia = msg.media.filter { !($0 is TelegramMediaFile) }
        let sanitizedText = "🛡️ [Safegram] \(verdict.localizedWarning)"
        switch msg.id {
        case let .Id(realId):
            message = StoreMessage(
                id: realId,
                customStableId: msg.customStableId,
                globallyUniqueId: msg.globallyUniqueId,
                groupingKey: msg.groupingKey,
                threadId: msg.threadId,
                timestamp: msg.timestamp,
                flags: msg.flags,
                tags: msg.tags,
                globalTags: msg.globalTags,
                localTags: msg.localTags,
                forwardInfo: msg.forwardInfo,
                authorId: msg.authorId,
                text: sanitizedText,
                attributes: msg.attributes,
                media: safeMedia
            )
        case let .Partial(partialPeerId, partialNamespace):
            message = StoreMessage(
                peerId: partialPeerId,
                namespace: partialNamespace,
                customStableId: msg.customStableId,
                globallyUniqueId: msg.globallyUniqueId,
                groupingKey: msg.groupingKey,
                threadId: msg.threadId,
                timestamp: msg.timestamp,
                flags: msg.flags,
                tags: msg.tags,
                globalTags: msg.globalTags,
                localTags: msg.localTags,
                forwardInfo: msg.forwardInfo,
                authorId: msg.authorId,
                text: sanitizedText,
                attributes: msg.attributes,
                media: safeMedia
            )
        }
        let info: [String: Any] = [
            "title": "🛡️ Safegram",
            "warning": verdict.localizedWarning
        ]
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramThreatAlertTriggered, object: nil, userInfo: info)
        }
    }

    /// Anti-Delete for `applyDeleteMessagesWithGlobalIds`, called only while `SafegramConfig.shared.isAntiDeleteEnabled`:
    /// preserves remotely deleted messages unless the local user deleted them.
    func safegramApplyAntiDeleteMessagesWithGlobalIds(_ ids: [Int32]) {
        let mappedIds = transaction.messageIdsForGlobalIds(ids)
        var idsToActuallyDelete: [Int32] = []
        let idSet = Set(ids)
        for msgId in mappedIds {
            if safegramCarryOutAntiDelete(transaction: transaction, accountPeerId: accountPeerId, id: msgId, source: .deleteUpdate), idSet.contains(msgId.id) {
                idsToActuallyDelete.append(msgId.id)
            }
        }
        if idsToActuallyDelete.isEmpty {
            return
        }
        var resourceIds: [MediaResourceId] = []
        transaction.deleteMessagesWithGlobalIds(idsToActuallyDelete, forEachMedia: { media in
            addMessageMediaResourceIdsToRemove(media: media, resourceIds: &resourceIds)
        })
        if !resourceIds.isEmpty {
            let _ = mediaBox.removeCachedResources(Array(Set(resourceIds)), force: true).start()
        }
        deletedMessageIds.append(contentsOf: idsToActuallyDelete.map { .global($0) })
    }

    /// Anti-Delete for `applyDeleteMessages`, called only while `SafegramConfig.shared.isAntiDeleteEnabled`.
    func safegramApplyAntiDeleteMessages(_ ids: [MessageId]) {
        var filteredIds: [MessageId] = []
        for msgId in ids {
            if safegramCarryOutAntiDelete(transaction: transaction, accountPeerId: accountPeerId, id: msgId, source: .deleteUpdate) {
                filteredIds.append(msgId)
            }
        }
        if filteredIds.isEmpty {
            return
        }
        _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: filteredIds, manualAddMessageThreadStatsDifference: { id, add, remove in
            self.addMessageThreadStatsDifference(threadKey: id, remove: remove, addedMessagePeer: nil, addedMessageId: nil, isOutgoing: false)
        })
        deletedMessageIds.append(contentsOf: filteredIds.map { .messageId($0) })
    }
}

/// Decides one deletion with `SafegramAntiDelete.action` (SafegramCore, unit-tested) and carries it out: forgets the
/// user's own deletion, marks the message kept, rewrites the stored copy so an open chat shows the "deleted" marker
/// next to its time (`ChatMessageDateAndStatusNode/Sources/SafegramDeletedMessageMarker.swift`). Only the local copy
/// is touched; nothing is sent. true: the caller deletes the message.
func safegramCarryOutAntiDelete(transaction: Transaction, accountPeerId: PeerId, id: MessageId, source: SafegramAntiDelete.Source) -> Bool {
    let history = SafegramHistoryManager.shared
    let accountId = accountPeerId.toInt64()
    let peerId = id.peerId.toInt64()
    // Self-destructing media is never kept: a deletion of it always goes through.
    if let message = transaction.getMessage(id), message.hasMediaViewTimer {
        history.removeUserDeleted(accountId: accountId, peerId: peerId, messageId: id.id)
        return true
    }
    let facts = SafegramAntiDelete.Facts(
        isCloudMessage: id.namespace == Namespaces.Message.Cloud,
        isSecretChat: id.peerId.namespace == Namespaces.Peer.SecretChat,
        isStored: transaction.getMessage(id) != nil,
        isUserDeleted: history.isUserDeleted(accountId: accountId, peerId: peerId, messageId: id.id),
        wasKept: history.isMessagePreservedAfterDelete(accountId: accountId, peerId: peerId, messageId: id.id),
        isChannel: id.peerId.namespace == Namespaces.Peer.CloudChannel
    )
    switch SafegramAntiDelete.action(enabled: SafegramConfig.shared.isAntiDeleteEnabled, facts: facts, source: source) {
    case let .delete(forgetUserDeletion):
        if forgetUserDeletion {
            history.removeUserDeleted(accountId: accountId, peerId: peerId, messageId: id.id)
        }
        return true
    case let .keep(mark, rewrite, stampChannelPts):
        if mark {
            history.markMessageDeletedLocally(accountId: accountId, peerId: peerId, messageId: id.id)
        }
        if rewrite {
            safegramRewritePreservedMessage(transaction: transaction, accountPeerId: accountPeerId, id: id, stampChannelPts: stampChannelPts)
        }
        return false
    }
}

/// Rewrites a kept message (text, edit attribute, media and every other attribute as they are), so an open chat lays
/// its bubble out again and shows the "deleted" marker. With `stampChannelPts`, a channel message is also stamped with
/// its channel's current pts (`ChannelMessageStateVersionAttribute`), so the history validation does not ask about it
/// again on every open (it would find it gone each time). Only the local copy is touched; nothing is sent.
func safegramRewritePreservedMessage(transaction: Transaction, accountPeerId: PeerId, id: MessageId, stampChannelPts: Bool) {
    guard SafegramHistoryManager.shared.isMessagePreservedAfterDelete(accountId: accountPeerId.toInt64(), peerId: id.peerId.toInt64(), messageId: id.id), transaction.getMessage(id) != nil else {
        return
    }
    var channelPts: Int32?
    if stampChannelPts, id.peerId.namespace == Namespaces.Peer.CloudChannel, let channelState = transaction.getPeerChatState(id.peerId) as? ChannelState {
        channelPts = channelState.pts
    }
    transaction.updateMessage(id, update: { currentMessage in
        let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
        var attributes = currentMessage.attributes
        if let channelPts = channelPts {
            attributes.removeAll(where: { $0 is ChannelMessageStateVersionAttribute })
            attributes.append(ChannelMessageStateVersionAttribute(pts: channelPts))
        }
        return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
    })
}

/// Anti-Delete for the deletions that do not come as a delete update through the replay (`safegramApplyAntiDelete…`
/// above covers those): the notification service extension's `MESSAGE_DELETED` push, a history fill's confirmation
/// and the account reset's ghost tail (`deleteStoredMessagesAsReceivedDeletion`), and a channel's history validation.
/// Each of them used to delete a message someone else deleted outright, so it vanished instead of staying with the 🗑
/// marker (and a kept one was deleted again later). Gives the ids still to delete: those of a disabled Anti-Delete,
/// the user's own deletions made on this device, and ids that are not stored Cloud messages. Every other one is kept
/// and marked (`SafegramHistoryManager.markMessageDeletedLocally`); its text, edit attribute and edit history stay.
public func safegramAntiDeleteFilterReceivedDeletion(transaction: Transaction, ids: [MessageId]) -> [MessageId] {
    if ids.isEmpty || !SafegramConfig.shared.isAntiDeleteEnabled {
        return ids
    }
    guard let accountPeerId = (transaction.getState() as? AuthorizedAccountState)?.peerId else {
        return ids
    }
    // The server's echo of the user's own deletion still comes as an update, which forgets the mark.
    return ids.filter { id in
        return safegramCarryOutAntiDelete(transaction: transaction, accountPeerId: accountPeerId, id: id, source: .receivedDeletion)
    }
}

/// The ids of `ids` that are not messages Anti-Delete kept: a history fill's confirmation reopens the hole over a
/// candidate the server answered as gone that is still stored (`historyFillStore`, Holes.swift), and a kept message
/// would otherwise be asked about by every fill again.
func safegramIdsWithoutPreservedMessages(transaction: Transaction, ids: Set<MessageId>) -> Set<MessageId> {
    if ids.isEmpty {
        return ids
    }
    guard let accountPeerId = (transaction.getState() as? AuthorizedAccountState)?.peerId else {
        return ids
    }
    let accountId = accountPeerId.toInt64()
    return ids.filter { id in
        return !SafegramHistoryManager.shared.isMessagePreservedAfterDelete(accountId: accountId, peerId: id.peerId.toInt64(), messageId: id.id)
    }
}
