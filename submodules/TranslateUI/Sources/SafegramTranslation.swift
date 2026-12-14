import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import Translation
import SafegramCore

// Safegram: free message and chat translation for accounts without Premium, through `SafegramTranslator`
// (SafegramCore), as Safegram Android does. Premium accounts keep Telegram's own translation unchanged. The upstream
// files only call the functions below (see ios/SAFEGRAM_HOOKS.md, "Translation").

/// The one switch of Safegram's free translation.
public func safegramFreeTranslationEnabled() -> Bool {
    return true
}

/// Whether this account translates through `SafegramTranslator` instead of Telegram's (Premium) translation: every
/// account without Premium.
public func safegramUsesFreeTranslation(context: AccountContext) -> Bool {
    return safegramFreeTranslationEnabled() && !context.isPremium
}

/// A Premium gate of the translation UI (the chat's translation bar, translated rendering): open for Premium, as
/// upstream, and for everyone while the free translation is on.
public func safegramTranslationAllowed(isPremium: Bool) -> Bool {
    return isPremium || safegramFreeTranslationEnabled()
}

/// Whether a whole chat can be translated (the translation bar over a chat or channel, "Translate Chat" in the
/// profile, translated rendering of every message). Never in Safegram, for every account: a message or post is
/// translated on its own, by pressing and holding it and choosing Translate (`canTranslateText`).
public func safegramTranslatesWholeChats() -> Bool {
    return false
}

/// Whether a message's or post's press-and-hold menu always offers Translate, whatever Settings ▸ Language ▸ "Show
/// Translate Button" says (upstream's default for it is off). Always, since whole chats are not translated.
public func safegramAlwaysShowsTranslateButton() -> Bool {
    return true
}

/// Whether the device's languages (`systemLanguageCodes`) join the app language in the default "Do not translate"
/// list, as upstream. Not while the free translation is on: as Safegram Android (`RestrictedLanguagesSelectActivity`'s
/// default is the app language alone), only the app language is ignored. iOS has no Uzbek system language, so an Uzbek
/// user's device is in Russian or English, and upstream's default hid the chat translation bar (and the per-message
/// Translate) in exactly the Russian and English channels and chats. Only the default changes: a "Do not translate"
/// list the user already saved is kept as is.
public func safegramIgnoresSystemLanguages() -> Bool {
    return !safegramFreeTranslationEnabled()
}

/// `translateMessageIds` for an account that `safegramUsesFreeTranslation`: stores the translations as Telegram's
/// own (`TranslationMessageAttribute`). Apple's on-device translation is used first when the pair's models are already
/// installed (no network), and only it with "On-device translation only" (`SafegramConfig.isOnDeviceTranslationOnly`).
/// A failure is dropped, as upstream drops a failed `translateMessages`, except that a rate limit or an on-device pair
/// that is missing posts `.safegramTranslationNotice`, which the open chat shows once (TelegramUI's
/// `safegramInstallTranslationNoticeObserver`).
func safegramTranslateMessageIds(context: AccountContext, messageIds: [EngineMessage.Id], fromLang: String?, toLang: String) -> Signal<Never, NoError> {
    if messageIds.isEmpty {
        return .complete()
    }
    let onDeviceOnly = SafegramConfig.shared.isOnDeviceTranslationOnly
    return context.engine.messages.safegramTranslateMessages(messageIds: messageIds, fromLang: fromLang, toLang: toLang, localInstalled: safegramLocalTranslationInstalled(fromLang: fromLang, toLang: toLang), localFallbackAvailable: safegramLocalTranslationAvailable(fromLang: fromLang, toLang: toLang), onDeviceOnly: onDeviceOnly)
    |> `catch` { error -> Signal<Never, NoError> in
        if onDeviceOnly {
            safegramPostTranslationNotice(reason: SafegramTranslationNotice.reasonOnDeviceUnavailable)
        } else if case .limitExceeded = error {
            safegramPostTranslationNotice(reason: SafegramTranslationNotice.reasonRateLimited)
        }
        return .complete()
    }
}

