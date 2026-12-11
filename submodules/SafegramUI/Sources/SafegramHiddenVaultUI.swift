import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import AccountContext
import SafegramCore

// MARK: - Hidden Chats Vault Settings Controller (Passcode, Decoy, Face ID, Notification Modes)

private enum SafegramHiddenSettingsSection: Int32 {
    case passcodes
    case notifications
    case dangerZone
}

private enum SafegramHiddenSettingsEntry: ItemListNodeEntry {
    case passcodesHeader(PresentationTheme, String)
    case realPasscode(PresentationTheme, String, String)
    case decoyPasscode(PresentationTheme, String, String)
    case autoLock(PresentationTheme, String, Bool)
    case passcodesInfo(PresentationTheme, String)

    case notificationsHeader(PresentationTheme, String)
    case notificationMode(PresentationTheme, String, String)
    case disguisedText(PresentationTheme, String, String)

    case dangerHeader(PresentationTheme, String)
    case unhideAll(PresentationTheme, String)

    var section: ItemListSectionId {
        switch self {
        case .passcodesHeader, .realPasscode, .decoyPasscode, .autoLock, .passcodesInfo:
            return SafegramHiddenSettingsSection.passcodes.rawValue
        case .notificationsHeader, .notificationMode, .disguisedText:
            return SafegramHiddenSettingsSection.notifications.rawValue
        case .dangerHeader, .unhideAll:
            return SafegramHiddenSettingsSection.dangerZone.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .passcodesHeader: return 1
        case .realPasscode: return 2
        case .decoyPasscode: return 3
        case .autoLock: return 4
        case .passcodesInfo: return 5
        case .notificationsHeader: return 10
        case .notificationMode: return 11
        case .disguisedText: return 12
        case .dangerHeader: return 20
        case .unhideAll: return 21
        }
    }

    static func ==(lhs: SafegramHiddenSettingsEntry, rhs: SafegramHiddenSettingsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.passcodesHeader(t1, s1), .passcodesHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.realPasscode(t1, a1, b1), .realPasscode(t2, a2, b2)): return t1 === t2 && a1 == a2 && b1 == b2
        case let (.decoyPasscode(t1, a1, b1), .decoyPasscode(t2, a2, b2)): return t1 === t2 && a1 == a2 && b1 == b2
        case let (.autoLock(t1, s1, b1), .autoLock(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.passcodesInfo(t1, s1), .passcodesInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.notificationsHeader(t1, s1), .notificationsHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.notificationMode(t1, a1, b1), .notificationMode(t2, a2, b2)): return t1 === t2 && a1 == a2 && b1 == b2
        case let (.disguisedText(t1, a1, b1), .disguisedText(t2, a2, b2)): return t1 === t2 && a1 == a2 && b1 == b2
        case let (.dangerHeader(t1, s1), .dangerHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.unhideAll(t1, s1), .unhideAll(t2, s2)): return t1 === t2 && s1 == s2
        default: return false
        }
    }

    static func <(lhs: SafegramHiddenSettingsEntry, rhs: SafegramHiddenSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! SafegramHiddenSettingsArguments
        switch self {
        case let .passcodesHeader(_, text), let .notificationsHeader(_, text), let .dangerHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .realPasscode(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                args.editRealPasscode()
            })
        case let .decoyPasscode(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                args.editDecoyPasscode()
            })
        case let .autoLock(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                args.toggleAutoLock(v)
            })
        case let .passcodesInfo(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .notificationMode(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                args.chooseNotificationMode()
            })
        case let .disguisedText(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                args.editDisguisedText()
            })
        case let .unhideAll(_, title):
            return ItemListActionItem(presentationData: presentationData, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                args.unhideAll()
            })
        }
    }
}

private final class SafegramHiddenSettingsArguments {
    let editRealPasscode: () -> Void
    let editDecoyPasscode: () -> Void
    let toggleAutoLock: (Bool) -> Void
    let chooseNotificationMode: () -> Void
    let editDisguisedText: () -> Void
    let unhideAll: () -> Void

