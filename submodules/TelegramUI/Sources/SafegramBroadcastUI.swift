import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import PresentationDataUtils
import UndoUI
import SafegramCore

// Safegram: "send to all chats", the app side (the chats and the sending are TelegramCore's SafegramBroadcast.swift).
// A message's context menu offers it; after a confirmation the message goes to every private chat one by one, a few
// seconds apart, with a progress toast that can stop the run. It stops by itself when Telegram refuses three in a row
// (its flood limit; one refusal is that chat's privacy and is skipped). One run at a time, app-wide. Hook: ChatInterfaceStateContextMenus (see ios/SAFEGRAM_HOOKS.md).

/// Seconds between two chats: slow enough that Telegram does not take the run for spam.
private let safegramBroadcastInterval: Double = 4.0
/// The progress toast stays until the run ends (it is dismissed then).
private let safegramBroadcastToastTimeout: Double = 86400.0

final class SafegramBroadcastRunner {
    static let shared = SafegramBroadcastRunner()

    private(set) var isRunning = false
    private var stopped = false
    private var failedInRow = 0
    /// The reason for the last chat that refused, shown when the run stops.
    private var lastFailureText: String?
    private let disposable = MetaDisposable()
    private weak var toast: UndoOverlayController?

    /// Main queue.
    func start(context: AccountContext, messageIds: [EngineMessage.Id], targets: [EnginePeer.Id], lang: String) {
        guard !self.isRunning, !targets.isEmpty else {
            return
        }
        self.isRunning = true
        self.stopped = false
        self.failedInRow = 0
        self.lastFailureText = nil

        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let stopTitle = SafegramConfig.tr(uz: "To'xtatish", ru: "Остановить", en: "Stop", lang: lang)
        let toast = UndoOverlayController(
            presentationData: presentationData,
            content: .info(title: nil, text: self.progressText(sent: 0, total: targets.count, lang: lang), timeout: safegramBroadcastToastTimeout, customUndoText: stopTitle),
            elevatedLayout: false,
            animateInAsReplacement: false,
            action: { [weak self] action in
                if case .undo = action {
                    self?.stop()
                }
                return false
            }
        )
        self.toast = toast
        context.sharedContext.presentGlobalController(toast, nil)

        self.sendNext(context: context, messageIds: messageIds, targets: targets, index: 0, sent: 0, lang: lang)
    }

    func stop() {
        self.stopped = true
    }

    private func progressText(sent: Int, total: Int, lang: String) -> String {
        return SafegramConfig.tr(
            uz: "Barcha chatlarga yuborilmoqda: \(sent)/\(total)",
            ru: "Отправка во все чаты: \(sent)/\(total)",
            en: "Sending to all chats: \(sent)/\(total)",
            lang: lang
        )
    }

    private func sendNext(context: AccountContext, messageIds: [EngineMessage.Id], targets: [EnginePeer.Id], index: Int, sent: Int, lang: String) {
        if self.stopped || index >= targets.count {
            let text: String
            if index >= targets.count {
                text = SafegramConfig.tr(uz: "Tayyor: \(sent) ta chatga yuborildi.", ru: "Готово: отправлено в \(sent) чатов.", en: "Done: sent to \(sent) chats.", lang: lang)
            } else {
                text = SafegramConfig.tr(uz: "To'xtatildi: \(sent)/\(targets.count) ta chatga yuborildi.", ru: "Остановлено: отправлено в \(sent) из \(targets.count) чатов.", en: "Stopped: sent to \(sent) of \(targets.count) chats.", lang: lang)
            }
            self.finish(context: context, text: text)
            return
        }
        self.disposable.set((safegramBroadcastSend(account: context.account, messageIds: messageIds, to: targets[index])
        |> deliverOnMainQueue).start(next: { [weak self] result in
            guard let self else {
                return
            }
            // One chat can refuse (its privacy); several in a row is Telegram's flood limit, and the run stops.
            let failedInRow: Int
            let sentNow: Int
            var failureText: String?
            switch result {
            case let .failed(code):
                failedInRow = self.failedInRow + 1
                sentNow = sent
                failureText = safegramBroadcastErrorText(code: code, lang: lang) + (code.map { " (\($0))" } ?? "")
                self.lastFailureText = failureText
            case .sent:
                failedInRow = 0
                sentNow = sent + 1
            }
            self.failedInRow = failedInRow
            if failedInRow >= 3 {
                let reason = self.lastFailureText.map { "\n" + SafegramConfig.tr(uz: "Sabab: ", ru: "Причина: ", en: "Reason: ", lang: lang) + $0 } ?? ""
                self.finish(context: context, text: SafegramConfig.tr(
                    uz: "Yuborish to'xtadi: 3 ta chat ketma-ket rad etdi. \(sentNow)/\(targets.count) ta chatga yuborildi.",
                    ru: "Отправка остановлена: 3 чата подряд отклонили. Отправлено в \(sentNow) из \(targets.count) чатов.",
                    en: "Sending stopped: 3 chats in a row refused. Sent to \(sentNow) of \(targets.count) chats.",
                    lang: lang
                ) + reason)
                return
            }
            var progress = self.progressText(sent: sentNow, total: targets.count, lang: lang)
            if let failureText {
                progress += "\n" + SafegramConfig.tr(uz: "Bitta chatga ketmadi: ", ru: "В один чат не ушло: ", en: "One chat failed: ", lang: lang) + failureText
            }
            self.toast?.content = .info(title: nil, text: progress, timeout: safegramBroadcastToastTimeout, customUndoText: SafegramConfig.tr(uz: "To'xtatish", ru: "Остановить", en: "Stop", lang: lang))
            Queue.mainQueue().after(safegramBroadcastInterval, { [weak self] in
                self?.sendNext(context: context, messageIds: messageIds, targets: targets, index: index + 1, sent: sentNow, lang: lang)
            })
        }))
    }

