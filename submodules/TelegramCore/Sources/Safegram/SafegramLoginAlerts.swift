import Foundation
import Postbox
import SwiftSignalKit
import SafegramCore

// Safegram: login alerts, posted to the Safegram service chat (888000). Everything happens on this device: nothing goes
// to Safegram's server. Three alerts:
// - a login code arrived from Telegram (777000): someone asked for a code; nobody's details are known yet, since
//   Telegram tells nothing about who asked until the code is entered;
// - someone entered the code but is held at the two-step password (a "password pending" session): the code is in
//   someone else's hands, with that device's details and a button to stop the attempt;
// - another device logged in: its details compared with this device's (country, region, official app), with buttons
//   to terminate the session or confirm it.
// When the account has no two-step password, each alert says so and offers to turn it on.
// The app starts `safegramLoginAlertTriggers` per account and runs `safegramCheckNewLogins` on each signal and on
// foreground (TelegramUI's SafegramLoginWatcher); taps go to TelegramUI's `safegramHandleServiceChatCallback`. Same
// as Android's SafegramLoginAlerts.

private let telegramServiceNotificationsPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000))

/// The callback data of the alerts' buttons: "sgl:t:<hash>" terminates a session, "sgl:c:<hash>" confirms it,
/// "sgl:p" opens the two-step password setup.
private let safegramLoginAlertTerminatePrefix = "sgl:t:"
private let safegramLoginAlertConfirmPrefix = "sgl:c:"
private let safegramLoginAlertSetupPassword = "sgl:p"

/// A login code is worth an alert only while it can still be used.
private let safegramLoginCodeAlertMaxAge: Int32 = 15 * 60

public enum SafegramLoginAlertAction {
    case terminate(hash: Int64)
    case confirm(hash: Int64)
    case setupPassword
}

/// The action a login alert button carries, or nil for any other callback data.
public func safegramParseLoginAlertCallback(_ data: Data) -> SafegramLoginAlertAction? {
    guard let string = String(data: data, encoding: .utf8) else {
        return nil
    }
    if string == safegramLoginAlertSetupPassword {
        return .setupPassword
    }
    if string.hasPrefix(safegramLoginAlertTerminatePrefix), let hash = Int64(string.dropFirst(safegramLoginAlertTerminatePrefix.count)) {
        return .terminate(hash: hash)
    }
    if string.hasPrefix(safegramLoginAlertConfirmPrefix), let hash = Int64(string.dropFirst(safegramLoginAlertConfirmPrefix.count)) {
        return .confirm(hash: hash)
    }
    return nil
}

/// Fires when a login code or a new login may have arrived: a new message from 777000 (Telegram sends both the codes
/// and a "new login" notice there), or a new unconfirmed session to review. The first values (the state at start) fire
/// too, which serves as the check at launch.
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

// MARK: - What this device has seen

/// What this device has already reported per account, so each code and each session is reported once. The first check
/// of an account records the sessions already there without reporting them: installing Safegram must not report every
/// device the user has. A session is known separately as logged in and as held at the password, so a held session
/// that then gets in is reported again.
private final class SafegramLoginAlertsState {
    static let shared = SafegramLoginAlertsState()

    enum List: String {
        case loggedIn = "known"
        case passwordPending = "pending"
    }

    private let lock = NSLock()
    private var inFlight = Set<Int64>()
    private let defaults = UserDefaults.standard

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
    func known(_ list: List, accountId: Int64) -> Set<Int64>? {
        guard let values = self.defaults.array(forKey: "safegramLoginAlerts.\(list.rawValue).\(accountId)") as? [String] else {
            return nil
        }
        return Set(values.compactMap { Int64($0) })
    }

    func setKnown(_ hashes: Set<Int64>, list: List, accountId: Int64) {
        self.defaults.set(hashes.map { String($0) }, forKey: "safegramLoginAlerts.\(list.rawValue).\(accountId)")
    }

    /// The last 777000 message reported as a login code.
    func lastCodeMessageId(accountId: Int64) -> Int32 {
        return Int32(truncatingIfNeeded: self.defaults.integer(forKey: "safegramLoginAlerts.code.\(accountId)"))
    }

    func setLastCodeMessageId(_ id: Int32, accountId: Int64) {
        self.defaults.set(Int(id), forKey: "safegramLoginAlerts.code.\(accountId)")
    }
}

