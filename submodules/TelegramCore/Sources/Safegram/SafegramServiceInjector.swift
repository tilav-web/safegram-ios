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
        safegramEnsureServicePeer(transaction: transaction, profile: profile)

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
            transaction.updatePeerChatListInclusion(
                safegramServicePeerId,
                inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil)
            )
        }
    }
}

/// Writes the service chat's user (888000), its bio, and removes its history hole: it has no server history, so a
/// hole would show a loading placeholder forever. Also used by the login alerts (SafegramLoginAlerts.swift), which may
/// post before any server message created the chat.
func safegramEnsureServicePeer(transaction: Transaction, profile: SafegramServiceProfile?) {
    do {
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
            username: nil,
            phone: displayPhone,
            photo: [],
            botInfo: nil,
            restrictionInfo: nil,
            flags: flags,
            emojiStatus: nil,
            usernames: [],
            storiesHidden: nil,
            nameColor: .preset(.green),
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

        let bioText = (profile?.bio?.isEmpty == false)
            ? profile!.bio!
            : SafegramConfig.tr(
                uz: "Safegram rasmiy xizmat va kiber-xavfsizlik xabarnomalari",
                ru: "Официальные уведомления и оповещения безопасности Safegram",
                en: "Official Safegram service and cybersecurity notifications"
            )
        transaction.updatePeerCachedData(peerIds: Set([safegramServicePeerId])) { _, current in
            let base = (current as? CachedUserData) ?? CachedUserData()
            return base.withUpdatedAbout(bioText).withUpdatedBusinessIntro(nil)
        }
        transaction.removeHole(
            peerId: safegramServicePeerId,
            threadId: nil,
            namespace: Namespaces.Message.Cloud,
            space: .everywhere,
            range: 1 ... (Int32.max - 1)
        )
    }
}

/// Builds a synthetic `EngineStorySubscriptions.Item` for Safegram's official Stories bubble
/// in the Chat List header so Safegram Stories appear alongside Telegram Stories on iOS.
public func makeSafegramStorySubscriptionItem(
    stories: [SafegramStoryItem],
    profile: SafegramServiceProfile? = nil
) -> EngineStorySubscriptions.Item {
    // Always "Safegram": a story's `channelTitle` is the Telegram channel the server took the post from
    // (`telegram-channel-bot.service.ts`: `post.chat.title`), not the author users should see.
    let displayName = "Safegram"

    let serviceUser = TelegramUser(
        id: safegramServicePeerId,
        accessHash: nil,
        firstName: displayName,
        lastName: nil,
        username: nil,
        phone: profile?.phone ?? "+42888",
        photo: [],
        botInfo: nil,
        restrictionInfo: nil,
        flags: [.isSupport, .isVerified],
        emojiStatus: nil,
        usernames: [],
        storiesHidden: nil,
        nameColor: .preset(.green),
        backgroundEmojiId: nil,
        profileColor: nil,
        profileBackgroundEmojiId: nil,
        subscriberCount: nil,
        verificationIconFileId: nil,
        linkedCommunityId: nil
    )

    let unseenCount = stories.filter { !SafegramConfig.shared.isStoryViewed(id: $0.id) }.count
    let hasUnseen = unseenCount > 0
    return EngineStorySubscriptions.Item(
        peer: EnginePeer(serviceUser),
        hasUnseen: hasUnseen,
        hasUnseenCloseFriends: false,
        hasLiveItems: false,
        hasPending: false,
        storyCount: stories.count,
        unseenCount: unseenCount,
        lastTimestamp: Int32(Date().timeIntervalSince1970)
    )
}

/// Result of `safegramFetchChannelStoryMedia`. MediaBox files may be encrypted, so a video is exported to a
/// plaintext temporary `.mp4` (`videoPath`; the caller must delete it) and an image is returned as bytes.
public struct SafegramChannelStoryMedia {
    public let videoPath: String?
    public let imageData: Data?

    public var isVideo: Bool {
        return self.videoPath != nil
    }
}

