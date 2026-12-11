import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import AccountContext
import UndoUI
import SafegramCore

private final class SafegramSettingsArguments {
    let toggleGhostEnable: (Bool) -> Void
    let toggleGhostActive: (Bool) -> Void
    let toggleHideRead: (Bool) -> Void
    let toggleHideVoice: (Bool) -> Void
    let toggleHideStories: (Bool) -> Void
    let toggleHideTyping: (Bool) -> Void
    let toggleAutoReadOnReply: (Bool) -> Void
    let toggleShowId: (Bool) -> Void
    let toggleAntiDelete: (Bool) -> Void
    let toggleEditHistory: (Bool) -> Void
    let toggleViewOnce: (Bool) -> Void
    let toggleConfirmVoiceVideo: (Bool) -> Void
    let toggleVoiceToText: (Bool) -> Void
    let toggleShareProfile: (Bool) -> Void
    let toggleIosProfileShield: (Bool) -> Void
    let toggleOtpProtection: (Bool) -> Void
    let toggleOnDeviceTranslation: (Bool) -> Void
    let clearPreservedDeleted: () -> Void
    let openHiddenChats: () -> Void
    let openHiddenVaultSettings: () -> Void
    let openChannel: () -> Void

    init(
        toggleGhostEnable: @escaping (Bool) -> Void,
        toggleGhostActive: @escaping (Bool) -> Void,
        toggleHideRead: @escaping (Bool) -> Void,
        toggleHideVoice: @escaping (Bool) -> Void,
        toggleHideStories: @escaping (Bool) -> Void,
        toggleHideTyping: @escaping (Bool) -> Void,
        toggleAutoReadOnReply: @escaping (Bool) -> Void,
        toggleShowId: @escaping (Bool) -> Void,
        toggleAntiDelete: @escaping (Bool) -> Void,
        toggleEditHistory: @escaping (Bool) -> Void,
        toggleViewOnce: @escaping (Bool) -> Void,
        toggleConfirmVoiceVideo: @escaping (Bool) -> Void,
        toggleVoiceToText: @escaping (Bool) -> Void,
        toggleShareProfile: @escaping (Bool) -> Void,
        toggleIosProfileShield: @escaping (Bool) -> Void,
        toggleOtpProtection: @escaping (Bool) -> Void,
        toggleOnDeviceTranslation: @escaping (Bool) -> Void,
        clearPreservedDeleted: @escaping () -> Void,
        openHiddenChats: @escaping () -> Void,
        openHiddenVaultSettings: @escaping () -> Void,
        openChannel: @escaping () -> Void
    ) {
        self.toggleGhostEnable = toggleGhostEnable
        self.toggleGhostActive = toggleGhostActive
        self.toggleHideRead = toggleHideRead
        self.toggleHideVoice = toggleHideVoice
        self.toggleHideStories = toggleHideStories
        self.toggleHideTyping = toggleHideTyping
        self.toggleAutoReadOnReply = toggleAutoReadOnReply
        self.toggleShowId = toggleShowId
        self.toggleAntiDelete = toggleAntiDelete
        self.toggleEditHistory = toggleEditHistory
        self.toggleViewOnce = toggleViewOnce
        self.toggleConfirmVoiceVideo = toggleConfirmVoiceVideo
        self.toggleVoiceToText = toggleVoiceToText
        self.toggleShareProfile = toggleShareProfile
        self.toggleIosProfileShield = toggleIosProfileShield
        self.toggleOtpProtection = toggleOtpProtection
        self.toggleOnDeviceTranslation = toggleOnDeviceTranslation
        self.clearPreservedDeleted = clearPreservedDeleted
        self.openHiddenChats = openHiddenChats
        self.openHiddenVaultSettings = openHiddenVaultSettings
        self.openChannel = openChannel
    }
}

private enum SafegramSettingsSection: Int32 {
    case security
    case ghost
    case hiddenChats
    case localHistory
    case capabilities
    case about
}

private enum SafegramSettingsEntry: ItemListNodeEntry {
    case securityHeader(PresentationTheme, String)
    case iosProfileShield(PresentationTheme, String, String, Bool)
    case otpProtection(PresentationTheme, String, String, Bool)
    case securityInfo(PresentationTheme, String)

    case ghostHeader(PresentationTheme, String)
    case ghostMaster(PresentationTheme, String, String, Bool)
    case hideRead(PresentationTheme, String, String, Bool)
    case autoReadOnReply(PresentationTheme, String, String, Bool)
    case hideVoice(PresentationTheme, String, String, Bool)
    case hideStories(PresentationTheme, String, String, Bool)
    case hideTyping(PresentationTheme, String, String, Bool)
    case ghostInfo(PresentationTheme, String)

    case hiddenChats(PresentationTheme, String)
    case hiddenVault(PresentationTheme, String, String)
    case hiddenChatsInfo(PresentationTheme, String)

    case localHistoryHeader(PresentationTheme, String)
    case antiDelete(PresentationTheme, String, String, Bool)
    case clearPreservedDeleted(PresentationTheme, String)
    case editHistory(PresentationTheme, String, String, Bool)
    case saveViewOnce(PresentationTheme, String, String, Bool)
    case localHistoryInfo(PresentationTheme, String)

    case capabilitiesHeader(PresentationTheme, String)
    case showChatId(PresentationTheme, String, String, Bool)
    case confirmVoiceVideo(PresentationTheme, String, String, Bool)
    case voiceToText(PresentationTheme, String, String, Bool)
    case shareProfile(PresentationTheme, String, String, Bool)
    case onDeviceTranslation(PresentationTheme, String, String, Bool)
    case translationInfo(PresentationTheme, String)

    case aboutHeader(PresentationTheme, String)
    case aboutVersion(PresentationTheme, String, String)
    case aboutChannel(PresentationTheme, String, String)