    init(
        editRealPasscode: @escaping () -> Void,
        editDecoyPasscode: @escaping () -> Void,
        toggleAutoLock: @escaping (Bool) -> Void,
        chooseNotificationMode: @escaping () -> Void,
        editDisguisedText: @escaping () -> Void,
        unhideAll: @escaping () -> Void
    ) {
        self.editRealPasscode = editRealPasscode
        self.editDecoyPasscode = editDecoyPasscode
        self.toggleAutoLock = toggleAutoLock
        self.chooseNotificationMode = chooseNotificationMode
        self.editDisguisedText = editDisguisedText
        self.unhideAll = unhideAll
    }
}

private func presentNativeTextPrompt(
    from hostController: UIViewController?,
    title: String,
    message: String,
    placeholder: String,
    isSecure: Bool,
    initialText: String? = nil,
    onConfirm: @escaping (String) -> Void
) {
    let alert = makeNativeTextPrompt(title: title, message: message, placeholder: placeholder, isSecure: isSecure, initialText: initialText, onConfirm: onConfirm)
    hostController?.present(alert, animated: true, completion: nil)
}

private func makeNativeTextPrompt(
    title: String,
    message: String,
    placeholder: String,
    isSecure: Bool,
    initialText: String?,
    onConfirm: @escaping (String) -> Void
) -> UIAlertController {
    let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
    alert.addTextField { tf in
        tf.placeholder = placeholder
        tf.isSecureTextEntry = isSecure
        tf.text = initialText
    }
    alert.addAction(UIAlertAction(title: SafegramConfig.tr(uz: "Bekor qilish", ru: "Отмена", en: "Cancel"), style: .cancel, handler: nil))
    alert.addAction(UIAlertAction(title: "OK", style: .default, handler: { _ in
        let val = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !val.isEmpty {
            onConfirm(val)
        }
    }))
    return alert
}

