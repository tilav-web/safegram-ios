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
                if verdict.isHazardous && verdict.blockOpenOnIos && verdict.severity == "HIGH" {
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
        let accountId = accountPeerId.toInt64()
        for msgId in mappedIds {
            if SafegramHistoryManager.shared.isUserDeleted(accountId: accountId, peerId: msgId.peerId.toInt64(), messageId: msgId.id) {
                SafegramHistoryManager.shared.removeUserDeleted(accountId: accountId, peerId: msgId.peerId.toInt64(), messageId: msgId.id)
                if idSet.contains(msgId.id) {
                    idsToActuallyDelete.append(msgId.id)
                }
            } else {
                SafegramHistoryManager.shared.markMessageDeletedLocally(accountId: accountId, peerId: msgId.peerId.toInt64(), messageId: msgId.id)
                safegramRefreshPreservedMessage(msgId)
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
        let accountId = accountPeerId.toInt64()
        for msgId in ids {
            if SafegramHistoryManager.shared.isUserDeleted(accountId: accountId, peerId: msgId.peerId.toInt64(), messageId: msgId.id) {
                SafegramHistoryManager.shared.removeUserDeleted(accountId: accountId, peerId: msgId.peerId.toInt64(), messageId: msgId.id)
                filteredIds.append(msgId)
            } else {
                SafegramHistoryManager.shared.markMessageDeletedLocally(accountId: accountId, peerId: msgId.peerId.toInt64(), messageId: msgId.id)
                safegramRefreshPreservedMessage(msgId)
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

    /// Rewrites a kept message unchanged, so the open chat lays its bubble out again and shows the "deleted" marker
    /// next to its time (`ChatMessageDateAndStatusNode/Sources/SafegramDeletedMessageMarker.swift`). Only the local
    /// copy is touched; nothing is sent.
    private func safegramRefreshPreservedMessage(_ id: MessageId) {
        guard SafegramHistoryManager.shared.isMessagePreservedAfterDelete(accountId: accountPeerId.toInt64(), peerId: id.peerId.toInt64(), messageId: id.id), transaction.getMessage(id) != nil else {
            return
        }
        transaction.updateMessage(id, update: { currentMessage in
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
        })
    }
}
