import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

// The Safegram service chat (888000): its "Delete this chat" action and the story ring on its avatar.
// Called from one-line hooks in upstream files (see ios/SAFEGRAM_HOOKS.md).

/// Android's "Delete this chat" for the service chat (ChatActivity's bottom overlay → `deleteDialog`): removes every
/// message locally and takes the chat out of the chat list. Nothing goes to Telegram's server (888000 has no access
/// hash). Server messages already shown are not injected again: their ids stay in `SafegramSyncService`'s
/// processed / seen-broadcast sets and pending messages are acked on receipt, as on Android. A new message brings the
/// chat back (`safegramInjectServiceMessages` includes it in the list again).
public func safegramDeleteServiceChat(account: Account) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> Void in
        transaction.clearHistory(safegramServicePeerId, threadId: nil, minTimestamp: nil, maxTimestamp: nil, namespaces: .all, forEachMedia: nil)
        transaction.updatePeerChatListInclusion(safegramServicePeerId, inclusion: .notIncluded)
    }
}

/// The inexact top story id written for 888000. Postbox derives a peer's story stats (and so the ring on its avatar
/// in the chat list, the chat title and the profile) from its top story id and its max seen id: unseen while the top
/// id is above the max seen id. Safegram stories have string ids, so the ring uses two fixed values.
private let safegramServiceStoryRingTopId: Int32 = 2

/// Writes the 888000 story ring from Safegram's active stories: none → no ring; any not viewed → coloured ring; all
/// viewed → grey ring. 888000 has no access hash, so Telegram's story sync never overwrites these values.
public func safegramUpdateServiceStoryRing(account: Account) -> Signal<Void, NoError> {
    let activeStories = SafegramSyncService.shared.getUnexpiredActiveStories()
    let hasUnseen = SafegramConfig.shared.hasUnseenStories(activeStories)
    return account.postbox.transaction { transaction -> Void in
        let peerId = safegramServicePeerId
        let currentStats = transaction.getPeerStoryStats(peerId: peerId)
        if activeStories.isEmpty {
            if currentStats != nil {
                transaction.clearStoryItemsInexactMaxId(peerId: peerId)
            }
            return
        }
        if currentStats == nil {
            transaction.setStoryItemsInexactMaxId(peerId: peerId, id: safegramServiceStoryRingTopId, hasLiveItems: false)
        }
        let maxSeenId: Int32 = hasUnseen ? (safegramServiceStoryRingTopId - 1) : safegramServiceStoryRingTopId
        if transaction.getPeerStoryState(peerId: peerId)?.maxSeenId != maxSeenId {
            transaction.setPeerStoryState(peerId: peerId, state: Stories.PeerState(maxReadId: maxSeenId).postboxRepresentation)
        }
    }
}

private final class SafegramServiceStoryRingSync {
    static let shared = SafegramServiceStoryRingSync()

    private let lock = NSLock()
    private var observers: [AccountRecordId: NSObjectProtocol] = [:]

    func start(account: Account) {
        self.lock.lock()
        let isStarted = self.observers[account.id] != nil
        if !isStarted {
            self.observers[account.id] = NotificationCenter.default.addObserver(forName: .safegramStoriesUpdated, object: nil, queue: nil, using: { [weak account] _ in
                guard let account = account else {
                    return
                }
                let _ = safegramUpdateServiceStoryRing(account: account).start()
            })
        }
        self.lock.unlock()
        let _ = safegramUpdateServiceStoryRing(account: account).start()
    }
}

/// Keeps the 888000 story ring of `account` in step with Safegram's stories (`.safegramStoriesUpdated`: every story
/// sync, and the story viewer closing). Idempotent; called by the root chat list screens.
public func safegramStartServiceStoryRingSync(account: Account) {
    SafegramServiceStoryRingSync.shared.start(account: account)
}