    var section: ItemListSectionId {
        switch self {
        case .securityHeader, .iosProfileShield, .otpProtection, .securityInfo:
            return SafegramSettingsSection.security.rawValue
        case .ghostHeader, .ghostMaster, .hideRead, .autoReadOnReply, .hideVoice, .hideStories, .hideTyping, .ghostInfo:
            return SafegramSettingsSection.ghost.rawValue
        case .hiddenChats, .hiddenVault, .hiddenChatsInfo:
            return SafegramSettingsSection.hiddenChats.rawValue
        case .localHistoryHeader, .antiDelete, .clearPreservedDeleted, .editHistory, .saveViewOnce, .localHistoryInfo:
            return SafegramSettingsSection.localHistory.rawValue
        case .capabilitiesHeader, .showChatId, .confirmVoiceVideo, .voiceToText, .shareProfile, .onDeviceTranslation, .translationInfo:
            return SafegramSettingsSection.capabilities.rawValue
        case .aboutHeader, .aboutVersion, .aboutChannel:
            return SafegramSettingsSection.about.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .securityHeader: return 1
        case .iosProfileShield: return 4
        case .otpProtection: return 5
        case .securityInfo: return 7
        case .ghostHeader: return 10
        case .ghostMaster: return 11
        case .hideRead: return 13
        case .autoReadOnReply: return 14
        case .hideVoice: return 15
        case .hideStories: return 16
        case .hideTyping: return 17
        case .ghostInfo: return 18
        case .hiddenChats: return 20
        case .hiddenVault: return 21
        case .hiddenChatsInfo: return 22
        case .localHistoryHeader: return 23
        case .antiDelete: return 24
        case .clearPreservedDeleted: return 25
        case .editHistory: return 26
        case .saveViewOnce: return 27
        case .localHistoryInfo: return 28
        case .capabilitiesHeader: return 30
        case .showChatId: return 31
        case .confirmVoiceVideo: return 35
        case .voiceToText: return 36
        case .shareProfile: return 37
        case .onDeviceTranslation: return 38
        case .translationInfo: return 39
        case .aboutHeader: return 40
        case .aboutVersion: return 41
        case .aboutChannel: return 42
        }
    }

