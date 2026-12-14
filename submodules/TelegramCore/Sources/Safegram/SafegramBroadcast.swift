import Foundation
import Postbox
import SwiftSignalKit

// Safegram: send one message to every private chat, for an account that was stolen: its owner, back in, warns
// everybody they talk to ("don't open the file I sent"), also when the thief's session cannot be terminated yet.
// The chats are the private chats with people in the chat list (archive included) that hold messages: no bots,
// deleted accounts, service chats (777000, 888000), Saved Messages or users who charge Stars for messages. Each one is
// sent as a copy (no "forwarded from") and only after the previous one has left, so that Telegram's flood limit (three
// failures in a row) stops the run instead of piling up failed messages. The run itself is TelegramUI's SafegramBroadcastUI.swift. Same as Android's SafegramBroadcast.

private let safegramTelegramServicePeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000))

/// The private chats a message to everybody goes to, most recent first.
public func safegramBroadcastTargets(account: Account) -> Signal<[EnginePeer.Id], NoError> {
    let accountPeerId = account.peerId
    return account.postbox.transaction { transaction -> [EnginePeer.Id] in
        var result: [(PeerId, MessageIndex)] = []
        for peerId in transaction.chatListGetAllPeerIds() {
            guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != accountPeerId, peerId != safegramTelegramServicePeerId, peerId != safegramServicePeerId else {
                continue
            }
            guard let user = transaction.getPeer(peerId) as? TelegramUser, user.botInfo == nil, !user.flags.contains(.isSupport), !user.isDeleted else {
                continue
            }
            // A user who charges Stars for messages would refuse it.
            if let cached = transaction.getPeerCachedData(peerId: peerId) as? CachedUserData, let stars = cached.sendPaidMessageStars, stars > .zero {
                continue
            }
            // Only a chat where something was said.
            guard let index = transaction.getTopPeerMessageIndex(peerId: peerId) else {
                continue
            }
            result.append((peerId, index))
        }
        return result.sorted(by: { $0.1 > $1.1 }).map(\.0)
    }
}

public enum SafegramBroadcastSendResult {
    case sent
    /// Telegram refused it: this chat's privacy, or its flood limit when several fail in a row.
    case failed
}

/// Sends a copy of the messages to one chat and completes once they have left (or failed). Waits at most a minute: a
/// message still pending then counts as sent, since it will go when the connection is back.
public func safegramBroadcastSend(account: Account, messageIds: [EngineMessage.Id], to peerId: EnginePeer.Id) -> Signal<SafegramBroadcastSendResult, NoError> {
    let messages: [EnqueueMessage] = messageIds.map { id in
        return .forward(source: id, threadId: nil, grouping: .auto, attributes: [ForwardOptionsMessageAttribute(hideNames: true, hideCaptions: false)], correlationId: nil)
    }
    return enqueueMessages(account: account, peerId: peerId, messages: messages)
    |> take(1)
    |> mapToSignal { ids -> Signal<SafegramBroadcastSendResult, NoError> in
        let pending = Set(ids.compactMap { $0 })
        if pending.isEmpty {
            return .single(.failed)
        }
        return account.postbox.combinedView(keys: [.messages(pending)])
        |> map { views -> SafegramBroadcastSendResult? in
            let stored = (views.views[.messages(pending)] as? MessagesView)?.messages ?? [:]
            if stored.values.contains(where: { $0.flags.contains(.Failed) }) {
                return .failed
            }
            // A sent message is stored again under its cloud id: the pending one is gone or no longer unsent.
            if stored.values.allSatisfy({ !$0.flags.contains(.Unsent) }) {
                return .sent
            }
            return nil
        }
        |> filter { $0 != nil }
        |> map { $0! }
        |> take(1)
        |> timeout(60.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(.sent))
    }
}
