import Foundation
import UIKit
import ObjectiveC
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AppBundle
import ContextUI
import UndoUI
import ChatControllerInteraction
import SafegramCore
import TextFormat
import ChatMessageItemView

// Safegram logic for the chat screen, called from one-line hooks in upstream files (see ios/SAFEGRAM_HOOKS.md):
// the chat's translation notices (rate limit, on-device only) and the message alphabet.

// MARK: - Translation notices

private var safegramTranslationNoticeObserverKey: UInt8 = 0

/// Removes the observer when the chat controller that owns it goes away.
private final class SafegramNotificationObserverHolder {
    private let token: NSObjectProtocol

    init(token: NSObjectProtocol) {
        self.token = token
    }

    deinit {
        NotificationCenter.default.removeObserver(self.token)
    }
}

/// When the last notice was shown, so that a run of failed batches shows it once.
private var safegramLastTranslationNoticeTime: Double = 0.0

/// Shows `.safegramTranslationNotice` (posted by TranslateUI's free translation) as a toast in `controller`, when it is
/// on screen; at most once a minute across chats.
func safegramInstallTranslationNoticeObserver(controller: ViewController, context: AccountContext) {
    safegramInstallAlphabetObserver(controller: controller)
    let token = NotificationCenter.default.addObserver(forName: .safegramTranslationNotice, object: nil, queue: .main, using: { [weak controller] notification in
        guard let controller = controller, controller.isViewLoaded, controller.view.window != nil else {
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        if now - safegramLastTranslationNoticeTime < 60.0 {
            return
        }
        safegramLastTranslationNoticeTime = now

        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let lang = presentationData.strings.baseLanguageCode
        let reason = notification.userInfo?[SafegramTranslationNotice.reasonKey] as? String
        let text: String
        if reason == SafegramTranslationNotice.reasonOnDeviceUnavailable {
            text = SafegramConfig.tr(
                uz: "Bu til juftligi uchun qurilmada tarjima mavjud emas. Uni iOS Sozlamalar ▸ Tarjima bo'limida yuklab oling yoki «Faqat qurilmada tarjima»ni o'chiring.",
                ru: "Для этой пары языков нет перевода на устройстве. Загрузите её в Настройки iOS ▸ Перевод или выключите «Только перевод на устройстве».",
                en: "On-device translation is not available for this language pair. Download it in iOS Settings ▸ Translate, or turn off \"On-Device Translation Only\".",
                lang: lang
            )
        } else {
            let minutes = max(1, (notification.userInfo?[SafegramTranslationNotice.retryMinutesKey] as? Int) ?? 1)
            text = SafegramConfig.tr(
                uz: "Tarjima vaqtincha cheklangan, \(minutes) daqiqadan so'ng qayta urinib ko'ring",
                ru: "Перевод временно ограничен, попробуйте снова через \(minutes) мин.",
                en: "Translation is temporarily limited, try again in \(minutes) min.",
                lang: lang
            )
        }
        controller.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
    })
    objc_setAssociatedObject(controller, &safegramTranslationNoticeObserverKey, SafegramNotificationObserverHolder(token: token), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
}

// MARK: - Message alphabet

private var safegramAlphabetObserverKey: UInt8 = 0

/// Lays the messages near the screen out again when the alphabet changes in the settings; the others are laid out in it
/// when they are scrolled to.
private func safegramInstallAlphabetObserver(controller: ViewController) {
    let token = NotificationCenter.default.addObserver(forName: .safegramMessageAlphabetUpdated, object: nil, queue: .main, using: { [weak controller] _ in
        guard let controller = controller as? ChatControllerImpl, controller.isNodeLoaded else {
            return
        }
        let historyNode = controller.chatDisplayNode.historyNode
        var messageIds: [EngineMessage.Id] = []
        historyNode.forEachItemNode { itemNode in
            if let itemNode = itemNode as? ChatMessageItemView, let item = itemNode.item {
                messageIds.append(item.message.id)
            }
        }
        for messageId in messageIds {
            historyNode.requestMessageUpdate(messageId)
        }
    })
    objc_setAssociatedObject(controller, &safegramAlphabetObserverKey, SafegramNotificationObserverHolder(token: token), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
}

/// "Show Original" of a message (or album) shown in another alphabet, and the way back.
func safegramAlphabetContextItem(messages: [EngineRawMessage], lang: String, controllerInteraction: ChatControllerInteraction) -> ContextMenuItem? {
    let alphabet = SafegramConfig.shared.messageAlphabet
    guard alphabet != .original, let firstMessage = messages.first else {
        return nil
    }
    let isOriginal = messages.contains(where: { SafegramAlphabetOriginals.shared.contains(safegramAlphabetId($0.id)) })
    if !isOriginal && !messages.contains(where: { alphabet.convert($0.text) != nil }) {
        return nil
    }
    let title: String
    if isOriginal {
        title = SafegramConfig.tr(uz: "Tanlangan alifboda ko'rsatish", ru: "Показать выбранным алфавитом", en: "Show in Chosen Alphabet", lang: lang)
    } else {
        title = SafegramConfig.tr(uz: "Aslini ko'rsatish", ru: "Показать оригинал", en: "Show Original", lang: lang)
    }
    return .action(ContextMenuActionItem(text: title, icon: { theme in
        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/FormatText"), color: theme.actionSheet.primaryTextColor)
    }, action: { _, f in
        for message in messages {
            SafegramAlphabetOriginals.shared.set(safegramAlphabetId(message.id), original: !isOriginal)
        }
        controllerInteraction.requestMessageUpdate(firstMessage.id, false, nil)
        f(.default)
    }))
}