    static func ==(lhs: SafegramSettingsEntry, rhs: SafegramSettingsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.securityHeader(t1, s1), .securityHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.iosProfileShield(t1, s1, d1, b1), .iosProfileShield(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.otpProtection(t1, s1, d1, b1), .otpProtection(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.securityInfo(t1, s1), .securityInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.ghostHeader(t1, s1), .ghostHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.ghostMaster(t1, s1, d1, b1), .ghostMaster(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideRead(t1, s1, d1, b1), .hideRead(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.autoReadOnReply(t1, s1, d1, b1), .autoReadOnReply(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideVoice(t1, s1, d1, b1), .hideVoice(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideStories(t1, s1, d1, b1), .hideStories(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideTyping(t1, s1, d1, b1), .hideTyping(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.ghostInfo(t1, s1), .ghostInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.hiddenChats(t1, s1), .hiddenChats(t2, s2)): return t1 === t2 && s1 == s2
        case let (.hiddenVault(t1, s1, v1), .hiddenVault(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
        case let (.hiddenChatsInfo(t1, s1), .hiddenChatsInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.localHistoryHeader(t1, s1), .localHistoryHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.antiDelete(t1, s1, d1, b1), .antiDelete(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.clearPreservedDeleted(t1, s1), .clearPreservedDeleted(t2, s2)): return t1 === t2 && s1 == s2
        case let (.editHistory(t1, s1, d1, b1), .editHistory(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.saveViewOnce(t1, s1, d1, b1), .saveViewOnce(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.localHistoryInfo(t1, s1), .localHistoryInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.capabilitiesHeader(t1, s1), .capabilitiesHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.showChatId(t1, s1, d1, b1), .showChatId(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.confirmVoiceVideo(t1, s1, d1, b1), .confirmVoiceVideo(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.voiceToText(t1, s1, d1, b1), .voiceToText(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.shareProfile(t1, s1, d1, b1), .shareProfile(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.onDeviceTranslation(t1, s1, d1, b1), .onDeviceTranslation(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.translationInfo(t1, s1), .translationInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.aboutHeader(t1, s1), .aboutHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.aboutVersion(t1, s1, v1), .aboutVersion(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
        case let (.aboutChannel(t1, s1, v1), .aboutChannel(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
        default: return false
        }
    }

    static func <(lhs: SafegramSettingsEntry, rhs: SafegramSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! SafegramSettingsArguments
        switch self {
        case let .securityHeader(_, text), let .ghostHeader(_, text), let .localHistoryHeader(_, text), let .capabilitiesHeader(_, text), let .aboutHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .iosProfileShield(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleIosProfileShield(v)
            })
        case let .otpProtection(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleOtpProtection(v)
            })
        case let .securityInfo(_, text), let .ghostInfo(_, text), let .hiddenChatsInfo(_, text), let .localHistoryInfo(_, text), let .translationInfo(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .ghostMaster(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleGhostEnable(v)
                arguments.toggleGhostActive(v)
            })
        case let .hideRead(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideRead(v)
            })
        case let .autoReadOnReply(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleAutoReadOnReply(v)
            })
        case let .hideVoice(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideVoice(v)
            })
        case let .hideStories(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideStories(v)
            })
        case let .hideTyping(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideTyping(v)
            })
        case let .hiddenChats(_, title):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.openHiddenChats()
            })
        case let .hiddenVault(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.openHiddenVaultSettings()
            })
        case let .showChatId(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleShowId(v)
            })
        case let .antiDelete(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleAntiDelete(v)
            })
        case let .clearPreservedDeleted(_, title):
            return ItemListActionItem(presentationData: presentationData, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.clearPreservedDeleted()
            })
        case let .editHistory(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleEditHistory(v)
            })
        case let .saveViewOnce(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleViewOnce(v)
            })
        case let .confirmVoiceVideo(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleConfirmVoiceVideo(v)
            })
        case let .voiceToText(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleVoiceToText(v)
            })
        case let .shareProfile(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleShareProfile(v)
            })
        case let .onDeviceTranslation(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleOnDeviceTranslation(v)
            })
        case let .aboutVersion(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .aboutChannel(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.openChannel()
            })
        }
    }
}

private func buildSafegramSettingsEntries(presentationData: PresentationData) -> [SafegramSettingsEntry] {
    let cfg = SafegramConfig.shared
    let lang = presentationData.strings.baseLanguageCode
    let theme = presentationData.theme
    var entries: [SafegramSettingsEntry] = []

    // 1. Security Section
    entries.append(.securityHeader(theme, SafegramConfig.tr(uz: "XAVFSIZLIK VA QALQONLAR", ru: "БЕЗОПАСНОСТЬ И ЩИТЫ", en: "SECURITY SHIELDS", lang: lang)))
    entries.append(.iosProfileShield(
        theme,
        SafegramConfig.tr(uz: "iOS profil himoyasi", ru: "Защита профилей iOS", en: "iOS Profile Shield", lang: lang),
        SafegramConfig.tr(uz: "Zararli .mobileconfig va MDM sertifikatlarini bloklaydi", ru: "Блокирует опасные .mobileconfig и MDM-профили", en: "Blocks dangerous .mobileconfig and MDM profiles", lang: lang),
        cfg.isIosProfileShieldEnabled
    ))
    entries.append(.otpProtection(
        theme,
        SafegramConfig.tr(uz: "Login kodlarini ekrandan yashirish", ru: "Скрывать коды входа с экрана", en: "Hide Login Codes from Capture", lang: lang),
        SafegramConfig.tr(uz: "Telegram (777000) chatidagi kodlar skrinshot, ekran yozuvi va translyatsiyada ko'rinmaydi", ru: "Коды в чате Telegram (777000) не видны на скриншотах, записи и трансляции экрана", en: "Codes in the Telegram (777000) chat are blank in screenshots, screen recordings and mirroring", lang: lang),
        cfg.isOtpProtectionEnabled
    ))
    entries.append(.securityInfo(theme, SafegramConfig.tr(
        uz: "777000 login kodini matn yoki rasm (skrinshot) orqali boshqa chatga yuborish va 777000 xabarlarini uzatish doim bloklanadi. 5 soniyalik bank karta qalqoni ham doimiy faol. Kiruvchi xavfli fayl faqat shu qurilmada zararsizlantiriladi va ogohlantirish ko'rsatiladi.",
        ru: "Отправка кода входа 777000 текстом или фото (скриншотом) в другие чаты и пересылка сообщений 777000 всегда блокируются. 5-секундный щит переводов по картам тоже активен всегда. Опасный входящий файл обезвреживается только на этом устройстве, с предупреждением.",
        en: "Sending a 777000 login code to other chats as text or a photo (screenshot), and forwarding 777000 messages, is always blocked. The 5-second bank card guard is always active too. A dangerous incoming file is sanitized on this device only, with a warning.",
        lang: lang
    )))

    // 2. Ghost Mode
    if SafegramConfig.stealthFeaturesAvailable {
        entries.append(.ghostHeader(theme, SafegramConfig.tr(uz: "SHARPA REJIMI", ru: "РЕЖИМ НЕВИДИМКИ", en: "GHOST MODE", lang: lang)))
        let ghostOn = cfg.isGhostModeActive
        entries.append(.ghostMaster(
            theme,
            SafegramConfig.tr(uz: "Sharpa rejimi", ru: "Режим невидимки", en: "Ghost Mode", lang: lang),
            SafegramConfig.tr(uz: "Xabar, ovozli va hikoyalarni bildirmasdan ko'rish", ru: "Читать сообщения и истории незаметно", en: "Read messages and stories anonymously", lang: lang),
            ghostOn
        ))
        if ghostOn {
            entries.append(.hideRead(
                theme,
                SafegramConfig.tr(uz: "Yashirin o'qish", ru: "Скрывать прочтение", en: "Hide Read Status", lang: lang),
                SafegramConfig.tr(uz: "Chatni ochganda ikki galochka yuborilmaydi", ru: "Собеседник не увидит, что вы прочли чат", en: "Do not send read receipts when opening chats", lang: lang),
                cfg.hideReadSetting
            ))
            entries.append(.autoReadOnReply(
                theme,
                SafegramConfig.tr(uz: "Javobda o'qildi qilish", ru: "Прочтение при ответе", en: "Mark Read on Reply", lang: lang),
                SafegramConfig.tr(uz: "Chatga javob yozganingizda xabarlar o'qildi bo'ladi", ru: "Отмечать чат прочитанным только после вашего ответа", en: "Mark chat as read only when you send a reply", lang: lang),
                cfg.isAutoMarkReadOnReplyEnabled
            ))
            entries.append(.hideVoice(
                theme,
                SafegramConfig.tr(uz: "Ovozli xabarni yashirin eshitish", ru: "Скрытое прослушивание", en: "Secret Voice Listen", lang: lang),
                SafegramConfig.tr(uz: "Ovozli va video xabar eshitilganini yashiradi", ru: "Скрывает отметку прослушивания голосовых и кружков", en: "Listen to voice and video notes without marking played", lang: lang),
                cfg.hideVoiceReadSetting
            ))
            entries.append(.hideStories(
                theme,
                SafegramConfig.tr(uz: "Hikoyalarni yashirin ko'rish", ru: "Анонимные истории", en: "Anonymous Stories", lang: lang),
                SafegramConfig.tr(uz: "Hikoya ko'ruvchilar ro'yxatida ko'rinmaysiz", ru: "Вас не будет в списке просмотров историй", en: "Watch stories without appearing in the viewer list", lang: lang),
                cfg.hideStoriesSetting
            ))
            entries.append(.hideTyping(
                theme,
                SafegramConfig.tr(uz: "Yozmoqda statusini yashirish", ru: "Скрывать «печатает»", en: "Hide Typing Status", lang: lang),
                SafegramConfig.tr(uz: "Xabar yozayotganingiz suhbatdoshga ko'rinmaydi", ru: "Собеседник не видит статус набора текста", en: "Hide typing and recording indicators from others", lang: lang),
                cfg.hideTypingSetting
            ))
        }
        entries.append(.ghostInfo(theme, SafegramConfig.tr(
            uz: "Sharpa rejimi faqat shu qurilmada ishlaydi: tanlangan belgilar (o'qildi, eshitildi, hikoya ko'rildi, yozmoqda) Telegram serveriga yuborilmaydi, shuning uchun suhbatdosh ularni ko'rmaydi. Hech kimga xabar berilmaydi. Yoqilganda chat sarlavhasida 👻 ko'rinadi; chat o'qilmagan bo'lib qoladi. Kerak bo'lsa, xabarni bosib turib «Hozir o'qilgan deb belgilash»ni tanlang.",
            ru: "Режим невидимки работает только на этом устройстве: выбранные отметки (прочитано, прослушано, просмотр истории, печатает) не отправляются на сервер Telegram, поэтому собеседник их не видит. Никто не получает уведомлений. Когда режим включён, в заголовке чата виден 👻, а чат остаётся непрочитанным. При необходимости удерживайте сообщение и выберите «Отметить прочитанным сейчас».",
            en: "Ghost Mode works on this device only: the selected signals (read, played, story viewed, typing) are not sent to Telegram's servers, so the other side does not see them. Nobody is notified. While it is on, chats show 👻 in their title and stay unread; to send a read receipt anyway, press and hold a message and choose \"Mark as Read Now\".",
            lang: lang
        )))
    }

    // 3. Hidden Chats (the documented way into the vault; also the Chats tab's long-press menu)
    entries.append(.hiddenChats(theme, SafegramConfig.tr(uz: "Yashirin chatlar", ru: "Скрытые чаты", en: "Hidden Chats", lang: lang)))
    let vaultLabel = SafegramHiddenChatsManager.shared.isPasscodeConfigured ? SafegramConfig.tr(uz: "O'rnatilgan", ru: "Установлен", en: "Set", lang: lang) : SafegramConfig.tr(uz: "O'rnatish", ru: "Настроить", en: "Set up", lang: lang)
    entries.append(.hiddenVault(theme, SafegramConfig.tr(uz: "Seyf paroli va sozlamalari", ru: "Пароль и настройки сейфа", en: "Vault Passcode & Settings", lang: lang), vaultLabel))
    entries.append(.hiddenChatsInfo(theme, SafegramConfig.tr(
        uz: "Yashirin chatlar parol yoki Face ID/Touch ID bilan ochiladi. Chatni yashirish uchun chatlar ro'yxatida uning ustiga bosib turing. Tezkor kirish: pastdagi «Chatlar» tugmasini bosib turing.",
        ru: "Скрытые чаты открываются по паролю или Face ID/Touch ID. Чтобы скрыть чат, удерживайте его в списке чатов. Быстрый доступ: удерживайте кнопку «Чаты» внизу экрана.",
        en: "Hidden Chats open with your passcode or Face ID/Touch ID. To hide a chat, press and hold it in the chat list. Quick access: press and hold the \"Chats\" tab at the bottom.",
        lang: lang
    )))

    // 4. Local history (Anti-Delete, Edit History, Save View-Once): stored on this device only
    if SafegramConfig.stealthFeaturesAvailable {
        entries.append(.localHistoryHeader(theme, SafegramConfig.tr(uz: "XABARLAR TARIXI (FAQAT SHU QURILMADA)", ru: "ИСТОРИЯ СООБЩЕНИЙ (ТОЛЬКО НА ЭТОМ УСТРОЙСТВЕ)", en: "MESSAGE HISTORY (THIS DEVICE ONLY)", lang: lang)))
        entries.append(.antiDelete(
            theme,
            SafegramConfig.tr(uz: "O'chirilgan xabarlarni saqlash", ru: "Анти-удаление сообщений", en: "Save Deleted Messages", lang: lang),
            SafegramConfig.tr(uz: "Suhbatdosh o'chirgan xabar shu qurilmada qoladi va vaqti yonida 🗑 belgisi bilan ko'rsatiladi. Suhbatdoshga xabar berilmaydi.", ru: "Сообщение, удалённое собеседником, остаётся на этом устройстве и помечается 🗑 рядом со временем. Собеседник об этом не узнает.", en: "A message the other side deletes stays on this device, marked 🗑 next to its time. The other side is not notified.", lang: lang),
            cfg.isAntiDeleteEnabled
        ))
        let preservedCount = SafegramHistoryManager.shared.preservedDeletedCount
        entries.append(.clearPreservedDeleted(
            theme,
            SafegramConfig.tr(uz: "Saqlangan o'chirilgan xabarlarni tozalash (\(preservedCount))", ru: "Очистить сохранённые удалённые сообщения (\(preservedCount))", en: "Clear Saved Deleted Messages (\(preservedCount))", lang: lang)
        ))
        entries.append(.editHistory(
            theme,
            SafegramConfig.tr(uz: "Tahrirlangan xabarlar tarixi", ru: "История изменений", en: "Edited Messages History", lang: lang),
            SafegramConfig.tr(uz: "Xabar tahrirlanganda avvalgi matni shu qurilmada saqlanadi (oxirgi 2000 ta xabar). Ko'rish uchun xabarni bosib turing. Yozgan odamga xabar berilmaydi.", ru: "При правке сообщения прежний текст сохраняется на этом устройстве (последние 2000 сообщений). Чтобы посмотреть, удерживайте сообщение. Автор об этом не узнает.", en: "When a message is edited, its earlier text is kept on this device (the last 2000 messages). Press and hold the message to see it. The author is not notified.", lang: lang),
            cfg.isEditHistoryEnabled
        ))
        entries.append(.saveViewOnce(
            theme,
            SafegramConfig.tr(uz: "O'chib ketuvchi medialarni saqlash", ru: "Сохранять таймерные медиа", en: "Save Expiring Media", lang: lang),
            SafegramConfig.tr(uz: "Bir martalik va taymerli media qurilmangizda saqlanadi; yuboruvchiga xabar berilmaydi.", ru: "Одноразовые и таймерные медиа сохраняются на вашем устройстве; отправитель об этом не узнает.", en: "View-once and timed media are kept on your device; the sender is not notified.", lang: lang),
            cfg.isSaveViewOnceEnabled
        ))
        entries.append(.localHistoryInfo(theme, SafegramConfig.tr(
            uz: "Bu funksiyalar faqat shu qurilmada ishlaydi: saqlangan nusxalar boshqa qurilmalaringizga, Telegram yoki Safegram serveriga yuborilmaydi. Tozalash belgilarni o'chiradi; xohlasangiz, saqlangan xabarlarni shu qurilmadan ham o'chirishingiz mumkin.",
            ru: "Эти функции работают только на этом устройстве: сохранённые копии не отправляются ни на ваши другие устройства, ни на серверы Telegram или Safegram. Очистка убирает отметки; при желании сохранённые сообщения можно удалить и с этого устройства.",
            en: "These features work on this device only: the kept copies are not sent to your other devices or to Telegram's or Safegram's servers. Clearing removes the markers; you can also remove the kept messages from this device.",
            lang: lang
        )))
    }

    // 5. Capabilities Section
    entries.append(.capabilitiesHeader(theme, SafegramConfig.tr(uz: "QO'SHIMCHA IMKONIYATLAR", ru: "ДОПОЛНИТЕЛЬНО", en: "CAPABILITIES", lang: lang)))
    entries.append(.showChatId(
        theme,
        SafegramConfig.tr(uz: "Chat va Profil ID", ru: "Показывать ID", en: "Show Chat & User ID", lang: lang),
        SafegramConfig.tr(uz: "Profil va guruh ma'lumotlarida raqamli ID ni ko'rsatadi", ru: "Отображает числовой ID в профилях и группах", en: "Display numeric IDs in profiles and groups", lang: lang),
        cfg.isShowChatId
    ))
    entries.append(.confirmVoiceVideo(
        theme,
        SafegramConfig.tr(uz: "Ovozli/video tasdiqlash", ru: "Подтверждать аудио/видео", en: "Confirm Voice/Video", lang: lang),
        SafegramConfig.tr(uz: "Tasodifiy ovozli yoki video xabar ketib qolishidan saqlaydi", ru: "Защищает от случайной отправки голосовых и кружков", en: "Ask before sending voice or round video messages", lang: lang),
        cfg.isConfirmVoiceVideoEnabled
    ))
    entries.append(.voiceToText(
        theme,
        SafegramConfig.tr(uz: "Bepul Ovozdan-Matnga", ru: "Голос в текст (Бесплатно)", en: "Free Voice-to-Text", lang: lang),
        SafegramConfig.tr(uz: "Ovozli xabarlarni Premiumsiz matnga aylantiradi", ru: "Расшифровка голосовых сообщений без Premium", en: "Transcribe voice messages without Premium", lang: lang),
        cfg.isVoiceToTextEnabled
    ))
    entries.append(.shareProfile(
        theme,
        SafegramConfig.tr(uz: "Profil ma'lumotlarini yuborish", ru: "Отправлять данные профиля", en: "Share profile data", lang: lang),
        SafegramConfig.tr(uz: "Ism, username va qurilma modeli Safegram serveriga yuboriladi. O'chiq bo'lsa faqat bildirishnoma uchun zarur ma'lumot yuboriladi.", ru: "Имя, username и модель устройства отправляются на сервер Safegram. Если выключено, отправляются только данные, необходимые для уведомлений.", en: "Your name, username and device model are sent to the Safegram server. When off, only the data required for notifications is sent.", lang: lang),
        cfg.isShareProfileEnabled
    ))
    entries.append(.onDeviceTranslation(
        theme,
        SafegramConfig.tr(uz: "Faqat qurilmada tarjima", ru: "Только перевод на устройстве", en: "On-Device Translation Only", lang: lang),
        SafegramConfig.tr(uz: "Matn hech qachon Google'ga yuborilmaydi: faqat iPhone'dagi Apple tarjimasi (iOS 18+, til yuklab olingan bo'lsa)", ru: "Текст никогда не отправляется в Google: только перевод Apple на iPhone (iOS 18+, если язык загружен)", en: "Text is never sent to Google: only Apple's translation on this iPhone (iOS 18+, when the language is downloaded)", lang: lang),
        cfg.isOnDeviceTranslationOnly
    ))
    entries.append(.translationInfo(theme, SafegramConfig.tr(
        uz: "Bepul tarjima: til iPhone'ga yuklab olingan bo'lsa, tarjima internetsiz, qurilmaning o'zida bajariladi. Aks holda matn Google Tarjimonga yuboriladi (Safegram serveri orqali emas). Premium hisobda Telegram tarjimasi ishlatiladi.",
        ru: "Бесплатный перевод: если язык загружен на iPhone, перевод выполняется на самом устройстве, без интернета. Иначе текст отправляется в Google Переводчик (не через сервер Safegram). С Premium используется перевод Telegram.",
        en: "Free translation: when the language is downloaded on this iPhone, translation runs on the device itself, offline. Otherwise the text is sent to Google Translate (not through Safegram's server). Premium accounts use Telegram's translation.",
        lang: lang
    )))

    // 6. About Section
    entries.append(.aboutHeader(theme, SafegramConfig.tr(uz: "SAFEGRAM HAQIDA", ru: "О SAFEGRAM", en: "ABOUT SAFEGRAM", lang: lang)))
    entries.append(.aboutVersion(theme, "Safegram iOS", "v13.5 Emerald"))
    entries.append(.aboutChannel(theme, SafegramConfig.tr(uz: "Rasmiy kanal", ru: "Официальный канал", en: "Official Channel", lang: lang), "@tilav_channel"))

    return entries
}

public func makeSafegramSettingsController(context: AccountContext) -> ViewController {
    let revisionPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    var revisionCounter = 0
    let bump: () -> Void = {
        revisionCounter += 1
        revisionPromise.set(revisionCounter)
    }

    var presentControllerImpl: ((ViewController) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?

    let arguments = SafegramSettingsArguments(
        toggleGhostEnable: { v in SafegramConfig.shared.isGhostModeEnabled = v; bump() },
        toggleGhostActive: { v in SafegramConfig.shared.isGhostModeActive = v; bump() },
        toggleHideRead: { v in SafegramConfig.shared.hideReadSetting = v; bump() },
        toggleHideVoice: { v in SafegramConfig.shared.hideVoiceReadSetting = v; bump() },
        toggleHideStories: { v in SafegramConfig.shared.hideStoriesSetting = v; bump() },
        toggleHideTyping: { v in SafegramConfig.shared.hideTypingSetting = v; bump() },
        toggleAutoReadOnReply: { v in SafegramConfig.shared.isAutoMarkReadOnReplyEnabled = v; bump() },
        toggleShowId: { v in SafegramConfig.shared.isShowChatId = v; bump() },
        toggleAntiDelete: { v in SafegramConfig.shared.isAntiDeleteEnabled = v; bump() },
        toggleEditHistory: { v in SafegramConfig.shared.isEditHistoryEnabled = v; bump() },
        toggleViewOnce: { v in SafegramConfig.shared.isSaveViewOnceEnabled = v; bump() },
        toggleConfirmVoiceVideo: { v in SafegramConfig.shared.isConfirmVoiceVideoEnabled = v; bump() },
        toggleVoiceToText: { v in SafegramConfig.shared.isVoiceToTextEnabled = v; bump() },
        toggleShareProfile: { v in SafegramConfig.shared.isShareProfileEnabled = v; bump() },
        toggleIosProfileShield: { v in SafegramConfig.shared.isIosProfileShieldEnabled = v; bump() },
        toggleOtpProtection: { v in SafegramConfig.shared.isOtpProtectionEnabled = v; bump() },
        toggleOnDeviceTranslation: { v in SafegramConfig.shared.isOnDeviceTranslationOnly = v; bump() },
        clearPreservedDeleted: {
            presentSafegramClearPreservedDeleted(context: context, present: { c in presentControllerImpl?(c) }, completed: { bump() })
        },
        openHiddenChats: {
            openSafegramHiddenChats(context: context, navigationController: navigationControllerImpl?(), onUpdated: { bump() })
        },
        openHiddenVaultSettings: {
            let vaultSettings = makeSafegramHiddenSettingsController(context: context, onUpdated: { bump() })
            presentControllerImpl?(vaultSettings)
        },
        openChannel: {
            if let url = URL(string: "https://t.me/tilav_channel") {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, revisionPromise.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let title = SafegramConfig.tr(uz: "Safegram sozlamalari", ru: "Настройки Safegram", en: "Safegram Settings", lang: lang)
        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(title),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back)
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: buildSafegramSettingsEntries(presentationData: presentationData),
            style: .blocks
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    navigationControllerImpl = { [weak controller] in
        return (controller?.navigationController as? NavigationController) ?? (context.sharedContext.mainWindow?.viewController as? NavigationController)
    }
    return controller
}

/// "Clear saved deleted messages": forgets Anti-Delete's markers (the kept messages stay in their chats) or, for this
/// account, also removes the kept messages from this device (`safegramApplyPreservedMessagesCleanup`). Messages kept
/// under keys of older builds (no account) can only have their markers cleared: they cannot be attributed to an account.
private func presentSafegramClearPreservedDeleted(context: AccountContext, present: @escaping (ViewController) -> Void, completed: @escaping () -> Void) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let accountId = context.account.peerId.toInt64()
    let history = SafegramHistoryManager.shared
    let totalCount = history.preservedDeletedCount
    let showDone: (String) -> Void = { text in
        completed()
        present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }))
    }
    if totalCount == 0 {
        showDone(SafegramConfig.tr(uz: "Saqlangan o'chirilgan xabarlar yo'q.", ru: "Сохранённых удалённых сообщений нет.", en: "There are no saved deleted messages.", lang: lang))
        return
    }
    let accountMessages = history.preservedDeletedMessages(accountId: accountId)

