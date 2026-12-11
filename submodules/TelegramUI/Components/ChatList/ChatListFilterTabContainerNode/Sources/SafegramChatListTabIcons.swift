import Foundation
import TelegramCore

// Safegram folder-tab icons. Used by `ChatListFilterTabContainerNode.safegramIconName(for:)`,
// `ChatListControllerNode` (ChatListUI) and `ChatListV2ScreenFolders` (ChatListV2Screen).
// Moved out of ChatListFilterTabContainerNode.swift (see ios/SAFEGRAM_HOOKS.md).

/// The icon of a chat-list folder tab: the built-in archive tabs (ids -201...-204) by id, a folder by its peer
/// categories when `filter` is given, otherwise by its title. nil: the tab shows its title.
public func safegramChatListTabIconName(entry: ChatListFilterTabEntry, filter: ChatListFilter?) -> String? {
    switch entry {
    case .all:
        return "Chat List/Filters/Chats"
    case let .filter(id, text, _):
        if id == -201 {
            return "Chat List/Filters/User"
        } else if id == -202 {
            return "Chat List/Filters/Group"
        } else if id == -203 {
            return "Chat List/Filters/Channel"
        } else if id == -204 {
            return "Chat List/Filters/Bot"
        }
        if let filter = filter, case let .filter(_, _, _, data) = filter {
            return safegramChatListTabIconName(categories: data.categories)
        }
        return safegramChatListTabIconName(title: text.text)
    }
}

/// The icon of a folder that includes exactly one kind of peer; nil otherwise.
func safegramChatListTabIconName(categories: ChatListFilterPeerCategories) -> String? {
    if categories == [.contacts, .nonContacts] || categories == [.contacts] || categories == [.nonContacts] {
        return "Chat List/Filters/User"
    } else if categories == [.groups] {
        return "Chat List/Filters/Group"
    } else if categories == [.channels] {
        return "Chat List/Filters/Channel"
    } else if categories == [.bots] {
        return "Chat List/Filters/Bot"
    }
    return nil
}

/// The icon of a folder named like one of Safegram's default folders (uz / en / ru); nil otherwise.
func safegramChatListTabIconName(title: String) -> String? {
    let lowered = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if lowered == "shaxsiy" || lowered == "personal" || lowered == "личные" || lowered == "users" || lowered == "people" || lowered == "odamlar" {
        return "Chat List/Filters/User"
    } else if lowered == "guruhlar" || lowered == "groups" || lowered == "группы" {
        return "Chat List/Filters/Group"
    } else if lowered == "kanallar" || lowered == "channels" || lowered == "каналы" {
        return "Chat List/Filters/Channel"
    } else if lowered == "botlar" || lowered == "bots" || lowered == "боты" {
        return "Chat List/Filters/Bot"
    }
    return nil
}
