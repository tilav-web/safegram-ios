import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import SafegramCore
import SafegramUI
import TelegramPresentationData
import UndoUI
import ChatListFilterTabContainerNode
import AccountContext
import ContextUI
import AppBundle

// Safegram logic called from ChatListController.swift. Moved out of the upstream file verbatim
// (see ios/SAFEGRAM_HOOKS.md).

/// The archive's built-in folder tabs (ids -201...-204: personal, groups, channels, bots) and their filters,
/// titled in the app language (uz / ru / else en). Each list starts with "All".
func safegramArchiveFolderTabs(languageCode: String) -> ([ChatListFilterTabEntry], [ChatListContainerNodeFilter]) {
    let langCode = languageCode.lowercased()
    let archiveSpecs: [(Int32, String, ChatListFilterPeerCategories)]
    if langCode.hasPrefix("uz") {
        archiveSpecs = [
            (-201, "Shaxsiy", [.contacts, .nonContacts]),
            (-202, "Guruhlar", [.groups]),
            (-203, "Kanallar", [.channels]),
            (-204, "Botlar", [.bots])
        ]
    } else if langCode.hasPrefix("ru") {
        archiveSpecs = [
            (-201, "Личные", [.contacts, .nonContacts]),
            (-202, "Группы", [.groups]),
            (-203, "Каналы", [.channels]),
            (-204, "Боты", [.bots])
        ]
    } else {
        archiveSpecs = [
            (-201, "Personal", [.contacts, .nonContacts]),
            (-202, "Groups", [.groups]),
            (-203, "Channels", [.channels]),
            (-204, "Bots", [.bots])
        ]
    }
    var resolvedItems: [ChatListFilterTabEntry] = [.all(unreadCount: 0)]
    var archiveFilters: [ChatListContainerNodeFilter] = [.all]
    for (aid, name, cats) in archiveSpecs {
        let title = ChatFolderTitle(text: name, entities: [], enableAnimations: false)
        resolvedItems.append(.filter(id: aid, text: title, unread: ChatListFilterTabEntryUnreadCount(value: 0, hasUnmuted: false)))
        let data = ChatListFilterData(
            isShared: false,
            hasSharedLinks: false,
            categories: cats,
            excludeMuted: false,
            excludeRead: false,
            excludeArchived: true,
            includePeers: ChatListFilterIncludePeers(),
            excludePeers: [],
            color: nil
        )
        archiveFilters.append(.filter(.filter(id: aid, title: title, emoticon: nil, data: data)))
    }
    return (resolvedItems, archiveFilters)
}

/// The root chat list's Ghost Mode navigation button action: toggles Ghost Mode and shows a toast.
func safegramToggleGhostMode(parentController: ChatListControllerImpl) {
    let nowActive = !SafegramConfig.shared.isGhostModeActive
    SafegramConfig.shared.isGhostModeActive = nowActive
    let lang = parentController.presentationData.strings.baseLanguageCode
    let msg = nowActive
        ? SafegramConfig.tr(uz: "👻 Sharpa rejimi yoqildi", ru: "👻 Режим невидимки включён", en: "👻 Ghost Mode enabled", lang: lang)
        : SafegramConfig.tr(uz: "👁 Sharpa rejimi o'chirildi", ru: "👁 Режим невидимки выключен", en: "👁 Ghost Mode disabled", lang: lang)
    parentController.present(UndoOverlayController(presentationData: parentController.presentationData, content: .info(title: nil, text: msg, timeout: 2.0, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: true, action: { _ in return false }), in: .current)
    parentController.requestLayout(transition: .immediate)
}

/// "Hidden Chats" at the end of the Chats tab's long-press menu (`presentChatListTabBarMenu`, shared by both chat list
/// screens): the quick way into the vault, documented in the footer of Safegram settings ▸ Hidden Chats. Same
/// authenticate → vault flow as the settings row (`openSafegramHiddenChats`).
func safegramChatListTabBarMenuItems(context: AccountContext, presentationData: PresentationData) -> [ContextMenuItem] {
    let lang = presentationData.strings.baseLanguageCode
    return [
        .separator,
        .action(ContextMenuActionItem(text: SafegramConfig.tr(uz: "Yashirin chatlar", ru: "Скрытые чаты", en: "Hidden Chats", lang: lang), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Lock"), color: theme.contextMenu.primaryColor)
        }, action: { c, _ in
            c?.dismiss(completion: {
                openSafegramHiddenChats(context: context, navigationController: context.sharedContext.mainWindow?.viewController as? NavigationController)
            })
        }))
    ]
}

/// Both chat list screens leave hidden (vault) chats out of their entries (`ChatListNodeEntries.swift`), which they
/// recompute only when one of their inputs emits. Wrapping one input (the contacts signal) in this re-emits its latest
/// value on every `.safegramHiddenChatsUpdated`, so hiding or unhiding a chat (the chat's context menu, the vault's
/// "Unhide", "Unhide All") re-filters the open lists at once. Used by `ChatListNode` and chat list v2's
/// `ChatListV2PageData`.
public func safegramRefreshingOnHiddenChatsUpdate<T>(_ signal: Signal<T, NoError>) -> Signal<T, NoError> {
    return combineLatest(signal, safegramHiddenChatsUpdates())
    |> map { value, _ -> T in
        return value
    }
}
