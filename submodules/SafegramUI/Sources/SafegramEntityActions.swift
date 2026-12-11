import Foundation
import UIKit
import Display
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import UndoUI
import SafegramCore

// Quick actions for an entity found in an image (bank card, phone, link, @username, email).
// Shared by the photo gallery's Live Text overlay (GalleryUI/Sources/SafegramRecognizedEntitiesNode.swift)
// and the Photo Lens screen (SafegramPhotoLensController.swift), so both behave the same.

/// "8600 •••• •••• 1234" for sheet titles.
public func safegramMaskedCardNumber(_ card: String) -> String {
    let digits = SafegramBankManager.cleanDigits(card)
    guard digits.count >= 8 else {
        return card
    }
    return "\(digits.prefix(4)) •••• •••• \(digits.suffix(4))"
}

/// Presents the action sheet for `entity`.
///
/// - `present` shows a controller above the host screen (sheets, alerts, the payment guard, the copy toast).
/// - `openUrl` opens a URL through the host screen's normal in-app URL handling (t.me links resolve in-app).
///   Links are checked by `safegramOpenUrlSafely` before they reach it.
public func presentSafegramEntityActions(
    context: AccountContext,
    entity: SafegramLensEntity,
    isSuspiciousContext: Bool = false,
    present: @escaping (ViewController) -> Void,
    openUrl: @escaping (String) -> Void
) {
    DispatchQueue.main.async {
        let bankApps: [SafegramBankApp] = entity.kind == .bankCard ? SafegramBankManager.availableBankAppsOnDevice() : []
        safegramPresentEntityActionSheet(
            context: context,
            entity: entity,
            bankApps: bankApps,
            isSuspiciousContext: isSuspiciousContext,
            present: present,
            openUrl: openUrl
        )
    }
}

private func safegramPresentEntityActionSheet(
    context: AccountContext,
    entity: SafegramLensEntity,
    bankApps: [SafegramBankApp],
    isSuspiciousContext: Bool,
    present: @escaping (ViewController) -> Void,
    openUrl: @escaping (String) -> Void
) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let actionSheet = ActionSheetController(presentationData: presentationData)
    let copyTitle = SafegramConfig.tr(uz: "📋 Nusxalash", ru: "📋 Копировать", en: "📋 Copy", lang: lang)
    let openInTelegramTitle = SafegramConfig.tr(uz: "✈️ Telegram'da ochish", ru: "✈️ Открыть в Telegram", en: "✈️ Open in Telegram", lang: lang)

    var items: [ActionSheetItem] = []

    switch entity.kind {
    case .bankCard:
        var title = safegramMaskedCardNumber(entity.normalizedValue)
        let details = [entity.bankName, entity.cardSystem].compactMap { $0 }.filter { !$0.isEmpty }
        if !details.isEmpty {
            title += "\n" + details.joined(separator: " · ")
        }
        items.append(ActionSheetTextItem(title: title, parseMarkdown: false))
        for app in bankApps {
            items.append(ActionSheetButtonItem(title: "🏦 \(app.name)", color: .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                safegramOpenBankApp(context: context, card: entity.normalizedValue, app: app, isSuspicious: isSuspiciousContext, present: present)
            }))
        }
        items.append(ActionSheetButtonItem(title: copyTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            safegramCopyEntityValue(entity.normalizedValue, presentationData: presentationData, present: present)
        }))
    case .phone:
        items.append(ActionSheetTextItem(title: entity.normalizedValue, parseMarkdown: false))
        items.append(ActionSheetButtonItem(title: SafegramConfig.tr(uz: "📞 Qo'ng'iroq qilish", ru: "📞 Позвонить", en: "📞 Call", lang: lang), color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            context.sharedContext.applicationBindings.openUrl("tel:\(entity.normalizedValue)")
        }))
        items.append(ActionSheetButtonItem(title: openInTelegramTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            // t.me/+<digits> resolves the phone number to a Telegram account through the app's URL handling.
            let digits = entity.normalizedValue.filter { $0.isNumber }
            openUrl("https://t.me/+\(digits)")
        }))
        items.append(ActionSheetButtonItem(title: copyTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            safegramCopyEntityValue(entity.normalizedValue, presentationData: presentationData, present: present)
        }))
    case .url:
        var title = entity.normalizedValue
        if entity.isDangerous {
            title = SafegramConfig.tr(uz: "⚠️ Xavfli havola", ru: "⚠️ Опасная ссылка", en: "⚠️ Dangerous link", lang: lang) + "\n" + title
        }
        items.append(ActionSheetTextItem(title: title, parseMarkdown: false))
        let openTitle = (entity.isDangerous ? "⚠️ " : "🛡️ ") + SafegramConfig.tr(uz: "Xavfsiz ochish", ru: "Открыть безопасно", en: "Open safely", lang: lang)
        items.append(ActionSheetButtonItem(title: openTitle, color: entity.isDangerous ? .destructive : .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            safegramOpenUrlSafely(context: context, url: entity.normalizedValue, present: present, openUrl: openUrl)
        }))
        items.append(ActionSheetButtonItem(title: copyTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            safegramCopyEntityValue(entity.normalizedValue, presentationData: presentationData, present: present)
        }))
    case .username:
        items.append(ActionSheetTextItem(title: "@\(entity.normalizedValue)", parseMarkdown: false))
        items.append(ActionSheetButtonItem(title: openInTelegramTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            openUrl("https://t.me/\(entity.normalizedValue)")
        }))
        items.append(ActionSheetButtonItem(title: copyTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            safegramCopyEntityValue("@\(entity.normalizedValue)", presentationData: presentationData, present: present)
        }))
    case .email:
        items.append(ActionSheetTextItem(title: entity.normalizedValue, parseMarkdown: false))
        items.append(ActionSheetButtonItem(title: SafegramConfig.tr(uz: "✉️ Xat yozish", ru: "✉️ Написать письмо", en: "✉️ Send email", lang: lang), color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            context.sharedContext.applicationBindings.openUrl("mailto:\(entity.normalizedValue)")
        }))
        items.append(ActionSheetButtonItem(title: copyTitle, color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            safegramCopyEntityValue(entity.normalizedValue, presentationData: presentationData, present: present)
        }))
    }

    actionSheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])
    ])
    present(actionSheet)
}