    private func finish(context: AccountContext, text: String) {
        self.isRunning = false
        // The progress toast goes (it may be gone already: its stop button closes it), and the final word stays a
        // few seconds in a toast of its own, without the stop button.
        self.toast?.dismiss()
        self.toast = nil
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: 10.0, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), nil)
    }
}

/// The context menu's "Send to all chats": counts the chats, asks, then starts the run.
func safegramConfirmBroadcast(context: AccountContext, messageIds: [EngineMessage.Id], present: @escaping (ViewController) -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    if SafegramBroadcastRunner.shared.isRunning {
        present(textAlertController(
            context: context,
            title: nil,
            text: SafegramConfig.tr(uz: "Yuborish allaqachon davom etmoqda.", ru: "Отправка уже идёт.", en: "Sending is already in progress.", lang: lang),
            actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]
        ))
        return
    }
    let _ = (safegramBroadcastTargets(account: context.account)
    |> deliverOnMainQueue).start(next: { targets in
        if targets.isEmpty {
            present(textAlertController(
                context: context,
                title: nil,
                text: SafegramConfig.tr(uz: "Yuborish uchun shaxsiy chat topilmadi.", ru: "Не найдено личных чатов для отправки.", en: "No private chats to send to.", lang: lang),
                actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]
            ))
            return
        }
        let minutes = max(1, Int((Double(targets.count) * (safegramBroadcastInterval + 1.0) / 60.0).rounded(.up)))
        present(textAlertController(
            context: context,
            title: SafegramConfig.tr(uz: "Barcha chatlarga yuborish", ru: "Отправить во все чаты", en: "Send to All Chats", lang: lang),
            text: SafegramConfig.tr(
                uz: "Xabar yozishgan \(targets.count) ta shaxsiy chatingizga nusxa sifatida yuboriladi (botlar, kanallar va guruhlarga emas). Telegram spam deb hisoblamasligi uchun har bir necha soniyada bittadan yuboriladi: taxminan \(minutes) daqiqa. Istalgan vaqtda to'xtatishingiz mumkin.",
                ru: "Сообщение будет отправлено копией в \(targets.count) личных чатов, где вы переписывались (не ботам, не в каналы и группы). Чтобы Telegram не счёл это спамом, по одному раз в несколько секунд: примерно \(minutes) мин. Можно остановить в любой момент.",
                en: "The message will be sent as a copy to the \(targets.count) private chats you've talked in (not bots, channels or groups). To keep Telegram from taking it for spam, it goes one chat every few seconds: about \(minutes) min. You can stop at any time.",
                lang: lang
            ),
            actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: SafegramConfig.tr(uz: "Yuborish", ru: "Отправить", en: "Send", lang: lang), action: {
                    SafegramBroadcastRunner.shared.start(context: context, messageIds: messageIds, targets: targets, lang: lang)
                })
            ]
        ))
    })
}