// MARK: - Check

private enum SafegramLoginAlert {
    case loginCode
    case passwordPending(RecentAccountSession)
    case loggedIn(RecentAccountSession)
}

/// Whether the account has a two-step password; nil when it could not be read (then no alert asks to set one).
private func safegramHasTwoStepPassword(account: Account) -> Signal<Bool?, NoError> {
    return _internal_twoStepAuthData(account.network)
    |> map { data -> Bool? in
        return data.currentPasswordDerivation != nil
    }
    |> `catch` { _ -> Signal<Bool?, NoError> in
        return .single(nil)
    }
}

/// Whether the top 777000 message is a login code not reported yet and still usable (and marks it reported).
private func safegramNewLoginCode(account: Account, accountId: Int64) -> Signal<Bool, NoError> {
    return account.postbox.transaction { transaction -> Bool in
        guard let topId = transaction.getTopPeerMessageId(peerId: telegramServiceNotificationsPeerId, namespace: Namespaces.Message.Cloud), let message = transaction.getMessage(topId) else {
            return false
        }
        let state = SafegramLoginAlertsState.shared
        guard topId.id > state.lastCodeMessageId(accountId: accountId) else {
            return false
        }
        guard message.flags.contains(.Incoming), Int32(Date().timeIntervalSince1970) - message.timestamp < safegramLoginCodeAlertMaxAge else {
            return false
        }
        guard SafegramLinkSecurity.isLoginCodeMessage(message.text) else {
            return false
        }
        state.setLastCodeMessageId(topId.id, accountId: accountId)
        return true
    }
}

/// The sessions to report: held at the password, or logged in, after this device's own login and not reported yet.
private func safegramNewSessionAlerts(account: Account, accountId: Int64) -> Signal<(RecentAccountSession, [SafegramLoginAlert])?, NoError> {
    return requestRecentAccountSessions(account: account)
    |> map { result -> (RecentAccountSession, [SafegramLoginAlert])? in
        let sessions = result.0
        guard let current = sessions.first(where: { $0.isCurrent }) else {
            return nil
        }
        // Only logins after this device's own: an older session is not a new login.
        let others = sessions.filter { !$0.isCurrent }
        let pending = others.filter { $0.flags.contains(.passwordPending) }
        let loggedIn = others.filter { !$0.flags.contains(.passwordPending) }
        let pendingHashes = Set(pending.map(\.hash))
        let loggedInHashes = Set(loggedIn.map(\.hash))

        let state = SafegramLoginAlertsState.shared
        let knownLoggedIn = state.known(.loggedIn, accountId: accountId)
        let knownPending = state.known(.passwordPending, accountId: accountId)
        // Only the sessions that still exist, so the lists do not grow forever.
        state.setKnown(loggedInHashes, list: .loggedIn, accountId: accountId)
        state.setKnown(pendingHashes, list: .passwordPending, accountId: accountId)

        var alerts: [SafegramLoginAlert] = []
        if let knownPending = knownPending {
            for session in pending where !knownPending.contains(session.hash) && session.creationDate >= current.creationDate {
                alerts.append(.passwordPending(session))
            }
        }
        if let knownLoggedIn = knownLoggedIn {
            for session in loggedIn where !knownLoggedIn.contains(session.hash) && session.creationDate >= current.creationDate {
                alerts.append(.loggedIn(session))
            }
        }
        return (current, alerts)
    }
}

/// Posts an alert for a login code that arrived and for every session that logged in, or is held at the password,
/// after this device and that this device has not reported yet.
public func safegramCheckNewLogins(account: Account) -> Signal<Void, NoError> {
    let accountId = account.peerId.toInt64()
    return Signal<Void, NoError> { subscriber in
        guard SafegramLoginAlertsState.shared.begin(accountId: accountId) else {
            subscriber.putCompletion()
            return EmptyDisposable
        }
        let post: (RecentAccountSession?, [SafegramLoginAlert]) -> Signal<Void, NoError> = { current, alerts in
            if alerts.isEmpty {
                return .complete()
            }
            return safegramHasTwoStepPassword(account: account)
            |> take(1)
            |> mapToSignal { hasPassword -> Signal<Void, NoError> in
                return safegramPostLoginAlerts(account: account, current: current, alerts: alerts, hasPassword: hasPassword)
            }
        }
        // The code alert first and on its own: it must not wait for (or be lost with) the sessions' request.
        let code = safegramNewLoginCode(account: account, accountId: accountId)
        |> mapToSignal { hasNewCode -> Signal<Void, NoError> in
            return post(nil, hasNewCode ? [.loginCode] : [])
        }
        let sessions = safegramNewSessionAlerts(account: account, accountId: accountId)
        |> take(1)
        |> mapToSignal { result -> Signal<Void, NoError> in
            guard let result = result else {
                return .complete()
            }
            return post(result.0, result.1)
        }
        let disposable = (code |> then(sessions)).start(completed: {
            SafegramLoginAlertsState.shared.end(accountId: accountId)
            subscriber.putCompletion()
        })
        return ActionDisposable {
            disposable.dispose()
            SafegramLoginAlertsState.shared.end(accountId: accountId)
        }
    }
}