public func makeSafegramHiddenSettingsController(
    context: AccountContext,
    onUpdated: @escaping () -> Void = {}
) -> ViewController {
    let revisionPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    var rev = 0
    let bump: () -> Void = {
        rev += 1
        revisionPromise.set(rev)
        onUpdated()
    }

    var presentImpl: ((ViewController) -> Void)?
    var hostViewControllerImpl: (() -> UIViewController?)?
    var dismissImpl: (() -> Void)?

    let args = SafegramHiddenSettingsArguments(
        editRealPasscode: {
            let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
            presentNativeTextPrompt(
                from: hostViewControllerImpl?(),
                title: SafegramConfig.tr(uz: "Asosiy Seyf Paroli", ru: "Основной код сейфа", en: "Vault Passcode", lang: lang),
                message: SafegramConfig.tr(uz: "Kamida 4 belgi kiriting. Yashirin chatlarni ochishda shu parol so'raladi:", ru: "Введите минимум 4 символа. Этот пароль запрашивается при открытии скрытых чатов:", en: "Enter at least 4 characters. You will be asked for it when opening Hidden Chats:", lang: lang),
                placeholder: SafegramConfig.tr(uz: "Kamida 4 belgi", ru: "Минимум 4 символа", en: "4-64 chars", lang: lang),
                isSecure: true
            ) { code in
                if code.count >= 4 {
                    SafegramHiddenChatsManager.shared.setupPasscode(code)
                    bump()
                }
            }
        },
        editDecoyPasscode: {
            let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
            presentNativeTextPrompt(
                from: hostViewControllerImpl?(),
                title: SafegramConfig.tr(uz: "Soxta Parol (Decoy)", ru: "Ложный пароль (Decoy)", en: "Decoy Passcode", lang: lang),
                message: SafegramConfig.tr(uz: "Asosiy paroldan farqli parol kiriting. Majburlashda bo'sh seyf ochiladi:", ru: "Введите пароль, отличный от основного. При принуждении откроет пустой сейф:", en: "Enter a passcode different from your real one to open an empty decoy vault:", lang: lang),
                placeholder: SafegramConfig.tr(uz: "Soxta parol", ru: "Ложный пароль", en: "Decoy code", lang: lang),
                isSecure: true
            ) { code in
                if code.count >= 4 {
                    _ = SafegramHiddenChatsManager.shared.setupDecoyPasscode(code)
                    bump()
                }
            }
        },
        toggleAutoLock: { v in
            SafegramHiddenChatsManager.shared.isAutoLockOnBackgroundEnabled = v
            bump()
        },
        chooseNotificationMode: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let lang = presentationData.strings.baseLanguageCode
            let sheet = ActionSheetController(presentationData: presentationData)
            let modes: [(SafegramHiddenNotificationMode, String)] = [
                (.silent, SafegramConfig.tr(uz: "Mutlaqo ovozsiz", ru: "Полностью беззвучно", en: "Completely Silent", lang: lang)),
                (.disguised, SafegramConfig.tr(uz: "Chalg'ituvchi matn (Niqoblangan)", ru: "Маскированный текст", en: "Disguised System Text", lang: lang)),
                (.hiddenPreview, SafegramConfig.tr(uz: "Yashirin matn (Yangi xabar)", ru: "Скрытый текст (Новое сообщение)", en: "Hidden Preview (New message)", lang: lang))
            ]
            let items = modes.map { mode, label in
                ActionSheetButtonItem(title: label, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    SafegramHiddenChatsManager.shared.notificationMode = mode
                    bump()
                })
            }
            sheet.setItemGroups([
                ActionSheetItemGroup(items: items),
                ActionSheetItemGroup(items: [
                    ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                        sheet?.dismissAnimated()
                    })
                ])
            ])
            presentImpl?(sheet)
        },
        editDisguisedText: {
            let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
            presentNativeTextPrompt(
                from: hostViewControllerImpl?(),
                title: SafegramConfig.tr(uz: "Niqoblangan bildirishnoma matni", ru: "Текст маскированного уведомления", en: "Disguised Notification Body", lang: lang),
                message: SafegramConfig.tr(uz: "Yashirin chatdan xabar kelganda chiqadigan neytral yozuv:", ru: "Нейтральный текст при сообщении из скрытого чата:", en: "Neutral text shown when a hidden chat receives a message:", lang: lang),
                placeholder: SafegramConfig.tr(uz: "Sinxronizatsiya yakunlandi", ru: "Синхронизация завершена", en: "Sync completed", lang: lang),
                isSecure: false,
                initialText: SafegramHiddenChatsManager.shared.disguisedNotificationBody
            ) { text in
                SafegramHiddenChatsManager.shared.disguisedNotificationBody = text
                bump()
            }
        },
        unhideAll: {
            SafegramHiddenChatsManager.shared.unhideAllPeers()
            bump()
        }
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, revisionPromise.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let theme = presentationData.theme
        let mgr = SafegramHiddenChatsManager.shared
        var entries: [SafegramHiddenSettingsEntry] = []

        entries.append(.passcodesHeader(theme, SafegramConfig.tr(uz: "YASHIRIN CHATLAR SEYFI", ru: "СЕЙФ СКРЫТЫХ ЧАТОВ", en: "HIDDEN CHATS VAULT", lang: lang)))
        entries.append(.realPasscode(
            theme,
            SafegramConfig.tr(uz: "Asosiy parol", ru: "Основной пароль", en: "Vault Passcode", lang: lang),
            mgr.isPasscodeConfigured ? SafegramConfig.tr(uz: "O'rnatilgan", ru: "Установлен", en: "Set", lang: lang) : SafegramConfig.tr(uz: "O'rnatilmagan", ru: "Не задан", en: "Not set", lang: lang)
        ))
        entries.append(.decoyPasscode(
            theme,
            SafegramConfig.tr(uz: "Soxta parol (Decoy)", ru: "Ложный пароль (Decoy)", en: "Decoy Passcode", lang: lang),
            mgr.isDecoyPasscodeConfigured ? SafegramConfig.tr(uz: "Yoqilgan", ru: "Включён", en: "Enabled", lang: lang) : SafegramConfig.tr(uz: "O'chirilgan", ru: "Выключен", en: "Off", lang: lang)
        ))
        entries.append(.autoLock(
            theme,
            SafegramConfig.tr(uz: "Ilovadan chiqqanda darhol qulflash", ru: "Мгновенная блокировка при выходе", en: "Instant Auto-Lock on Background", lang: lang),
            mgr.isAutoLockOnBackgroundEnabled
        ))
        entries.append(.passcodesInfo(theme, SafegramConfig.tr(
            uz: "Chatni yashirish uchun chatlar ro'yxatida uning ustiga bosib turing. Yashirin chatlarni ochish: Safegram sozlamalari → «Yashirin chatlar» yoki pastdagi «Chatlar» tugmasini bosib turing.",
            ru: "Чтобы скрыть чат, удерживайте его в списке чатов. Открыть скрытые чаты: Настройки Safegram → «Скрытые чаты» или удерживайте кнопку «Чаты» внизу.",
            en: "Long-press any chat in the chat list to hide it. To open Hidden Chats: Safegram Settings → \"Hidden Chats\", or press and hold the \"Chats\" tab at the bottom.",
            lang: lang
        )))

        entries.append(.notificationsHeader(theme, SafegramConfig.tr(uz: "BILDIRISHNOMA NIQOBLASH", ru: "МАСКИРОВКА УВЕДОМЛЕНИЙ", en: "NOTIFICATION PRIVACY", lang: lang)))
        let notifyLabel: String
        switch mgr.notificationMode {
        case .silent: notifyLabel = SafegramConfig.tr(uz: "Ovozsiz", ru: "Без звука", en: "Silent", lang: lang)
        case .disguised: notifyLabel = SafegramConfig.tr(uz: "Niqoblangan", ru: "Маскировка", en: "Disguised", lang: lang)
        case .hiddenPreview: notifyLabel = SafegramConfig.tr(uz: "Yangi xabar", ru: "Новое сообщение", en: "Hidden Preview", lang: lang)
        }
        entries.append(.notificationMode(theme, SafegramConfig.tr(uz: "Bildirishnoma rejimi", ru: "Режим уведомлений", en: "Notification Mode", lang: lang), notifyLabel))
        if mgr.notificationMode == .disguised {
            entries.append(.disguisedText(theme, SafegramConfig.tr(uz: "Niqob matni", ru: "Текст маскировки", en: "Disguised Text", lang: lang), mgr.disguisedNotificationBody))
        }

        if !mgr.isDecoyModeActive {
            let count = mgr.hiddenPeerIds().count
            if count > 0 {
                entries.append(.dangerHeader(theme, SafegramConfig.tr(uz: "BOSHQARUV", ru: "УПРАВЛЕНИЕ", en: "MANAGEMENT", lang: lang)))
                entries.append(.unhideAll(theme, SafegramConfig.tr(uz: "Barcha yashirin chatlarni chiqarish (\(count))", ru: "Показать все скрытые чаты (\(count))", en: "Unhide All Hidden Chats (\(count))", lang: lang)))
            }
        }

        let state = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(SafegramConfig.tr(uz: "Yashirin Seyf", ru: "Скрытый сейф", en: "Hidden Vault", lang: lang)),
            leftNavigationButton: ItemListNavigationButton(content: .text(presentationData.strings.Common_Done), style: .bold, enabled: true, action: {
                dismissImpl?()
            }),
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks
        )
        return (state, (listState, args))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.navigationPresentation = .modal
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    hostViewControllerImpl = { [weak controller] in
        return controller
    }
    dismissImpl = { [weak controller] in
        controller?.dismiss()
    }
    return controller
}

