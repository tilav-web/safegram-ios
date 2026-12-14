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
import SettingsUI

// Safegram: login alerts, the app side (the check and the message are TelegramCore's SafegramLoginAlerts.swift).
// `SafegramLoginWatcher` checks every logged-in account for new logins at launch, when Telegram's "new login" message
// or an unconfirmed session arrives, and whenever the app comes to the foreground. `safegramHandleServiceChatCallback`
// runs the alert's buttons in the service chat (stop or confirm a session, turn on two-step verification). Hooks: AppDelegate's account monitor and ChatController's
// `requestMessageActionCallback` (see ios/SAFEGRAM_HOOKS.md).

final class SafegramLoginWatcher {
    static let shared = SafegramLoginWatcher()

    private var watched: [Int64: (account: Account, disposable: Disposable)] = [:]
    private var foregroundObserver: NSObjectProtocol?

    /// Follows the logged-in accounts. Main queue.
    func update(contexts: [AccountContext]) {
        if self.foregroundObserver == nil {
            self.foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.checkAll()
            })
        }

        let ids = Set(contexts.map { $0.account.peerId.toInt64() })
        for (id, entry) in self.watched where !ids.contains(id) {
            entry.disposable.dispose()
            self.watched[id] = nil
        }
        for context in contexts {
            let account = context.account
            let id = account.peerId.toInt64()
            if let current = self.watched[id], current.account === account {
                continue
            }
            self.watched[id]?.disposable.dispose()
            // A new trigger cancels the wait of the previous one, so a burst (the 777000 message and the session
            // review arrive together) leads to one check, two seconds after the last of them.
            let disposable = (safegramLoginAlertTriggers(account: account)
            |> mapToSignal { _ -> Signal<Void, NoError> in
                return (Signal<Void, NoError>.single(Void()) |> delay(2.0, queue: Queue.mainQueue()))
                |> mapToSignal { _ -> Signal<Void, NoError> in
                    return safegramCheckNewLogins(account: account)
                }
            }).start()
            self.watched[id] = (account, disposable)
        }
    }

    private func checkAll() {
        for (_, entry) in self.watched {
            let _ = safegramCheckNewLogins(account: entry.account).start()
        }
    }
}

/// Runs a button of a message in the Safegram service chat (888000). Returns false for any other chat, which then
/// goes on as usual; true for every callback in the service chat, since it has no bot on Telegram's side to send it to.
func safegramHandleServiceChatCallback(context: AccountContext, messageId: EngineMessage.Id, data: Data?, present: @escaping (ViewController) -> Void, push: @escaping (ViewController) -> Void) -> Bool {
    guard messageId.peerId == safegramServicePeerId else {
        return false
    }
    guard let data = data, let action = safegramParseLoginAlertCallback(data) else {
        return true
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let account = context.account

    let showToast: (String) -> Void = { text in
        present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }))
    }
    let resolveIfGone: (Int64, @escaping () -> Void) -> Void = { hash, otherwise in
        let _ = (safegramSessionExists(account: account, hash: hash)
        |> deliverOnMainQueue).start(next: { exists in
            if exists {
                otherwise()
            } else {
                let _ = safegramResolveLoginAlert(account: account, messageId: messageId, resolution: .gone).start()
            }
        })
    }

    switch action {
    case let .terminate(hash):
        let terminate: () -> Void = {
            let _ = (context.engine.privacy.terminateAnotherSession(id: hash)
            |> deliverOnMainQueue).start(error: { error in
                switch error {
                case .freshReset:
                    present(textAlertController(
                        context: context,
                        title: SafegramConfig.tr(uz: "Hozircha chiqarib bo'lmaydi", ru: "Пока нельзя завершить", en: "Can't Terminate Yet", lang: lang),
                        text: SafegramConfig.tr(
                            uz: "Bu telefonda Telegram'ga kirganingizga hali 24 soat bo'lmadi. Telegram bunday holatda boshqa qurilmalarni chiqarishga ruxsat bermaydi. Ikki bosqichli parolni yoqing va 24 soatdan keyin qayta urinib ko'ring.",
                            ru: "С момента входа в Telegram на этом телефоне ещё не прошло 24 часа. В таком случае Telegram не позволяет завершать другие сеансы. Включите двухэтапную аутентификацию и повторите через 24 часа.",
                            en: "You logged into Telegram on this phone less than 24 hours ago, and Telegram doesn't allow terminating other sessions until then. Turn on two-step verification and try again after 24 hours.",
                            lang: lang
                        ),
                        actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]
                    ))
                case .generic:
                    resolveIfGone(hash, {
                        showToast(SafegramConfig.tr(uz: "Qurilmani chiqarib bo'lmadi. Qayta urinib ko'ring.", ru: "Не удалось завершить сеанс. Попробуйте ещё раз.", en: "Couldn't terminate the session. Try again.", lang: lang))
                    })
                }
            }, completed: {
                let _ = safegramResolveLoginAlert(account: account, messageId: messageId, resolution: .terminated).start()
                showToast(SafegramConfig.tr(uz: "Qurilma profilingizdan chiqarib yuborildi.", ru: "Устройство выведено из аккаунта.", en: "The device was logged out of your account.", lang: lang))
            })
        }
        present(textAlertController(
            context: context,
            title: SafegramConfig.tr(uz: "Qurilmani chiqarib yuborasizmi?", ru: "Завершить сеанс устройства?", en: "Terminate this session?", lang: lang),
            text: SafegramConfig.tr(uz: "Bu qurilma profilingizdan darhol chiqariladi.", ru: "Устройство сразу выйдет из вашего аккаунта.", en: "The device will be logged out of your account right away.", lang: lang),
            actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: SafegramConfig.tr(uz: "Chiqarib yuborish", ru: "Завершить", en: "Terminate", lang: lang), action: terminate)
            ]
        ))
    case let .confirm(hash):
        resolveIfGone(hash, {
            let _ = context.engine.privacy.confirmNewSessionReview(id: hash).start()
            let _ = safegramResolveLoginAlert(account: account, messageId: messageId, resolution: .confirmed).start()
        })
    case .setupPassword:
        // The two-step verification screen: its intro when there is no password yet, the password's settings once
        // there is one (it was set since the alert, here or on another device).
        push(twoStepVerificationUnlockSettingsController(context: context, mode: .access(intro: true, data: nil)))
    }
    return true
}