// MARK: - The alert messages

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

/// The no-password warning every alert ends with while the account has no two-step password.
private func safegramNoPasswordLine(lang: String) -> String {
    return SafegramConfig.tr(
        uz: "⚠️ Ikki bosqichli parol o'rnatilmagan: kodni bilgan har qanday odam hisobingizga kira oladi. Uni hoziroq yoqing.",
        ru: "⚠️ Двухэтапная аутентификация не включена: любой, кто знает код, может войти в ваш аккаунт. Включите её сейчас.",
        en: "⚠️ Two-step verification is off: anyone who has the code can get into your account. Turn it on now.",
        lang: lang
    )
}

private func safegramLoginCodeAlertText(hasPassword: Bool?, lang: String) -> String {
    var lines: [String] = []
    lines.append(SafegramConfig.tr(uz: "🔑 Telegram'ga kirish kodi keldi", ru: "🔑 Пришёл код для входа в Telegram", en: "🔑 A Telegram login code arrived", lang: lang))
    lines.append("")
    lines.append(SafegramConfig.tr(
        uz: "Kimdir hisobingizga kirish uchun kod so'radi. Agar hozir o'zingiz kirayotgan bo'lsangiz, hammasi joyida.",
        ru: "Кто-то запросил код для входа в ваш аккаунт. Если это вы входите сейчас, всё в порядке.",
        en: "Someone asked for a code to log into your account. If you are logging in yourself right now, all is well.",
        lang: lang
    ))
    lines.append("")
    lines.append(SafegramConfig.tr(
        uz: "Agar siz bo'lmasangiz, kodni hech kimga bermang: Telegram ham, Safegram ham uni hech qachon so'ramaydi. Kod kiritilsa, o'sha qurilma haqida shu yerda xabar beramiz.",
        ru: "Если это не вы, никому не сообщайте код: ни Telegram, ни Safegram никогда его не просят. Если код введут, мы сообщим здесь об этом устройстве.",
        en: "If it isn't you, don't give the code to anyone: neither Telegram nor Safegram ever asks for it. If the code is entered, we'll tell you about that device here.",
        lang: lang
    ))
    if hasPassword == false {
        lines.append("")
        lines.append(safegramNoPasswordLine(lang: lang))
    }
    return lines.joined(separator: "\n")
}