// MARK: - Hidden Chats Vault List Controller (Supports Authentic Empty Decoy Mode)

private enum SafegramVaultListSection: Int32 {
    case chats
}

private enum SafegramVaultListEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case emptyText(PresentationTheme, String)
    case peerRow(Int32, PresentationTheme, Int64, String)

    var section: ItemListSectionId { return SafegramVaultListSection.chats.rawValue }

    var stableId: Int32 {
        switch self {
        case .header: return 1
        case .emptyText: return 2
        case let .peerRow(idx, _, _, _): return 100 + idx
        }
    }

    static func ==(lhs: SafegramVaultListEntry, rhs: SafegramVaultListEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(t1, s1), .header(t2, s2)): return t1 === t2 && s1 == s2
        case let (.emptyText(t1, s1), .emptyText(t2, s2)): return t1 === t2 && s1 == s2
        case let (.peerRow(i1, t1, p1, n1), .peerRow(i2, t2, p2, n2)): return i1 == i2 && t1 === t2 && p1 == p2 && n1 == n2
        default: return false
        }
    }

    static func <(lhs: SafegramVaultListEntry, rhs: SafegramVaultListEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let onSelectPeer = arguments as! (Int64) -> Void
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .emptyText(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .peerRow(_, _, peerIdInt64, title):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                onSelectPeer(peerIdInt64)
            })
        }
    }
}