    var actions: [TextAlertAction] = []
    actions.append(TextAlertAction(type: .defaultAction, title: SafegramConfig.tr(uz: "Faqat belgilarni tozalash", ru: "Только убрать отметки", en: "Clear Markers Only", lang: lang), action: {
        history.clearPreservedDeletedMarkers()
        // Lays the kept messages of this account out again, without the marker.
        let _ = context.engine.messages.safegramApplyPreservedMessagesCleanup(messages: accountMessages, deleteLocally: false).startStandalone()
        showDone(SafegramConfig.tr(uz: "Belgilar tozalandi. Xabarlar chatlarda qoldi.", ru: "Отметки убраны. Сообщения остались в чатах.", en: "Markers cleared. The messages stay in their chats.", lang: lang))
    }))
    if !accountMessages.isEmpty {
        actions.append(TextAlertAction(type: .destructiveAction, title: SafegramConfig.tr(uz: "Qurilmadan o'chirish (\(accountMessages.count))", ru: "Удалить с устройства (\(accountMessages.count))", en: "Delete from This Device (\(accountMessages.count))", lang: lang), action: {
            let _ = (context.engine.messages.safegramApplyPreservedMessagesCleanup(messages: accountMessages, deleteLocally: true)
            |> deliverOnMainQueue).startStandalone(next: { removedCount in
                history.removePreservedDeletedMarkers(accountId: accountId, messages: accountMessages)
                showDone(SafegramConfig.tr(uz: "Shu qurilmadan \(removedCount) ta xabar o'chirildi.", ru: "С этого устройства удалено сообщений: \(removedCount).", en: "\(removedCount) messages removed from this device.", lang: lang))
            })
        }))
    }
    actions.append(TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}))

    let text = SafegramConfig.tr(
        uz: "«Faqat belgilarni tozalash»: saqlangan xabarlar chatlarda qoladi, faqat 🗑 belgisi va ularning ro'yxati o'chadi.\n\n«Qurilmadan o'chirish»: shu hisobda saqlangan xabarlar shu qurilmadan butunlay o'chiriladi. Ular serverda allaqachon o'chirilgan, hech narsa yuborilmaydi va buni qaytarib bo'lmaydi.",
        ru: "«Только убрать отметки»: сохранённые сообщения остаются в чатах, исчезают лишь значок 🗑 и их список.\n\n«Удалить с устройства»: сохранённые сообщения этого аккаунта будут удалены с этого устройства. На сервере они уже удалены, ничего не отправляется, отменить нельзя.",
        en: "\"Clear Markers Only\": the kept messages stay in their chats; only the 🗑 marker and their list go away.\n\n\"Delete from This Device\": this account's kept messages are removed from this device. They are already deleted on the server; nothing is sent, and this cannot be undone.",
        lang: lang
    )
    present(textAlertController(context: context, title: SafegramConfig.tr(uz: "Saqlangan o'chirilgan xabarlar (\(totalCount))", ru: "Сохранённые удалённые сообщения (\(totalCount))", en: "Saved Deleted Messages (\(totalCount))", lang: lang), text: text, actions: actions, actionLayout: .vertical))
}