/// Posts `.safegramTranslationNotice` on the main queue; a rate limit carries the minutes left in the translator's
/// backoff window (at least 1).
private func safegramPostTranslationNotice(reason: String) {
    DispatchQueue.main.async {
        var userInfo: [AnyHashable: Any] = [SafegramTranslationNotice.reasonKey: reason]
        if reason == SafegramTranslationNotice.reasonRateLimited {
            let seconds = SafegramTranslator.shared.rateLimitRemainingSeconds()
            userInfo[SafegramTranslationNotice.retryMinutesKey] = max(1, Int((seconds / 60.0).rounded(.up)))
        }
        NotificationCenter.default.post(name: .safegramTranslationNotice, object: nil, userInfo: userInfo)
    }
}

/// `composeAIMessage` for the translation sheet (`TextProcessingScreen`): a plain translation (no emojify, no style)
/// for an account that `safegramUsesFreeTranslation` goes through `SafegramTranslator` (a rich message as its page's
/// text); everything else, and every Premium account, goes to Telegram as upstream.
///
/// A styled or emojified translation is Telegram's AI, which allows an account without Premium only a few a day
/// (`.nonPremiumFlood`, the sheet's "Daily limit reached" Premium toast). Past that limit it falls back to the plain
/// free translation, so the text is still translated and the toast is not shown.
public func safegramComposeAIMessage(context: AccountContext, text: ComposedRichMessage, mode: TelegramComposeAIMessageMode, fromLang: String?) -> Signal<TelegramAIComposeMessageResult, TelegramAIComposeMessageError> {
    guard safegramUsesFreeTranslation(context: context), case let .translate(toLanguage, emojify, style) = mode else {
        return context.engine.messages.composeAIMessage(text: text, mode: mode)
    }
    if emojify || style != .neutral {
        return context.engine.messages.composeAIMessage(text: text, mode: mode)
        |> `catch` { error -> Signal<TelegramAIComposeMessageResult, TelegramAIComposeMessageError> in
            if case .nonPremiumFlood = error {
                return safegramFreeComposeTranslation(text: text, fromLang: fromLang, toLang: toLanguage)
            }
            return .fail(error)
        }
    }
    return safegramFreeComposeTranslation(text: text, fromLang: fromLang, toLang: toLanguage)
}

private func safegramFreeComposeTranslation(text: ComposedRichMessage, fromLang: String?, toLang toLanguage: String) -> Signal<TelegramAIComposeMessageResult, TelegramAIComposeMessageError> {
    let plainText: String
    switch text {
    case .empty:
        plainText = ""
    case let .plain(value, _):
        plainText = value
    case let .rich(instantPage):
        plainText = instantPageTranslationText(instantPage)
    }
    return safegramTranslateText(plainText, fromLang: fromLang, toLang: toLanguage)
    |> map { translated -> TelegramAIComposeMessageResult in
        return TelegramAIComposeMessageResult(text: .plain(text: translated, entities: []), diffRanges: [])
    }
}

/// One text: through Apple's on-device translation (iOS 18+) when the pair's models are installed, else through
/// `SafegramTranslator` (the service detects the source language), which falls back to the on-device translation when
/// it is rate limited or offline and the pair is available there. With "On-device translation only", on-device only.
func safegramTranslateText(_ text: String, fromLang: String?, toLang: String) -> Signal<String, TelegramAIComposeMessageError> {
    if SafegramConfig.shared.isOnDeviceTranslationOnly {
        return safegramLocalTranslateText(text, fromLang: fromLang, toLang: toLang)
    }
    let online = safegramRemoteTranslateText(text, fromLang: fromLang, toLang: toLang)
    return safegramLocalTranslationInstalled(fromLang: fromLang, toLang: toLang)
    |> take(1)
    |> castError(TelegramAIComposeMessageError.self)
    |> mapToSignal { isInstalled -> Signal<String, TelegramAIComposeMessageError> in
        if !isInstalled {
            return online
        }
        return safegramLocalTranslateText(text, fromLang: fromLang, toLang: toLang)
        |> `catch` { _ -> Signal<String, TelegramAIComposeMessageError> in
            return online
        }
    }
}

