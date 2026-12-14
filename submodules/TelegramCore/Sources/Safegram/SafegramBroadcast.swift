import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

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
    /// Telegram refused it: this chat's privacy, or its flood limit when several fail in a row. `code` is Telegram's
    /// error (PEER_FLOOD, USER_PRIVACY_RESTRICTED, ...) as the failed message stores it, nil when none was stored.
    case failed(code: String?)
}

/// What a send error code means, for the person running the broadcast.
public func safegramBroadcastErrorText(code: String?, lang: String) -> String {
    let code = code ?? ""
    if code.hasPrefix("PEER_FLOOD") {
        return SafegramConfig.tr(uz: "Telegram akkauntingizga notanishlarga yozishni vaqtincha cheklagan (spam cheklovi). @SpamBot orqali tekshiring.", ru: "Telegram временно ограничил ваш аккаунт (спам-ограничение). Проверьте через @SpamBot.", en: "Telegram has temporarily limited your account (spam limit). Check with @SpamBot.", lang: lang)
    } else if code.hasPrefix("FLOOD_WAIT") || code.hasPrefix("SENDING_TOO_FAST") {
        return SafegramConfig.tr(uz: "Juda tez yuborilmoqda, Telegram biroz kutishni so'radi.", ru: "Слишком частая отправка, Telegram просит подождать.", en: "Sending too fast, Telegram asks to wait.", lang: lang)
    } else if code.hasPrefix("CHAT_FORWARDS_RESTRICTED") {
        return SafegramConfig.tr(uz: "Bu xabarni uzatish taqiqlangan (himoyalangan kanal yoki chatdan). Xabarni o'zingiz qaytadan yozib yuboring.", ru: "Пересылка этого сообщения запрещена (защищённый канал или чат). Напишите сообщение заново.", en: "This message can't be forwarded (protected chat). Write it again yourself.", lang: lang)
    } else if code.hasPrefix("USER_PRIVACY_RESTRICTED") || code.hasPrefix("PRIVACY_PREMIUM_REQUIRED") || code.hasPrefix("USER_IS_BLOCKED") || code.hasPrefix("YOU_BLOCKED_USER") {
        return SafegramConfig.tr(uz: "Suhbatdoshning maxfiylik sozlamalari yoki bloklash sabab.", ru: "Мешают настройки приватности или блокировка собеседника.", en: "The other person's privacy settings or a block.", lang: lang)
    } else if code.hasPrefix("CHAT_SEND_") || code.hasPrefix("MEDIA_") || code.hasPrefix("FILE_REFERENCE") {
        return SafegramConfig.tr(uz: "Bu turdagi faylni yuborib bo'lmadi. Matnli xabar bilan urinib ko'ring.", ru: "Не удалось отправить такой файл. Попробуйте текстовым сообщением.", en: "This kind of file couldn't be sent. Try a text message.", lang: lang)
    } else if code.isEmpty || code == "internal" {
        return SafegramConfig.tr(uz: "Sababi noma'lum.", ru: "Причина неизвестна.", en: "Unknown reason.", lang: lang)
    }
    return SafegramConfig.tr(uz: "Telegram rad etdi.", ru: "Telegram отклонил.", en: "Telegram refused it.", lang: lang)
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
            return .single(.failed(code: nil))
        }
        return account.postbox.combinedView(keys: [.messages(pending)])
        |> map { views -> SafegramBroadcastSendResult? in
            let stored = (views.views[.messages(pending)] as? MessagesView)?.messages ?? [:]
            if let failed = stored.values.first(where: { $0.flags.contains(.Failed) }) {
                let code = failed.attributes.compactMap { ($0 as? OutgoingMessageInfoAttribute)?.sendErrorCode }.first
                return .failed(code: code)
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
