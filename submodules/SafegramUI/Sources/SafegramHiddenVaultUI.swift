import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import ItemListPeerItem
import TelegramStringFormatting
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

/// Emits once on subscription and again on every `.safegramHiddenChatsUpdated` (hide, unhide, unhide all), on the main
/// queue. The vault list and both chat list screens (`safegramRefreshingOnHiddenChatsUpdate` in ChatListUI) refresh on it.
public func safegramHiddenChatsUpdates() -> Signal<Void, NoError> {
    return Signal { subscriber in
        subscriber.putNext(Void())
        let observer = NotificationCenter.default.addObserver(forName: .safegramHiddenChatsUpdated, object: nil, queue: .main, using: { _ in
            subscriber.putNext(Void())
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

private enum SafegramVaultListSection: Int32 {
    case chats
}

/// One hidden chat as the vault lists it: what a chat list row shows (avatar, title, last message, date, unread count).
private struct SafegramVaultPeerRow: Equatable {
    let peer: EnginePeer
    let previewText: String
    let dateText: String
    let unreadCount: Int
}

private struct SafegramVaultRawRow {
    let peer: EnginePeer
    let topMessage: EngineMessage?
    let unreadCount: Int
}

private struct SafegramVaultListState: Equatable {
    var editing: Bool = false
    var peerIdWithRevealedOptions: EnginePeer.Id?
}

private final class SafegramVaultListArguments {
    let context: AccountContext
    let openPeer: (EnginePeer.Id) -> Void
    let unhidePeer: (EnginePeer.Id) -> Void
    let setPeerIdWithRevealedOptions: (EnginePeer.Id?, EnginePeer.Id?) -> Void

    init(
        context: AccountContext,
        openPeer: @escaping (EnginePeer.Id) -> Void,
        unhidePeer: @escaping (EnginePeer.Id) -> Void,
        setPeerIdWithRevealedOptions: @escaping (EnginePeer.Id?, EnginePeer.Id?) -> Void
    ) {
        self.context = context
        self.openPeer = openPeer
        self.unhidePeer = unhidePeer
        self.setPeerIdWithRevealedOptions = setPeerIdWithRevealedOptions
    }
}

private enum SafegramVaultListEntryId: Hashable {
    case header
    case emptyText
    case peer(EnginePeer.Id)
    case footer
}

private enum SafegramVaultListEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case emptyText(PresentationTheme, String)
    case peerRow(Int32, SafegramVaultPeerRow, ItemListPeerItemEditing, String)
    case footer(PresentationTheme, String)

    var section: ItemListSectionId { return SafegramVaultListSection.chats.rawValue }

    var stableId: SafegramVaultListEntryId {
        switch self {
        case .header: return .header
        case .emptyText: return .emptyText
        case let .peerRow(_, row, _, _): return .peer(row.peer.id)
        case .footer: return .footer
        }
    }

    private var sortIndex: Int32 {
        switch self {
        case .header: return 0
        case .emptyText: return 1
        case let .peerRow(index, _, _, _): return 100 + index
        case .footer: return Int32.max
        }
    }

    static func ==(lhs: SafegramVaultListEntry, rhs: SafegramVaultListEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(t1, s1), .header(t2, s2)): return t1 === t2 && s1 == s2
        case let (.emptyText(t1, s1), .emptyText(t2, s2)): return t1 === t2 && s1 == s2
        case let (.peerRow(i1, r1, e1, u1), .peerRow(i2, r2, e2, u2)): return i1 == i2 && r1 == r2 && e1 == e2 && u1 == u2
        case let (.footer(t1, s1), .footer(t2, s2)): return t1 === t2 && s1 == s2
        default: return false
        }
    }

    static func <(lhs: SafegramVaultListEntry, rhs: SafegramVaultListEntry) -> Bool {
        return lhs.sortIndex < rhs.sortIndex
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! SafegramVaultListArguments
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .emptyText(_, text), let .footer(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .peerRow(_, row, editing, unhideTitle):
            let peerId = row.peer.id
            let text: ItemListPeerItemText = row.previewText.isEmpty ? .none : .text(row.previewText, .secondary)
            let label: ItemListPeerItemLabel
            if row.unreadCount > 0 {
                label = .badge("\(row.unreadCount)")
            } else if !row.dateText.isEmpty {
                label = .text(row.dateText, .standard, nil, false)
            } else {
                label = .none
            }
            let revealOptions = ItemListPeerItemRevealOptions(options: [
                ItemListPeerItemRevealOption(type: .accent, title: unhideTitle, action: {
                    args.unhidePeer(peerId)
                })
            ])
            return ItemListPeerItem(
                presentationData: presentationData,
                dateTimeFormat: presentationData.dateTimeFormat,
                nameDisplayOrder: presentationData.nameDisplayOrder,
                context: args.context,
                peer: row.peer,
                presence: nil,
                text: text,
                label: label,
                editing: editing,
                revealOptions: revealOptions,
                switchValue: nil,
                enabled: true,
                selectable: true,
                sectionId: self.section,
                action: {
                    args.openPeer(peerId)
                },
                setPeerIdWithRevealedOptions: { previousId, id in
                    args.setPeerIdWithRevealedOptions(previousId, id)
                },
                removePeer: { id in
                    args.unhidePeer(id)
                }
            )
        }
    }
}

/// The chat list's preview line: the top message's text (media as "Photo", "Video", ...), prefixed with its author in
/// groups and channels.
private func safegramVaultPreviewText(context: AccountContext, presentationData: PresentationData, peer: EnginePeer, message: EngineMessage) -> String {
    let contentSettings = context.currentContentSettings.with { $0 }
    let (description, _, _) = descriptionStringForMessage(contentSettings: contentSettings, message: message, strings: presentationData.strings, nameDisplayOrder: presentationData.nameDisplayOrder, dateTimeFormat: presentationData.dateTimeFormat, accountPeerId: context.account.peerId)
    let text = description.string.replacingOccurrences(of: "\n", with: " ")
    if case .user = peer {
        return text
    }
    if let author = message.author, author.id != peer.id, author.id != context.account.peerId {
        return "\(author.compactDisplayTitle): \(text)"
    }
    return text
}

public func makeSafegramHiddenVaultController(
    context: AccountContext,
    vaultState: SafegramVaultState,
    openPeer: @escaping (EnginePeer.Id) -> Void
) -> ViewController {
    var dismissImpl: (() -> Void)?

    let initialState = SafegramVaultListState()
    let statePromise = ValuePromise(initialState, ignoreRepeated: true)
    let stateValue = Atomic(value: initialState)
    let updateState: ((SafegramVaultListState) -> SafegramVaultListState) -> Void = { f in
        statePromise.set(stateValue.modify { f($0) })
    }

    // The decoy vault is always empty. The real one follows the hidden set, so an unhidden chat leaves the list at once.
    let hiddenIdsSignal: Signal<[Int64], NoError>
    if vaultState == .unlockedReal {
        hiddenIdsSignal = safegramHiddenChatsUpdates()
        |> map { _ -> [Int64] in
            return Array(SafegramHiddenChatsManager.shared.hiddenPeerIds()).sorted()
        }
        |> distinctUntilChanged
    } else {
        hiddenIdsSignal = .single([])
    }

    let rowsSignal: Signal<[SafegramVaultRawRow], NoError> = hiddenIdsSignal
    |> mapToSignal { hiddenIds -> Signal<[SafegramVaultRawRow], NoError> in
        if hiddenIds.isEmpty {
            return .single([])
        }
        let peerIds = hiddenIds.map { EnginePeer.Id($0) }
        return context.engine.data.subscribe(
            EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }),
            EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Messages.TopMessage(id: $0) }),
            EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Messages.PeerUnreadCount(id: $0) })
        )
        |> map { peers, topMessages, unreadCounts -> [SafegramVaultRawRow] in
            var rows: [SafegramVaultRawRow] = []
            for peerId in peerIds {
                // A chat the local database does not know is not in the chat list either: nothing to show for it.
                guard let maybePeer = peers[peerId], let peer = maybePeer else {
                    continue
                }
                let topMessage: EngineMessage? = topMessages[peerId] ?? nil
                rows.append(SafegramVaultRawRow(peer: peer, topMessage: topMessage, unreadCount: unreadCounts[peerId] ?? 0))
            }
            // Newest first, like the chat list.
            return rows.enumerated().sorted { lhs, rhs in
                let lhsTimestamp = lhs.element.topMessage?.timestamp
                let rhsTimestamp = rhs.element.topMessage?.timestamp
                switch (lhsTimestamp, rhsTimestamp) {
                case let (lhsTimestamp?, rhsTimestamp?) where lhsTimestamp != rhsTimestamp:
                    return lhsTimestamp > rhsTimestamp
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return lhs.offset < rhs.offset
                }
            }.map { $0.element }
        }
    }

    let arguments = SafegramVaultListArguments(
        context: context,
        openPeer: { peerId in
            dismissImpl?()
            openPeer(peerId)
        },
        unhidePeer: { peerId in
            updateState { state in
                var state = state
                if state.peerIdWithRevealedOptions == peerId {
                    state.peerIdWithRevealedOptions = nil
                }
                return state
            }
            // Posts `.safegramHiddenChatsUpdated`: this list drops the row and the chat lists show the chat again.
            SafegramHiddenChatsManager.shared.setPeerHidden(peerId.toInt64(), hidden: false)
        },
        setPeerIdWithRevealedOptions: { peerId, fromPeerId in
            updateState { state in
                if (peerId == nil && fromPeerId == state.peerIdWithRevealedOptions) || (peerId != nil && fromPeerId == nil) {
                    var state = state
                    state.peerIdWithRevealedOptions = peerId
                    return state
                } else {
                    return state
                }
            }
        }
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, rowsSignal, statePromise.get())
    |> map { presentationData, rawRows, state -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let theme = presentationData.theme
        let now = Int32(Date().timeIntervalSince1970)
        let unhideTitle = SafegramConfig.tr(uz: "Yashirishdan chiqarish", ru: "Убрать из скрытых", en: "Unhide", lang: lang)

        var entries: [SafegramVaultListEntry] = [
            .header(theme, SafegramConfig.tr(uz: "YASHIRIN CHATLAR", ru: "СКРЫТЫЕ ЧАТЫ", en: "HIDDEN CHATS", lang: lang))
        ]
        if rawRows.isEmpty {
            entries.append(.emptyText(theme, SafegramConfig.tr(
                uz: "Hozircha yashirin chatlar yo'q.",
                ru: "Скрытых чатов пока нет.",
                en: "No hidden chats yet.",
                lang: lang
            )))
        } else {
            for (index, rawRow) in rawRows.enumerated() {
                var previewText = ""
                var dateText = ""
                if let message = rawRow.topMessage {
                    previewText = safegramVaultPreviewText(context: context, presentationData: presentationData, peer: rawRow.peer, message: message)
                    dateText = stringForRelativeTimestamp(strings: presentationData.strings, relativeTimestamp: message.timestamp, relativeTo: now, dateTimeFormat: presentationData.dateTimeFormat)
                }
                let row = SafegramVaultPeerRow(peer: rawRow.peer, previewText: previewText, dateText: dateText, unreadCount: rawRow.unreadCount)
                let editing = ItemListPeerItemEditing(editable: true, editing: state.editing, revealed: rawRow.peer.id == state.peerIdWithRevealedOptions)
                entries.append(.peerRow(Int32(index), row, editing, unhideTitle))
            }
            entries.append(.footer(theme, SafegramConfig.tr(
                uz: "Chatni yashirin chatlardan chiqarish uchun uni chapga suring.",
                ru: "Смахните чат влево, чтобы убрать его из скрытых.",
                en: "Swipe a chat to the left to unhide it.",
                lang: lang
            )))
        }

        var rightNavigationButton: ItemListNavigationButton?
        if !rawRows.isEmpty {
            if state.editing {
                rightNavigationButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Done), style: .bold, enabled: true, action: {
                    updateState { state in
                        var state = state
                        state.editing = false
                        return state
                    }
                })
            } else {
                rightNavigationButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Edit), style: .regular, enabled: true, action: {
                    updateState { state in
                        var state = state
                        state.editing = true
                        return state
                    }
                })
            }
        }

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(SafegramConfig.tr(uz: "🛡️ Yashirin Seyf", ru: "🛡️ Скрытый сейф", en: "🛡️ Hidden Vault", lang: lang)),
            leftNavigationButton: ItemListNavigationButton(content: .text(presentationData.strings.Common_Close), style: .regular, enabled: true, action: {
                SafegramHiddenChatsManager.shared.lockVault()
                dismissImpl?()
            }),
            rightNavigationButton: rightNavigationButton,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.navigationPresentation = .modal
    dismissImpl = { [weak controller] in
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