public func makeSafegramHiddenVaultController(
    context: AccountContext,
    vaultState: SafegramVaultState,
    openPeer: @escaping (EnginePeer.Id) -> Void
) -> ViewController {
    let revisionPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    var rev = 0
    var dismissImpl: (() -> Void)?

    let hiddenIds: [Int64] = (vaultState == .unlockedReal) ? Array(SafegramHiddenChatsManager.shared.hiddenPeerIds()).sorted() : []
    let peersSignal: Signal<[(Int64, String)], NoError>
    if hiddenIds.isEmpty {
        peersSignal = .single([])
    } else {
        peersSignal = context.engine.data.get(
            EngineDataMap(hiddenIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) })
        )
        |> map { peerMap -> [(Int64, String)] in
            var rows: [(Int64, String)] = []
            for raw in hiddenIds {
                let pid = EnginePeer.Id(raw)
                if let maybePeer = peerMap[pid], let peer = maybePeer {
                    rows.append((raw, peer.compactDisplayTitle))
                } else {
                    rows.append((raw, "Chat #\(pid.id._internalGetInt64Value())"))
                }
            }
            return rows
        }
    }

    let onSelectPeer: (Int64) -> Void = { peerIdInt64 in
        dismissImpl?()
        openPeer(EnginePeer.Id(peerIdInt64))
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, peersSignal, revisionPromise.get())
    |> map { presentationData, peerRows, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let theme = presentationData.theme
        var entries: [SafegramVaultListEntry] = [
            .header(theme, SafegramConfig.tr(uz: "YASHIRIN CHATLAR", ru: "СКРЫТЫЕ ЧАТЫ", en: "HIDDEN CHATS", lang: lang))
        ]
        if peerRows.isEmpty {
            entries.append(.emptyText(theme, SafegramConfig.tr(
                uz: "Hozircha yashirin chatlar yo'q.",
                ru: "Скрытых чатов пока нет.",
                en: "No hidden chats yet.",
                lang: lang
            )))
        } else {
            for (idx, row) in peerRows.enumerated() {
                entries.append(.peerRow(Int32(idx), theme, row.0, row.1))
            }
        }

        let state = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(SafegramConfig.tr(uz: "🛡️ Yashirin Seyf", ru: "🛡️ Скрытый сейф", en: "🛡️ Hidden Vault", lang: lang)),
            leftNavigationButton: ItemListNavigationButton(content: .text(presentationData.strings.Common_Close), style: .regular, enabled: true, action: {
                SafegramHiddenChatsManager.shared.lockVault()
                dismissImpl?()
            }),
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks
        )
        return (state, (listState, onSelectPeer))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.navigationPresentation = .modal
    dismissImpl = { [weak controller] in
        rev += 1
        revisionPromise.set(rev)
        controller?.dismiss()
    }
    return controller
}

