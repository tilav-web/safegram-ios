import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

// Safegram: login alerts. When another device logs into the account, this device compares that session with its own
// (country, region, app) and posts an alert to the Safegram service chat (888000), with buttons to terminate the
// session or to confirm it. Everything happens on this device: nothing goes to Safegram's server. The app starts
// `safegramLoginAlertTriggers` per account and runs `safegramCheckNewLogins` on each signal and on foreground
// (TelegramUI's SafegramLoginWatcher); taps go to TelegramUI's `safegramHandleServiceChatCallback`. Same as Android's
// SafegramLoginAlerts.

private let telegramServiceNotificationsPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000))

/// The callback data of the alert's buttons: "sgl:t:<hash>" terminates the session, "sgl:c:<hash>" confirms it.
private let safegramLoginAlertTerminatePrefix = "sgl:t:"
private let safegramLoginAlertConfirmPrefix = "sgl:c:"

public enum SafegramLoginAlertAction {
    case terminate(hash: Int64)
    case confirm(hash: Int64)
}

/// The action a login alert button carries, or nil for any other callback data.
public func safegramParseLoginAlertCallback(_ data: Data) -> SafegramLoginAlertAction? {
    guard let string = String(data: data, encoding: .utf8) else {
        return nil
    }
    if string.hasPrefix(safegramLoginAlertTerminatePrefix), let hash = Int64(string.dropFirst(safegramLoginAlertTerminatePrefix.count)) {
        return .terminate(hash: hash)
    }
    if string.hasPrefix(safegramLoginAlertConfirmPrefix), let hash = Int64(string.dropFirst(safegramLoginAlertConfirmPrefix.count)) {
        return .confirm(hash: hash)
    }
    return nil
}

/// Fires when a new login may have happened: Telegram's "new login" message from 777000, or a new unconfirmed session
/// to review. The first values (the state at start) fire too, which serves as the check at launch.
public func safegramLoginAlertTriggers(account: Account) -> Signal<Void, NoError> {
    let topMessage = account.postbox.combinedView(keys: [.topChatMessage(peerIds: [telegramServiceNotificationsPeerId])])
    |> map { views -> MessageId? in
        return (views.views[.topChatMessage(peerIds: [telegramServiceNotificationsPeerId])] as? TopChatMessageView)?.messages[telegramServiceNotificationsPeerId]?.id
    }
    |> distinctUntilChanged
    let reviews = newSessionReviews(postbox: account.postbox)
    |> map { reviews -> [Int64] in
        return reviews.map(\.id)
    }
    |> distinctUntilChanged
    return combineLatest(topMessage, reviews)
    |> map { _ -> Void in
        return Void()
    }
}

// MARK: - Known sessions

/// The session hashes this device has already seen per account, so each login is reported once. The first check of an
/// account records the sessions already there without reporting them: installing Safegram must not report every
/// device the user has.
private final class SafegramKnownSessions {
    static let shared = SafegramKnownSessions()

    private let lock = NSLock()
    private var inFlight = Set<Int64>()
    private let defaults = UserDefaults.standard

    private func key(_ accountId: Int64) -> String {
        return "safegramLoginAlerts.known.\(accountId)"
    }

    /// Claims the check of one account; false while another one runs.
    func begin(accountId: Int64) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.inFlight.insert(accountId).inserted
    }

    func end(accountId: Int64) {
        self.lock.lock()
        self.inFlight.remove(accountId)
        self.lock.unlock()
    }

    /// nil before the account's first check.
    func known(accountId: Int64) -> Set<Int64>? {
        guard let values = self.defaults.array(forKey: self.key(accountId)) as? [String] else {
            return nil
        }
        return Set(values.compactMap { Int64($0) })
    }

    func setKnown(_ hashes: Set<Int64>, accountId: Int64) {
        self.defaults.set(hashes.map { String($0) }, forKey: self.key(accountId))
    }
}

// MARK: - Check

/// Reads the account's sessions and posts an alert for every session that logged in after this device and that this
/// device has not reported yet.
public func safegramCheckNewLogins(account: Account) -> Signal<Void, NoError> {
    let accountId = account.peerId.toInt64()
    return Signal<Void, NoError> { subscriber in
        guard SafegramKnownSessions.shared.begin(accountId: accountId) else {
            subscriber.putCompletion()
            return EmptyDisposable
        }
        let disposable = (requestRecentAccountSessions(account: account)
        |> mapToSignal { result -> Signal<Void, NoError> in
            let sessions = result.0
            guard let current = sessions.first(where: { $0.isCurrent }) else {
                return .complete()
            }
            let others = sessions.filter { !$0.isCurrent }
            let otherHashes = Set(others.map(\.hash))
            guard let known = SafegramKnownSessions.shared.known(accountId: accountId) else {
                SafegramKnownSessions.shared.setKnown(otherHashes, accountId: accountId)
                return .complete()
            }
            // Only logins after this device's own: an older session is not a new login.
            let newSessions = others.filter { !known.contains($0.hash) && $0.creationDate >= current.creationDate }
            // Only the sessions that still exist, so the list does not grow forever.
            SafegramKnownSessions.shared.setKnown(otherHashes, accountId: accountId)
            if newSessions.isEmpty {
                return .complete()
            }
            return safegramPostLoginAlerts(account: account, current: current, sessions: newSessions)
        }).start(completed: {
            SafegramKnownSessions.shared.end(accountId: accountId)
            subscriber.putCompletion()
        })
        return ActionDisposable {
            disposable.dispose()
            SafegramKnownSessions.shared.end(accountId: accountId)
        }
    }
}