// MARK: - 5-Second Psychological Payment Guard Controller for iOS Bank Card Transfers

private enum SafegramPaymentGuardSection: Int32 {
    case warning
    case callContact
    case bankApps
}

private enum SafegramPaymentGuardEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case cardInfo(PresentationTheme, String, String)
    case warningText(PresentationTheme, String)
    case callContactHeader(PresentationTheme, String)
    case callContactAction(PresentationTheme, String)
    case appsHeader(PresentationTheme, String)
    case bankApp(Int32, PresentationTheme, String, Bool, SafegramBankApp)

    var section: ItemListSectionId {
        switch self {
        case .header, .cardInfo, .warningText:
            return SafegramPaymentGuardSection.warning.rawValue
        case .callContactHeader, .callContactAction:
            return SafegramPaymentGuardSection.callContact.rawValue
        case .appsHeader, .bankApp:
            return SafegramPaymentGuardSection.bankApps.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .header: return 1
        case .cardInfo: return 2
        case .warningText: return 3
        case .callContactHeader: return 10
        case .callContactAction: return 11
        case .appsHeader: return 20
        case let .bankApp(idx, _, _, _, _): return 100 + idx
        }
    }

    static func ==(lhs: SafegramPaymentGuardEntry, rhs: SafegramPaymentGuardEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(t1, s1), .header(t2, s2)): return t1 === t2 && s1 == s2
        case let (.cardInfo(t1, k1, v1), .cardInfo(t2, k2, v2)): return t1 === t2 && k1 == k2 && v1 == v2
        case let (.warningText(t1, s1), .warningText(t2, s2)): return t1 === t2 && s1 == s2
        case let (.callContactHeader(t1, s1), .callContactHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.callContactAction(t1, s1), .callContactAction(t2, s2)): return t1 === t2 && s1 == s2
        case let (.appsHeader(t1, s1), .appsHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.bankApp(i1, t1, s1, e1, a1), .bankApp(i2, t2, s2, e2, a2)):
            return i1 == i2 && t1 === t2 && s1 == s2 && e1 == e2 && a1 == a2
        default: return false
        }
    }

    static func <(lhs: SafegramPaymentGuardEntry, rhs: SafegramPaymentGuardEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! SafegramPaymentGuardArguments
        switch self {
        case let .header(_, text), let .callContactHeader(_, text), let .appsHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .cardInfo(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.copyCard()
            })
        case let .warningText(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .callContactAction(_, title):
            return ItemListActionItem(presentationData: presentationData, title: title, kind: .generic, alignment: .center, sectionId: self.section, style: .blocks, action: {
                args.callContact()
            })
        case let .bankApp(_, _, title, enabled, app):
            return ItemListActionItem(presentationData: presentationData, title: title, kind: enabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                if enabled {
                    args.openApp(app)
                }
            })
        }
    }
}

