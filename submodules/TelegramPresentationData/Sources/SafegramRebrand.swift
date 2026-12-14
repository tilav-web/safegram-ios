import Foundation

// Safegram rebranding of localized strings ("Telegram" -> "Safegram", keeping product names), called from
// `dictFromLocalization` (PresentationData.swift) and `defaultPresentationStrings` (DefaultPresentationStrings.swift).
// Moved out of PresentationData.swift verbatim (see ios/SAFEGRAM_HOOKS.md).

private let safegramPreservedTelegramTerms: [String] = [
    "Telegram Premium",
    "Telegram Business",
    "Telegram Stars",
    "Telegram Passport",
    "Telegram Wallet",
    "Telegram Desktop",
    "Telegram Web",
    "Telegram API",
    "Telegram Bot",
    "Telegram Ads",
    "Telegram X",
    "Telegram Channel",
    "Telegram Channels",
    "Telegram Group",
    "Telegram Groups",
    "Telegram Gateway",
    "Telegram Mini",
    "Telegram Gift",
    "Telegram Gifts",
    "Telegram FAQ",
    "Telegram Features",
    "Вопросы о Telegram",
    "Возможности Telegram",
    "telegram.org",
    "telegram.me",
    "t.me"
]

// Strings that name Telegram's own services and open them (telegram.org FAQ, the @TelegramTips channel,
// Telegram Business). They stay "Telegram" in every language: the phrase list above only catches English
// word order, while e.g. Uzbek says "Telegram haqida savollar" / "Telegram funksiyalari" / "Telegram Biznes".
// Settings.TipsUsername is a username the app resolves: rebranding it would open a different channel.
private let safegramPreservedTelegramKeys: Set<String> = [
    "Settings.FAQ",
    "Settings.FAQ_URL",
    "Settings.FAQ_Intro",
    "Settings.Tips",
    "Settings.TipsUsername",
    "Settings.Business",
    "Premium.Business",
    "Business.Title",
    "ChatbotSetup.ErrorBotNotBusinessCapable"
]

public func safegramRebrandString(_ input: String, key: String? = nil) -> String {
    if let key = key, safegramPreservedTelegramKeys.contains(key) {
        return input
    }
    guard input.contains("Telegram") || input.contains("Телеграм") else {
        return input
    }
    var work = input
    var placeholders: [(String, String)] = []
    for (idx, term) in safegramPreservedTelegramTerms.enumerated() {
        if work.contains(term) {
            let token = "__SG_KEEP_\(idx)__"
            work = work.replacingOccurrences(of: term, with: token)
            placeholders.append((token, term))
        }
    }
    work = work.replacingOccurrences(of: "Telegram", with: "Safegram")
    work = work.replacingOccurrences(of: "Телеграм", with: "Safegram")
    for (token, term) in placeholders {
        work = work.replacingOccurrences(of: token, with: term)
    }
    return work
}