// MARK: - The alert message

private func safegramIsSuspicious(_ session: RecentAccountSession, current: RecentAccountSession) -> (otherCountry: Bool, unofficialApp: Bool) {
    let otherCountry = !session.country.isEmpty && !current.country.isEmpty && session.country.lowercased() != current.country.lowercased()
    let unofficialApp = !session.flags.contains(.isOfficial)
    return (otherCountry, unofficialApp)
}

/// A field the other device chose itself (device model, platform, app name and version: an unofficial app sets them
/// freely). Shown as plain text, with its dots made one dot leaders so that no link appears in an official alert, and
/// at most 64 characters. Same as Android's `untrusted`.
private func safegramUntrusted(_ value: String) -> String {
    var clean = value.replacingOccurrences(of: "\n", with: " ")
    clean = String(clean.unicodeScalars.filter { !"*_`~|[]()<>".unicodeScalars.contains($0) }.map(Character.init))
    clean = clean.replacingOccurrences(of: ".", with: "\u{2024}").trimmingCharacters(in: .whitespaces)
    if clean.count > 64 {
        clean = String(clean.prefix(64)) + "…"
    }
    return clean
}

private func safegramPlace(country: String, region: String) -> String {
    let parts = [country, region].filter { !$0.isEmpty }
    return parts.isEmpty ? "—" : parts.joined(separator: ", ")
}

private func safegramLoginAlertText(session: RecentAccountSession, current: RecentAccountSession) -> String {
    let (otherCountry, unofficialApp) = safegramIsSuspicious(session, current: current)
    let lang = SafegramConfig.currentAppLanguage(preferredCode: nil)

    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: lang)
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    let time = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(session.creationDate)))

    let device = [safegramUntrusted(session.deviceModel), [safegramUntrusted(session.platform), safegramUntrusted(session.systemVersion)].filter { !$0.isEmpty }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: " · ")
    var app = [safegramUntrusted(session.appName), safegramUntrusted(session.appVersion)].filter { !$0.isEmpty }.joined(separator: " ")
    if unofficialApp {
        app += SafegramConfig.tr(uz: " (norasmiy ilova)", ru: " (неофициальное приложение)", en: " (unofficial app)", lang: lang)
    }

    var lines: [String] = []
    if otherCountry || unofficialApp {
        lines.append(SafegramConfig.tr(uz: "⚠️ Profilingizga shubhali qurilma kirdi", ru: "⚠️ В ваш аккаунт вошло подозрительное устройство", en: "⚠️ A suspicious device logged into your account", lang: lang))
    } else {
        lines.append(SafegramConfig.tr(uz: "🔐 Profilingizga yangi qurilma kirdi", ru: "🔐 В ваш аккаунт вошло новое устройство", en: "🔐 A new device logged into your account", lang: lang))
    }
    lines.append("")
    lines.append(SafegramConfig.tr(uz: "Qurilma: ", ru: "Устройство: ", en: "Device: ", lang: lang) + (device.isEmpty ? "—" : device))
    lines.append(SafegramConfig.tr(uz: "Ilova: ", ru: "Приложение: ", en: "App: ", lang: lang) + (app.isEmpty ? "—" : app))
    lines.append(SafegramConfig.tr(uz: "Joylashuv: ", ru: "Местоположение: ", en: "Location: ", lang: lang) + safegramPlace(country: session.country, region: session.region))
    if !session.ip.isEmpty {
        lines.append("IP: " + session.ip)
    }
    lines.append(SafegramConfig.tr(uz: "Vaqt: ", ru: "Время: ", en: "Time: ", lang: lang) + time)
    lines.append("")
    lines.append(SafegramConfig.tr(uz: "Sizning qurilmangiz: ", ru: "Ваше устройство: ", en: "Your device: ", lang: lang) + safegramPlace(country: current.country, region: current.region))
    if otherCountry {
        lines.append(SafegramConfig.tr(uz: "Kirish boshqa davlatdan bo'ldi.", ru: "Вход выполнен из другой страны.", en: "The login came from another country.", lang: lang))
    }
    lines.append("")
    lines.append(SafegramConfig.tr(
        uz: "Agar bu siz bo'lmasangiz, «Chiqarib yuborish»ni bosing va ikki bosqichli parolni yoqing.",
        ru: "Если это были не вы, нажмите «Завершить сеанс» и включите двухэтапную аутентификацию.",
        en: "If this wasn't you, tap \"Terminate Session\" and turn on two-step verification.",
        lang: lang
    ))
    return lines.joined(separator: "\n")
}