// MARK: - Hidden Chats entry point (Safegram settings row, Chats tab long-press menu)

private func safegramVaultLockoutMessage(lang: String) -> String? {
    let seconds = Int(ceil(SafegramHiddenChatsManager.shared.remainingLockoutSeconds()))
    guard seconds > 0 else {
        return nil
    }
    return SafegramConfig.tr(
        uz: "Juda ko'p noto'g'ri urinish. \(seconds) soniyadan keyin qayta urinib ko'ring.",
        ru: "Слишком много неверных попыток. Повторите через \(seconds) с.",
        en: "Too many wrong attempts. Try again in \(seconds) s.",
        lang: lang
    )
}

/// The documented way into the hidden chats (App Store guideline 2.3.1: no hidden triggers): the "Hidden Chats" row of
/// the Safegram settings and the "Hidden Chats" item of the Chats tab's long-press menu both call this.
/// - No vault passcode yet: opens the vault settings, where it is set up.
/// - Otherwise Face ID / Touch ID, falling back to the passcode prompt. While a decoy passcode is set, biometrics are
///   skipped: the prompt, which takes either the real or the decoy passcode, stays the only way in, so the decoy keeps
///   working.
public func openSafegramHiddenChats(context: AccountContext, navigationController: NavigationController?, onUpdated: @escaping () -> Void = {}) {
    guard let navigationController else {
        return
    }
    let manager = SafegramHiddenChatsManager.shared
    if !manager.isPasscodeConfigured {
        navigationController.pushViewController(makeSafegramHiddenSettingsController(context: context, onUpdated: onUpdated))
        return
    }

    let openVault: (SafegramVaultState) -> Void = { [weak navigationController] vaultState in
        guard let navigationController, vaultState != .locked else {
            return
        }
        let vaultController = makeSafegramHiddenVaultController(context: context, vaultState: vaultState, openPeer: { [weak navigationController] peerId in
            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
            |> deliverOnMainQueue).startStandalone(next: { peer in
                guard let navigationController, let peer else {
                    return
                }
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
            })
        })
        navigationController.pushViewController(vaultController)
    }

    let askPasscode: () -> Void = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let lang = presentationData.strings.baseLanguageCode
        let showError: (String) -> Void = { text in
            context.sharedContext.mainWindow?.present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), on: .root)
        }
        if let lockoutText = safegramVaultLockoutMessage(lang: lang) {
            showError(lockoutText)
            return
        }
        let prompt = makeNativeTextPrompt(
            title: SafegramConfig.tr(uz: "Yashirin chatlar", ru: "Скрытые чаты", en: "Hidden Chats", lang: lang),
            message: SafegramConfig.tr(uz: "Seyf parolini kiriting:", ru: "Введите пароль сейфа:", en: "Enter your vault passcode:", lang: lang),
            placeholder: SafegramConfig.tr(uz: "Parol", ru: "Пароль", en: "Passcode", lang: lang),
            isSecure: true,
            initialText: nil,
            onConfirm: { code in
                let vaultState = manager.evaluatePasscode(code)
                if vaultState != .locked {
                    openVault(vaultState)
                } else {
                    showError(safegramVaultLockoutMessage(lang: lang) ?? SafegramConfig.tr(uz: "Parol noto'g'ri.", ru: "Неверный пароль.", en: "Wrong passcode.", lang: lang))
                }
            }
        )
        context.sharedContext.applicationBindings.presentNativeController(prompt)
    }

    if manager.isDecoyPasscodeConfigured {
        askPasscode()
    } else {
        let lang = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
        manager.authenticateWithBiometrics(reason: SafegramConfig.tr(uz: "Yashirin chatlarni ochish", ru: "Открыть скрытые чаты", en: "Open Hidden Chats", lang: lang), completion: { success in
            if success {
                openVault(.unlockedReal)
            } else {
                askPasscode()
            }
        })
    }
}