private func safegramSessionAlertText(session: RecentAccountSession, current: RecentAccountSession?, passwordPending: Bool, hasPassword: Bool?, lang: String) -> String {
    let (otherCountry, unofficialApp) = current.map { safegramIsSuspicious(session, current: $0) } ?? (false, !session.flags.contains(.isOfficial))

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
    if passwordPending {
        lines.append(SafegramConfig.tr(uz: "🚨 Kimdir kodingiz bilan kirmoqchi bo'ldi", ru: "🚨 Кто-то пытался войти с вашим кодом", en: "🚨 Someone tried to log in with your code", lang: lang))
        lines.append(SafegramConfig.tr(
            uz: "Kod to'g'ri kiritildi, lekin ikki bosqichli parolingiz uni to'xtatdi.",
            ru: "Код введён верно, но его остановила ваша двухэтапная аутентификация.",
            en: "The code was entered correctly, but your two-step password stopped them.",
            lang: lang
        ))
    } else if otherCountry || unofficialApp {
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
    if let current = current {
        lines.append("")
        lines.append(SafegramConfig.tr(uz: "Sizning qurilmangiz: ", ru: "Ваше устройство: ", en: "Your device: ", lang: lang) + safegramPlace(country: current.country, region: current.region))
        if otherCountry {
            lines.append(passwordPending
                ? SafegramConfig.tr(uz: "Urinish boshqa davlatdan bo'ldi.", ru: "Попытка была из другой страны.", en: "The attempt came from another country.", lang: lang)
                : SafegramConfig.tr(uz: "Kirish boshqa davlatdan bo'ldi.", ru: "Вход выполнен из другой страны.", en: "The login came from another country.", lang: lang))
        }
    }
    lines.append("")
    if passwordPending {
        lines.append(SafegramConfig.tr(
            uz: "Kodni hech kimga bermang. Parolingizni ham hech kimga aytmang: Telegram uni hech qachon so'ramaydi. Bu siz bo'lmasangiz, «Urinishni to'xtatish»ni bosing.",
            ru: "Никому не сообщайте код. И пароль тоже никому не говорите: Telegram никогда его не просит. Если это не вы, нажмите «Остановить попытку».",
            en: "Don't give the code to anyone. Don't tell anyone your password either: Telegram never asks for it. If this wasn't you, tap \"Stop the Attempt\".",
            lang: lang
        ))
    } else {
        lines.append(SafegramConfig.tr(
            uz: "Agar bu siz bo'lmasangiz, «Chiqarib yuborish»ni bosing va ikki bosqichli parolni yoqing.",
            ru: "Если это были не вы, нажмите «Завершить сеанс» и включите двухэтапную аутентификацию.",
            en: "If this wasn't you, tap \"Terminate Session\" and turn on two-step verification.",
            lang: lang
        ))
    }
    if hasPassword == false {
        lines.append("")
        lines.append(safegramNoPasswordLine(lang: lang))
    }
    return lines.joined(separator: "\n")
}

private func safegramCallbackButton(title: String, data: String, color: ReplyMarkupButton.Style.Color?) -> ReplyMarkupButton {
    return ReplyMarkupButton(
        title: title,
        titleWhenForwarded: nil,
        action: .callback(requiresPassword: false, data: MemoryBuffer(data: data.data(using: .utf8)!)),
        style: color.flatMap { ReplyMarkupButton.Style(color: $0, iconFileId: nil) }
    )
}

private func safegramSetupPasswordRow(lang: String) -> ReplyMarkupRow {
    return ReplyMarkupRow(buttons: [safegramCallbackButton(
        title: SafegramConfig.tr(uz: "🔒 Ikki bosqichli parolni yoqish", ru: "🔒 Включить двухэтапную аутентификацию", en: "🔒 Turn On Two-Step Verification", lang: lang),
        data: safegramLoginAlertSetupPassword,
        color: .primary
    )])
}

private func safegramAlertMarkup(_ alert: SafegramLoginAlert, hasPassword: Bool?, lang: String) -> ReplyMarkupMessageAttribute? {
    var rows: [ReplyMarkupRow] = []
    switch alert {
    case .loginCode:
        break
    case let .passwordPending(session):
        rows.append(ReplyMarkupRow(buttons: [safegramCallbackButton(
            title: SafegramConfig.tr(uz: "🚫 Urinishni to'xtatish", ru: "🚫 Остановить попытку", en: "🚫 Stop the Attempt", lang: lang),
            data: safegramLoginAlertTerminatePrefix + String(session.hash),
            color: .danger
        )]))
        rows.append(ReplyMarkupRow(buttons: [safegramCallbackButton(
            title: SafegramConfig.tr(uz: "✅ Bu men edim", ru: "✅ Это был я", en: "✅ It Was Me", lang: lang),
            data: safegramLoginAlertConfirmPrefix + String(session.hash),
            color: .success
        )]))
    case let .loggedIn(session):
        rows.append(ReplyMarkupRow(buttons: [safegramCallbackButton(
            title: SafegramConfig.tr(uz: "🚫 Chiqarib yuborish", ru: "🚫 Завершить сеанс", en: "🚫 Terminate Session", lang: lang),
            data: safegramLoginAlertTerminatePrefix + String(session.hash),
            color: .danger
        )]))
        rows.append(ReplyMarkupRow(buttons: [safegramCallbackButton(
            title: SafegramConfig.tr(uz: "✅ Bu men edim", ru: "✅ Это был я", en: "✅ It Was Me", lang: lang),
            data: safegramLoginAlertConfirmPrefix + String(session.hash),
            color: .success
        )]))
    }
    if hasPassword == false {
        rows.append(safegramSetupPasswordRow(lang: lang))
    }
    if rows.isEmpty {
        return nil
    }
    return ReplyMarkupMessageAttribute(rows: rows, flags: [.inline], placeholder: nil)
}

/// One alert per code and per session state, also if a check ever ran twice.
private func safegramAlertUniqueId(_ alert: SafegramLoginAlert, accountId: Int64, timestamp: Int32) -> Int64 {
    let key: String
    switch alert {
    case .loginCode:
        key = "safegram-login-code-\(accountId)-\(timestamp)"
    case let .passwordPending(session):
        key = "safegram-login-pending-\(accountId)-\(session.hash)"
    case let .loggedIn(session):
        key = "safegram-login-\(accountId)-\(session.hash)"
    }
    var hash: UInt64 = 1469598103934665603
    for byte in key.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 1099511628211
    }
    return Int64(bitPattern: hash & 0x7FFF_FFFF_FFFF_FFFF)
}

