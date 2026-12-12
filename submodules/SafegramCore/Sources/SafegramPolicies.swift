import Foundation

// Safegram decisions that the app's hooks make, written as pure functions so SafegramCoreTests can check them. The
// hooks gather the facts (Postbox, UserNotifications) and carry out what these return.

// MARK: - Anti-Delete

public enum SafegramAntiDelete {
    /// What a hook knows about one message someone deleted.
    public struct Facts: Equatable {
        /// A Cloud-namespace message (not scheduled, local or quick-reply).
        public var isCloudMessage: Bool
        public var isSecretChat: Bool
        /// The message is in the local store.
        public var isStored: Bool
        /// The local user deleted it on this device (`SafegramHistoryManager.markUserDeleted`).
        public var isUserDeleted: Bool
        /// Anti-Delete already keeps it (`SafegramHistoryManager.isMessagePreservedAfterDelete`).
        public var wasKept: Bool
        public var isChannel: Bool

        public init(isCloudMessage: Bool, isSecretChat: Bool, isStored: Bool, isUserDeleted: Bool, wasKept: Bool, isChannel: Bool) {
            self.isCloudMessage = isCloudMessage
            self.isSecretChat = isSecretChat
            self.isStored = isStored
            self.isUserDeleted = isUserDeleted
            self.wasKept = wasKept
            self.isChannel = isChannel
        }
    }

    public enum Source: Equatable {
        /// A delete update applied by the state replay (`applyDeleteMessages`, `applyDeleteMessagesWithGlobalIds`).
        case deleteUpdate
        /// A deletion learned another way: the notification extension's `MESSAGE_DELETED` push, a history fill's
        /// confirmation, the account reset, a channel's history validation.
        case receivedDeletion
    }

    public enum Action: Equatable {
        /// Delete the message. With `forgetUserDeletion`, also drop the "user deleted it" mark: the delete update is
        /// the server's echo of the user's own deletion, and nothing else will come for it.
        case delete(forgetUserDeletion: Bool)
        /// Keep the message. `mark`: record it as kept. `rewrite`: rewrite the stored copy so an open chat shows the
        /// "deleted" marker; `stampChannelPts` also stamps a channel message so the history validation stops asking.
        case keep(mark: Bool, rewrite: Bool, stampChannelPts: Bool)
    }

    public static func action(enabled: Bool, facts: Facts, source: Source) -> Action {
        // Off, or nothing Anti-Delete can keep: secret chats stay secret, and an unstored or non-Cloud message has
        // nothing to show.
        if !enabled || !facts.isCloudMessage || facts.isSecretChat || !facts.isStored {
            return .delete(forgetUserDeletion: false)
        }
        if facts.isUserDeleted {
            return .delete(forgetUserDeletion: source == .deleteUpdate)
        }
        switch source {
        case .deleteUpdate:
            return .keep(mark: true, rewrite: true, stampChannelPts: false)
        case .receivedDeletion:
            // A newly kept message is rewritten for its marker; a channel's is also stamped every time (an earlier
            // keep by the replay did not stamp it).
            return .keep(mark: !facts.wasKept, rewrite: !facts.wasKept || facts.isChannel, stampChannelPts: true)
        }
    }
}

// MARK: - Hidden chats' notifications

/// The title, body and sound a notification from a chat hidden in the vault is replaced with.
public struct SafegramNotificationMask: Equatable {
    public let title: String
    public let body: String
    public let playsSound: Bool

    public init(title: String, body: String, playsSound: Bool) {
        self.title = title
        self.body = body
        self.playsSound = playsSound
    }
}

public extension SafegramHiddenChatsManager {
    /// The chat a notification belongs to, as the notification service stores it in `userInfo["peerId"]`
    /// (`PeerId.toInt64()` as a string). Not the message's sender: in a group that is the author, not the chat.
    static func notificationChatPeerId(_ userInfo: [AnyHashable: Any]) -> Int64? {
        if let string = userInfo["peerId"] as? String {
            return Int64(string)
        }
        if let number = userInfo["peerId"] as? NSNumber {
            return number.int64Value
        }
        return nil
    }

    /// How a notification in `mode` is masked.
    static func notificationMask(mode: SafegramHiddenNotificationMode, disguisedTitle: String, disguisedBody: String, lang: String? = nil) -> SafegramNotificationMask {
        switch mode {
        case .silent:
            return SafegramNotificationMask(title: "", body: "", playsSound: false)
        case .disguised:
            return SafegramNotificationMask(title: disguisedTitle, body: disguisedBody, playsSound: true)
        case .hiddenPreview:
            return SafegramNotificationMask(
                title: "Safegram",
                body: SafegramConfig.tr(uz: "Yangi xabar", ru: "Новое сообщение", en: "New message", lang: lang),
                playsSound: true
            )
        }
    }

    /// The mask for a notification from `chatPeerId`, or nil when that chat is not hidden.
    func notificationMask(chatPeerId: Int64?, lang: String? = nil) -> SafegramNotificationMask? {
        guard let chatPeerId = chatPeerId, isPeerHidden(chatPeerId) else {
            return nil
        }
        return Self.notificationMask(mode: notificationMode, disguisedTitle: disguisedNotificationTitle, disguisedBody: disguisedNotificationBody, lang: lang)
    }
}
