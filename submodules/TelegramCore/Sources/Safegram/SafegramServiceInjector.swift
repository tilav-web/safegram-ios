import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

public let safegramServicePeerId = PeerId(
    namespace: Namespaces.Peer.CloudUser,
    id: PeerId.Id._internalFromInt64Value(888000)
)

/// Ensures the synthetic Safegram official service chat (`888000`) exists in Postbox
/// and injects any pending Safegram direct messages or broadcasts as local incoming messages.
public func safegramInjectServiceMessages(
    account: Account,
    profile: SafegramServiceProfile?,
    messages: [SafegramDirectMessage]
) -> Signal<Void, NoError> {
    guard !messages.isEmpty || profile != nil else {
        return .complete()
    }
    return account.postbox.transaction { transaction -> Void in
        let displayName = (profile?.name.isEmpty == false) ? profile!.name : "Safegram"
        let displayPhone = (profile?.phone?.isEmpty == false) ? profile!.phone : "+42888"
        var flags: UserInfoFlags = [.isSupport]
        if profile?.verified != false {
            flags.insert(.isVerified)
        }

        let serviceUser = TelegramUser(
            id: safegramServicePeerId,
            accessHash: nil,
            firstName: displayName,
            lastName: nil,
            username: "safegram_service",
            phone: displayPhone,
            photo: [],
            botInfo: nil,
            restrictionInfo: nil,
            flags: flags,
            emojiStatus: nil,
            usernames: [],
            storiesHidden: nil,
            nameColor: nil,
            backgroundEmojiId: nil,
            profileColor: nil,
            profileBackgroundEmojiId: nil,
            subscriberCount: nil,
            verificationIconFileId: nil,
            linkedCommunityId: nil
        )

        updatePeersCustom(transaction: transaction, peers: [serviceUser], update: { _, updated in
            return updated
        })

        guard !messages.isEmpty else {
            return
        }

        let nowTimestamp = Int32(Date().timeIntervalSince1970)
        var storeMessages: [StoreMessage] = []
        let isoFormatter = ISO8601DateFormatter()

        for (index, item) in messages.enumerated() {
            var bodyLines: [String] = []
            if let title = item.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let prefix = (item.isEmergency == true) ? "🚨 " : "🛡 "
                bodyLines.append("\(prefix)\(title)")
            }
            if !item.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                bodyLines.append(item.message)
            }
            if let mediaUrl = item.mediaUrl, !mediaUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                bodyLines.append(mediaUrl)
            }
            let fullText = bodyLines.joined(separator: "\n\n")
            guard !fullText.isEmpty else { continue }

            let timestamp: Int32
            if let createdAt = item.createdAt, let parsed = isoFormatter.date(from: createdAt) {
                timestamp = Int32(parsed.timeIntervalSince1970)
            } else {
                timestamp = nowTimestamp + Int32(index)
            }

            // Deterministic positive Int64 hash for globallyUniqueId deduplication
            var hash: UInt64 = 1469598103934665603
            for byte in item.id.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 1099511628211
            }
            let globallyUniqueId = Int64(bitPattern: hash & 0x7FFF_FFFF_FFFF_FFFF)

            let storeMessage = StoreMessage(
                peerId: safegramServicePeerId,
                namespace: Namespaces.Message.Local,
                customStableId: nil,
                globallyUniqueId: globallyUniqueId,
                groupingKey: nil,
                threadId: nil,
                timestamp: timestamp,
                flags: [.Incoming],
                tags: [],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: safegramServicePeerId,
                text: fullText,
                attributes: [],
                media: []
            )
            storeMessages.append(storeMessage)
        }

        if !storeMessages.isEmpty {
            let _ = transaction.addMessages(storeMessages, location: .UpperHistoryBlock)
        }
    }
}