private func safegramPostLoginAlerts(account: Account, current: RecentAccountSession?, alerts: [SafegramLoginAlert], hasPassword: Bool?) -> Signal<Void, NoError> {
    let lang = SafegramConfig.currentAppLanguage(preferredCode: nil)
    let accountId = account.peerId.toInt64()
    return account.postbox.transaction { transaction -> Void in
        safegramEnsureServicePeer(transaction: transaction, profile: SafegramSyncService.shared.getServiceProfile())
        let now = Int32(Date().timeIntervalSince1970)
        var storeMessages: [StoreMessage] = []
        for (index, alert) in alerts.enumerated() {
            let text: String
            switch alert {
            case .loginCode:
                text = safegramLoginCodeAlertText(hasPassword: hasPassword, lang: lang)
            case let .passwordPending(session):
                text = safegramSessionAlertText(session: session, current: current, passwordPending: true, hasPassword: hasPassword, lang: lang)
            case let .loggedIn(session):
                text = safegramSessionAlertText(session: session, current: current, passwordPending: false, hasPassword: hasPassword, lang: lang)
            }
            var attributes: [MessageAttribute] = []
            if let markup = safegramAlertMarkup(alert, hasPassword: hasPassword, lang: lang) {
                attributes.append(markup)
            }
            storeMessages.append(StoreMessage(
                peerId: safegramServicePeerId,
                namespace: Namespaces.Message.Local,
                customStableId: nil,
                globallyUniqueId: safegramAlertUniqueId(alert, accountId: accountId, timestamp: now),
                groupingKey: nil,
                threadId: nil,
                timestamp: now + Int32(index),
                flags: [.Incoming],
                tags: [],
                globalTags: [],
                localTags: [],
                forwardInfo: nil,
                authorId: safegramServicePeerId,
                text: text,
                attributes: attributes,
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

/// Removes the alert's session buttons (keeping "turn on two-step verification") and adds a line saying how it was
/// resolved.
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
    let setupPasswordData = MemoryBuffer(data: safegramLoginAlertSetupPassword.data(using: .utf8)!)
    return account.postbox.transaction { transaction -> Void in
        transaction.updateMessage(messageId, update: { currentMessage in
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            var attributes: [MessageAttribute] = []
            for attribute in currentMessage.attributes {
                if let markup = attribute as? ReplyMarkupMessageAttribute {
                    let rows = markup.rows.filter { row in
                        return row.buttons.contains(where: { button in
                            if case let .callback(_, data) = button.action {
                                return data == setupPasswordData
                            }
                            return false
                        })
                    }
                    if !rows.isEmpty {
                        attributes.append(ReplyMarkupMessageAttribute(rows: rows, flags: markup.flags, placeholder: markup.placeholder))
                    }
                } else {
                    attributes.append(attribute)
                }
            }
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text + "\n\n" + line, attributes: attributes, media: currentMessage.media))
        })
    }
}

/// Whether a session is still logged into the account, or held at the password (for a tap on an old alert).
public func safegramSessionExists(account: Account, hash: Int64) -> Signal<Bool, NoError> {
    return requestRecentAccountSessions(account: account)
    |> map { result -> Bool in
        return result.0.contains(where: { $0.hash == hash })
    }
}