private final class SafegramPaymentGuardArguments {
    let copyCard: () -> Void
    let callContact: () -> Void
    let openApp: (SafegramBankApp) -> Void

    init(copyCard: @escaping () -> Void, callContact: @escaping () -> Void, openApp: @escaping (SafegramBankApp) -> Void) {
        self.copyCard = copyCard
        self.callContact = callContact
        self.openApp = openApp
    }
}

@MainActor
public func presentSafegramPaymentGuard(
    context: AccountContext,
    cardMatch: SafegramCardMatch,
    contactPhone: String? = nil,
    isSuspicious: Bool = false,
    preferredApp: SafegramBankApp? = nil,
    present: @escaping (ViewController) -> Void
) {
    let formatted = SafegramBankManager.formatCardNumber(cardMatch.cleanCard)
    UIPasteboard.general.string = cardMatch.cleanCard

    // A bank app chosen beforehand (image entity sheets) is the only one offered after the countdown.
    let apps = preferredApp.map { [$0] } ?? SafegramBankManager.availableBankAppsOnDevice()
    let remainingSecondsPromise = ValuePromise<Int>(isSuspicious ? 5 : 5, ignoreRepeated: true)
    var remainingSeconds = 5

    var dismissImpl: (() -> Void)?

    let timer = SwiftSignalKit.Timer(timeout: 1.0, repeat: true, completion: {
        if remainingSeconds > 0 {
            remainingSeconds -= 1
            remainingSecondsPromise.set(remainingSeconds)
        }
    }, queue: .mainQueue())
    timer.start()

    let args = SafegramPaymentGuardArguments(
        copyCard: {
            UIPasteboard.general.string = cardMatch.cleanCard
        },
        callContact: {
            guard let phone = contactPhone?.filter({ $0.isNumber || $0 == "+" }), !phone.isEmpty,
                  let telUrl = URL(string: "tel://\(phone)") else {
                return
            }
            UIApplication.shared.open(telUrl, options: [:], completionHandler: nil)
        },
        openApp: { app in
            timer.invalidate()
            dismissImpl?()
            let target = app.p2pUrlTemplate.replacingOccurrences(of: "{card}", with: cardMatch.cleanCard)
            if let url = URL(string: target) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, remainingSecondsPromise.get())
    |> map { presentationData, secondsLeft -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let theme = presentationData.theme
        var entries: [SafegramPaymentGuardEntry] = []

        entries.append(.header(theme, SafegramConfig.tr(
            uz: isSuspicious ? "⚠️ SHUBHALI PUL SO'ROVI — SHOSHILMANG!" : "🛡️ TO'LOV HIMOYASI — SHOSHILMANG!",
            ru: isSuspicious ? "⚠️ ПОДОЗРИТЕЛЬНЫЙ ЗАПРОС — НЕ СПЕШИТЕ!" : "🛡️ ЗАЩИТА ПЕРЕВОДА — НЕ СПЕШИТЕ!",
            en: isSuspicious ? "⚠️ SUSPICIOUS REQUEST — PAUSE!" : "🛡️ PAYMENT GUARD — VERIFY FIRST!",
            lang: lang
        )))
        entries.append(.cardInfo(theme, formatted, "\(cardMatch.bankName) (\(cardMatch.cardSystem))"))
        entries.append(.warningText(theme, SafegramConfig.tr(
            uz: "Karta raqami nusxalandi. Agar tanishingiz shoshilinch qarz so'rayotgan bo'lsa (kasalxona, avariya, qarz), pul o'tkazishdan oldin albatta ovozli qo'ng'iroq qilib shaxsan tekshiring!",
            ru: "Номер карты скопирован. Если знакомый срочно просит деньги (больница, авария, в долг), обязательно позвоните ему лично перед переводом!",
            en: "Card number copied. If someone urgently asks for money, always call them directly to verify before transferring funds!",
            lang: lang
        )))

        if let phone = contactPhone, !phone.isEmpty {
            entries.append(.callContactHeader(theme, SafegramConfig.tr(uz: "SHAXSAN TEKSHIRISH", ru: "ПРОВЕРИТЬ ЛИЧНО", en: "VERIFY BY CALL", lang: lang)))
            entries.append(.callContactAction(theme, SafegramConfig.tr(
                uz: "📞 Do'stingizga qo'ng'iroq qilish (\(phone))",
                ru: "📞 Позвонить знакомому (\(phone))",
                en: "📞 Call Contact (\(phone))",
                lang: lang
            )))
        }

        let appsHeaderText = secondsLeft > 0
            ? SafegramConfig.tr(uz: "BANK ILOVALARI (\(secondsLeft) SONIYADAN SO'NG OCHILADI)", ru: "БАНКОВСКИЕ ПРИЛОЖЕНИЯ (ДОСТУПНО ЧЕРЕЗ \(secondsLeft) С)", en: "BANK APPS (UNLOCKS IN \(secondsLeft)s)", lang: lang)
            : SafegramConfig.tr(uz: "BANK ILOVASINI TANLANG", ru: "ВЫБЕРИТЕ БАНКОВСКОЕ ПРИЛОЖЕНИЕ", en: "SELECT BANK APP", lang: lang)
        entries.append(.appsHeader(theme, appsHeaderText))

        let enabled = (secondsLeft == 0)
        for (idx, app) in apps.enumerated() {
            let label = enabled ? app.name : "\(app.name) (\(secondsLeft)s...)"
            entries.append(.bankApp(Int32(idx), theme, label, enabled, app))
        }

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(SafegramConfig.tr(uz: "To'lov Qalqoni", ru: "Защита перевода", en: "Payment Guard", lang: lang)),
            leftNavigationButton: ItemListNavigationButton(content: .text(presentationData.strings.Common_Cancel), style: .regular, enabled: true, action: {
                timer.invalidate()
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
        return (controllerState, (listState, args))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.navigationPresentation = .modal
    dismissImpl = { [weak controller] in
        controller?.dismiss()
    }
    present(controller)
}