/// Resolves a Telegram channel post referenced by a Safegram Story (`channelUsername` + `telegramMessageId`)
/// and fetches its photo or video file into MediaBox.
public func safegramFetchChannelStoryMedia(
    account: Account,
    channelUsername: String,
    messageId: Int32
) -> Signal<SafegramChannelStoryMedia?, NoError> {
    let cleanUsername = channelUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "@", with: "")
    guard !cleanUsername.isEmpty, messageId > 0 else {
        return .single(nil)
    }

    let engine = TelegramEngine(account: account)
    return engine.peers.resolvePeerByName(name: cleanUsername, referrer: nil)
    |> mapToSignal { result -> Signal<PeerId?, NoError> in
        switch result {
        case .progress:
            return .complete()
        case let .result(peer):
            return .single(peer?.id)
        }
    }
    |> take(1)
    |> mapToSignal { peerId -> Signal<SafegramChannelStoryMedia?, NoError> in
        guard let peerId else {
            return .single(nil)
        }
        let targetMessageId = MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: messageId)
        return engine.messages.getMessagesLoadIfNecessary([targetMessageId], strategy: .cloud(skipLocal: false))
        |> `catch` { _ -> Signal<GetMessagesResult, NoError> in
            return .single(.result([]))
        }
        |> mapToSignal { res -> Signal<SafegramChannelStoryMedia?, NoError> in
            switch res {
            case .progress:
                return .complete()
            case let .result(messages):
                guard let msg = messages.first else {
                    return .single(nil)
                }
                for media in msg.media {
                    if let file = media as? TelegramMediaFile {
                        let isVideo = file.mimeType.hasPrefix("video/") || file.attributes.contains(where: { attr in
                            if case .Video = attr { return true }
                            return false
                        })
                        let ref = MediaResourceReference.media(
                            media: AnyMediaReference.message(message: MessageReference(msg), media: file),
                            resource: file.resource
                        )
                        return Signal<SafegramChannelStoryMedia?, NoError> { subscriber in
                            let fetchDisposable = fetchedMediaResource(
                                mediaBox: account.postbox.mediaBox,
                                userLocation: .peer(peerId),
                                userContentType: isVideo ? .video : .file,
                                reference: ref
                            ).start()
                            let dataDisposable = account.postbox.mediaBox.resourceData(
                                file.resource,
                                option: .complete(waitUntilFetchStatus: true)
                            ).start(next: { data in
                                if data.complete {
                                    if isVideo {
                                        let tempPath = NSTemporaryDirectory() + "sg_story_\(UUID().uuidString).mp4"
                                        if data.export(to: tempPath) {
                                            subscriber.putNext(SafegramChannelStoryMedia(videoPath: tempPath, imageData: nil))
                                        } else {
                                            subscriber.putNext(nil)
                                        }
                                    } else {
                                        subscriber.putNext(SafegramChannelStoryMedia(videoPath: nil, imageData: data.read()))
                                    }
                                    subscriber.putCompletion()
                                }
                            })
                            return ActionDisposable {
                                fetchDisposable.dispose()
                                dataDisposable.dispose()
                            }
                        }
                    } else if let image = media as? TelegramMediaImage,
                              let largest = largestImageRepresentation(image.representations) {
                        let ref = MediaResourceReference.media(
                            media: AnyMediaReference.message(message: MessageReference(msg), media: image),
                            resource: largest.resource
                        )
                        return Signal<SafegramChannelStoryMedia?, NoError> { subscriber in
                            let fetchDisposable = fetchedMediaResource(
                                mediaBox: account.postbox.mediaBox,
                                userLocation: .peer(peerId),
                                userContentType: .image,
                                reference: ref
                            ).start()
                            let dataDisposable = account.postbox.mediaBox.resourceData(
                                largest.resource,
                                option: .complete(waitUntilFetchStatus: true)
                            ).start(next: { data in
                                if data.complete {
                                    subscriber.putNext(SafegramChannelStoryMedia(videoPath: nil, imageData: data.read()))
                                    subscriber.putCompletion()
                                }
                            })
                            return ActionDisposable {
                                fetchDisposable.dispose()
                                dataDisposable.dispose()
                            }
                        }
                    }
                }
                return .single(nil)
            }
        }
        |> take(1)
    }
}