private func safegramCopyEntityValue(_ value: String, presentationData: PresentationData, present: (ViewController) -> Void) {
    UIPasteboard.general.string = value
    present(UndoOverlayController(presentationData: presentationData, content: .copy(text: presentationData.strings.Conversation_TextCopied), elevatedLayout: true, animateInAsReplacement: false, action: { _ in return false }))
}

/// Opens a bank app for `card`. With Anti-Fake Banking on (the default), the 5-second payment guard comes first,
/// offering only the chosen app; otherwise the app opens directly, as in chats.
private func safegramOpenBankApp(
    context: AccountContext,
    card: String,
    app: SafegramBankApp,
    isSuspicious: Bool,
    present: @escaping (ViewController) -> Void
) {
    guard let cardMatch = SafegramBankManager.findCardMatches(in: card).first else {
        return
    }
    if SafegramConfig.shared.isAntiFakeBankingEnabled {
        DispatchQueue.main.async {
            presentSafegramPaymentGuard(
                context: context,
                cardMatch: cardMatch,
                isSuspicious: isSuspicious,
                preferredApp: app,
                present: present
            )
        }
    } else {
        let target = app.p2pUrlTemplate.replacingOccurrences(of: "{card}", with: cardMatch.cleanCard)
        context.sharedContext.applicationBindings.openUrl(target)
    }
}

/// Opens `url` after Safegram's link check: a dangerous link (also after resolving a shortener) gets an explicit red
/// warning with "Open anyway" (opened outside the app's link handling, which would block it again) and "Cancel";
/// a safe one goes to `openUrl`.
public func safegramOpenUrlSafely(
    context: AccountContext,
    url: String,
    present: @escaping (ViewController) -> Void,
    openUrl: @escaping (String) -> Void
) {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        return
    }
    let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
    let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode

    let verdict = SafegramLinkSecurity.shared.inspectUrl(normalized, lang: lang)
    if verdict.isDangerous {
        safegramPresentDangerousUrlWarning(context: context, url: normalized, verdict: verdict, present: present)
        return
    }
    if SafegramLinkSecurity.shared.isShortenerUrl(normalized) {
        SafegramLinkSecurity.shared.resolveRedirects(urlString: normalized, maxHops: 4) { resolvedUrl in
            DispatchQueue.main.async {
                let finalVerdict = SafegramLinkSecurity.shared.inspectUrl(resolvedUrl, lang: lang)
                if finalVerdict.isDangerous {
                    safegramPresentDangerousUrlWarning(context: context, url: resolvedUrl, verdict: finalVerdict, present: present)
                } else {
                    openUrl(resolvedUrl)
                }
            }
        }
        return
    }
    openUrl(normalized)
}

private func safegramPresentDangerousUrlWarning(
    context: AccountContext,
    url: String,
    verdict: SafegramUrlVerdict,
    present: (ViewController) -> Void
) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let theme = AlertControllerTheme(presentationData: presentationData)

    let title = NSAttributedString(
        string: SafegramConfig.tr(uz: "⚠️ Xavfli havola!", ru: "⚠️ Опасная ссылка!", en: "⚠️ Dangerous link!", lang: lang),
        font: Font.semibold(theme.baseFontSize),
        textColor: theme.destructiveColor,
        paragraphAlignment: .center
    )
    var body = verdict.localizedAlert
    if body.isEmpty {
        body = SafegramConfig.tr(
            uz: "Bu havola fishing yoki firibgarlik sayti bo'lishi mumkin. Login, parol, SMS kod yoki karta ma'lumotlarini kiritmang.",
            ru: "Эта ссылка может вести на фишинговый или мошеннический сайт. Не вводите логин, пароль, SMS-код или данные карты.",
            en: "This link may lead to a phishing or scam site. Do not enter logins, passwords, SMS codes or card details.",
            lang: lang
        )
    }
    let text = NSAttributedString(
        string: "\(body)\n\n\(url)",
        font: Font.regular(floor(theme.baseFontSize * 13.0 / 17.0)),
        textColor: theme.primaryColor,
        paragraphAlignment: .center
    )
    let alert = textAlertController(theme: theme, title: title, text: text, actions: [
        TextAlertAction(type: .destructiveAction, title: SafegramConfig.tr(uz: "Baribir ochish", ru: "Всё равно открыть", en: "Open anyway", lang: lang), action: {
            // Bypasses the app's link handling on purpose: it would block this link again.
            context.sharedContext.applicationBindings.openUrl(url)
        }),
        TextAlertAction(type: .defaultAction, title: SafegramConfig.tr(uz: "Bekor qilish", ru: "Отмена", en: "Cancel", lang: lang), action: {})
    ], actionLayout: .vertical)
    present(alert)
}