private func safegramRemoteTranslateText(_ text: String, fromLang: String?, toLang: String) -> Signal<String, TelegramAIComposeMessageError> {
    let remote = Signal<String, SafegramTranslatorError> { subscriber in
        SafegramTranslator.shared.translate(text, from: nil, to: toLang, completion: { result in
            switch result {
            case let .success(translated):
                subscriber.putNext(translated)
                subscriber.putCompletion()
            case let .failure(error):
                subscriber.putError(error)
            }
        })
        return EmptyDisposable
    }
    return remote
    |> `catch` { error -> Signal<String, TelegramAIComposeMessageError> in
        switch error {
        case .rateLimited, .network:
            return safegramLocalTranslateText(text, fromLang: fromLang, toLang: toLang)
        case .invalidResponse, .unsupported:
            return .fail(.generic)
        }
    }
}

private func safegramLocalTranslateText(_ text: String, fromLang: String?, toLang: String) -> Signal<String, TelegramAIComposeMessageError> {
    guard let service = engineExperimentalInternalTranslationService, let fromLang = fromLang, !fromLang.isEmpty else {
        return .fail(.generic)
    }
    return safegramLocalTranslationAvailable(fromLang: fromLang, toLang: toLang)
    |> take(1)
    |> castError(TelegramAIComposeMessageError.self)
    |> mapToSignal { isAvailable -> Signal<String, TelegramAIComposeMessageError> in
        if !isAvailable {
            return .fail(.generic)
        }
        return service.translate(texts: [AnyHashable(0): text], fromLang: fromLang, toLang: toLang)
        |> castError(TelegramAIComposeMessageError.self)
        |> mapToSignal { result -> Signal<String, TelegramAIComposeMessageError> in
            if let translated = result?[AnyHashable(0)] {
                return .single(translated)
            } else {
                return .fail(.generic)
            }
        }
    }
}

/// Whether Apple's on-device translation (iOS 18+) supports translating `fromLang` into `toLang` (its models may still
/// have to be downloaded).
func safegramLocalTranslationAvailable(fromLang: String?, toLang: String) -> Signal<Bool, NoError> {
    return safegramLocalTranslationStatus(fromLang: fromLang, toLang: toLang, requireInstalled: false)
}

/// Whether the models of Apple's on-device translation for `fromLang` into `toLang` are already on the device, so a
/// translation needs no network at all.
func safegramLocalTranslationInstalled(fromLang: String?, toLang: String) -> Signal<Bool, NoError> {
    return safegramLocalTranslationStatus(fromLang: fromLang, toLang: toLang, requireInstalled: true)
}

private func safegramLocalTranslationStatus(fromLang: String?, toLang: String, requireInstalled: Bool) -> Signal<Bool, NoError> {
    guard engineExperimentalInternalTranslationService != nil, let fromLang = fromLang, !fromLang.isEmpty, fromLang != toLang else {
        return .single(false)
    }
    if #available(iOS 18.0, macCatalyst 26.0, *) {
        return Signal { subscriber in
            let task = Task {
                let availability = LanguageAvailability()
                let status = await availability.status(from: Locale.Language(identifier: fromLang), to: Locale.Language(identifier: toLang))
                switch status {
                case .installed:
                    subscriber.putNext(true)
                case .supported:
                    subscriber.putNext(!requireInstalled)
                default:
                    subscriber.putNext(false)
                }
                subscriber.putCompletion()
            }
            return ActionDisposable {
                task.cancel()
            }
        }
    } else {
        return .single(false)
    }
}