private func safegramLoginAlertMarkup(hash: Int64) -> ReplyMarkupMessageAttribute {
    let lang = SafegramConfig.currentAppLanguage(preferredCode: nil)
    let terminate = ReplyMarkupButton(
        title: SafegramConfig.tr(uz: "🚫 Chiqarib yuborish", ru: "🚫 Завершить сеанс", en: "🚫 Terminate Session", lang: lang),
        titleWhenForwarded: nil,
        action: .callback(requiresPassword: false, data: MemoryBuffer(data: (safegramLoginAlertTerminatePrefix + String(hash)).data(using: .utf8)!)),
        style: ReplyMarkupButton.Style(color: .danger, iconFileId: nil)
    )
    let confirm = ReplyMarkupButton(
        title: SafegramConfig.tr(uz: "✅ Bu men edim", ru: "✅ Это был я", en: "✅ It Was Me", lang: lang),
        titleWhenForwarded: nil,
        action: .callback(requiresPassword: false, data: MemoryBuffer(data: (safegramLoginAlertConfirmPrefix + String(hash)).data(using: .utf8)!)),
        style: ReplyMarkupButton.Style(color: .success, iconFileId: nil)
    )
    return ReplyMarkupMessageAttribute(rows: [ReplyMarkupRow(buttons: [terminate]), ReplyMarkupRow(buttons: [confirm])], flags: [.inline], placeholder: nil)
}

private func safegramPostLoginAlerts(account: Account, current: RecentAccountSession, sessions: [RecentAccountSession]) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> Void in
        safegramEnsureServicePeer(transaction: transaction, profile: SafegramSyncService.shared.getServiceProfile())
        let now = Int32(Date().timeIntervalSince1970)
        var storeMessages: [StoreMessage] = []
        for (index, session) in sessions.enumerated() {
            // One alert per session, also if the check ever ran twice.
            var hash: UInt64 = 1469598103934665603
            for byte in "safegram-login-\(account.peerId.toInt64())-\(session.hash)".utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 1099511628211
            }
            storeMessages.append(StoreMessage(
                peerId: safegramServicePeerId,
                namespace: Namespaces.Message.Local,
                customStableId: nil,
                globallyUniqueId: Int64(bitPattern: hash & 0x7FFF_FFFF_FFFF_FFFF),
                groupingKey: nil,
                threadId: nil,
                timestamp: now + Int32(index),
                flags: [.Incoming],
                tags: [],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: safegramServicePeerId,
                text: safegramLoginAlertText(session: session, current: current),
                attributes: [safegramLoginAlertMarkup(hash: session.hash)],
                media: []
            ))
        }
        let _ = transaction.addMessages(storeMessages, location: .UpperHistoryBlock)
        transaction.updatePeerChatListInclusion(
            safegramServicePeerId,
            inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil)
        )
    }
}

// MARK: - Resolution

public enum SafegramLoginAlertResolution {
    case terminated
    case confirmed
    /// The session no longer exists (terminated elsewhere, or logged out).
    case gone
}

/// Removes the alert's buttons and adds a line saying how it was resolved.
public func safegramResolveLoginAlert(account: Account, messageId: EngineMessage.Id, resolution: SafegramLoginAlertResolution) -> Signal<Void, NoError> {
    let lang = SafegramConfig.currentAppLanguage(preferredCode: nil)
    let line: String
    switch resolution {
    case .terminated:
        line = SafegramConfig.tr(uz: "✅ Qurilma chiqarib yuborildi.", ru: "✅ Сеанс устройства завершён.", en: "✅ The device was logged out.", lang: lang)
    case .confirmed:
        line = SafegramConfig.tr(uz: "✅ Siz bu kirishni tasdiqladingiz.", ru: "✅ Вы подтвердили этот вход.", en: "✅ You confirmed this login.", lang: lang)
    case .gone:
        line = SafegramConfig.tr(uz: "Bu qurilma endi profilingizda yo'q.", ru: "Этого устройства больше нет в вашем аккаунте.", en: "This device is no longer logged into your account.", lang: lang)
    }
    return account.postbox.transaction { transaction -> Void in
        transaction.updateMessage(messageId, update: { currentMessage in
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            let attributes = currentMessage.attributes.filter { !($0 is ReplyMarkupMessageAttribute) }
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text + "\n\n" + line, attributes: attributes, media: currentMessage.media))
        })
    }
}

/// Whether a session is still logged into the account (for a tap on an old alert).
public func safegramSessionExists(account: Account, hash: Int64) -> Signal<Bool, NoError> {
    return requestRecentAccountSessions(account: account)
    |> map { result -> Bool in
        return result.0.contains(where: { $0.hash == hash })
    }
}
