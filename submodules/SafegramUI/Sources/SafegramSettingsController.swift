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
    let openDownloadBooster: () -> Void
    let togglePhotoScam: (Bool) -> Void
    let toggleIosProfileShield: (Bool) -> Void
    let toggleApkForwardGuard: (Bool) -> Void
    let toggleThreatAutoBlock: (Bool) -> Void
    let openThreatActions: () -> Void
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
        openDownloadBooster: @escaping () -> Void,
        togglePhotoScam: @escaping (Bool) -> Void,
        toggleIosProfileShield: @escaping (Bool) -> Void,
        toggleApkForwardGuard: @escaping (Bool) -> Void,
        toggleThreatAutoBlock: @escaping (Bool) -> Void,
        openThreatActions: @escaping () -> Void,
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
        self.openDownloadBooster = openDownloadBooster
        self.togglePhotoScam = togglePhotoScam
        self.toggleIosProfileShield = toggleIosProfileShield
        self.toggleApkForwardGuard = toggleApkForwardGuard
        self.toggleThreatAutoBlock = toggleThreatAutoBlock
        self.openThreatActions = openThreatActions
        self.openHiddenVaultSettings = openHiddenVaultSettings
        self.openChannel = openChannel
    }
}

private enum SafegramSettingsSection: Int32 {
    case security
    case ghost
    case capabilities
    case about
}

private enum SafegramSettingsEntry: ItemListNodeEntry {
    case securityHeader(PresentationTheme, String)
    case threatActions(PresentationTheme, String, String)
    case threatAutoBlock(PresentationTheme, String, String, Bool)
    case iosProfileShield(PresentationTheme, String, String, Bool)
    case apkForwardGuard(PresentationTheme, String, String, Bool)
    case photoScamShield(PresentationTheme, String, String, Bool)
    case securityInfo(PresentationTheme, String)

    case ghostHeader(PresentationTheme, String)
    case ghostMaster(PresentationTheme, String, String, Bool)
    case hideRead(PresentationTheme, String, String, Bool)
    case autoReadOnReply(PresentationTheme, String, String, Bool)
    case hideVoice(PresentationTheme, String, String, Bool)
    case hideStories(PresentationTheme, String, String, Bool)
    case hideTyping(PresentationTheme, String, String, Bool)
    case ghostInfo(PresentationTheme, String)

    case capabilitiesHeader(PresentationTheme, String)
    case hiddenVault(PresentationTheme, String, String)
    case showChatId(PresentationTheme, String, String, Bool)
    case antiDelete(PresentationTheme, String, String, Bool)
    case editHistory(PresentationTheme, String, String, Bool)
    case saveViewOnce(PresentationTheme, String, String, Bool)
    case confirmVoiceVideo(PresentationTheme, String, String, Bool)
    case voiceToText(PresentationTheme, String, String, Bool)
    case downloadBooster(PresentationTheme, String, String)

    case aboutHeader(PresentationTheme, String)
    case aboutVersion(PresentationTheme, String, String)
    case aboutChannel(PresentationTheme, String, String)

    var section: ItemListSectionId {
        switch self {
        case .securityHeader, .threatActions, .threatAutoBlock, .iosProfileShield, .apkForwardGuard, .photoScamShield, .securityInfo:
            return SafegramSettingsSection.security.rawValue
        case .ghostHeader, .ghostMaster, .hideRead, .autoReadOnReply, .hideVoice, .hideStories, .hideTyping, .ghostInfo:
            return SafegramSettingsSection.ghost.rawValue
        case .capabilitiesHeader, .hiddenVault, .showChatId, .antiDelete, .editHistory, .saveViewOnce, .confirmVoiceVideo, .voiceToText, .downloadBooster:
            return SafegramSettingsSection.capabilities.rawValue
        case .aboutHeader, .aboutVersion, .aboutChannel:
            return SafegramSettingsSection.about.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .securityHeader: return 1
        case .threatActions: return 2
        case .threatAutoBlock: return 3
        case .iosProfileShield: return 4
        case .apkForwardGuard: return 5
        case .photoScamShield: return 6
        case .securityInfo: return 7
        case .ghostHeader: return 10
        case .ghostMaster: return 11
        case .hideRead: return 13
        case .autoReadOnReply: return 14
        case .hideVoice: return 15
        case .hideStories: return 16
        case .hideTyping: return 17
        case .ghostInfo: return 18
        case .capabilitiesHeader: return 20
        case .hiddenVault: return 21
        case .showChatId: return 22
        case .antiDelete: return 23
        case .editHistory: return 24
        case .saveViewOnce: return 25
        case .confirmVoiceVideo: return 26
        case .voiceToText: return 27
        case .downloadBooster: return 28
        case .aboutHeader: return 30
        case .aboutVersion: return 31
        case .aboutChannel: return 32
        }
    }

    static func ==(lhs: SafegramSettingsEntry, rhs: SafegramSettingsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.securityHeader(t1, s1), .securityHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.threatActions(t1, s1, v1), .threatActions(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
        case let (.threatAutoBlock(t1, s1, d1, b1), .threatAutoBlock(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.iosProfileShield(t1, s1, d1, b1), .iosProfileShield(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.apkForwardGuard(t1, s1, d1, b1), .apkForwardGuard(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.photoScamShield(t1, s1, d1, b1), .photoScamShield(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.securityInfo(t1, s1), .securityInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.ghostHeader(t1, s1), .ghostHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.ghostMaster(t1, s1, d1, b1), .ghostMaster(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideRead(t1, s1, d1, b1), .hideRead(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.autoReadOnReply(t1, s1, d1, b1), .autoReadOnReply(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideVoice(t1, s1, d1, b1), .hideVoice(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideStories(t1, s1, d1, b1), .hideStories(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.hideTyping(t1, s1, d1, b1), .hideTyping(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.ghostInfo(t1, s1), .ghostInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.capabilitiesHeader(t1, s1), .capabilitiesHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.hiddenVault(t1, s1, v1), .hiddenVault(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
        case let (.showChatId(t1, s1, d1, b1), .showChatId(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.antiDelete(t1, s1, d1, b1), .antiDelete(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.editHistory(t1, s1, d1, b1), .editHistory(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.saveViewOnce(t1, s1, d1, b1), .saveViewOnce(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.confirmVoiceVideo(t1, s1, d1, b1), .confirmVoiceVideo(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.voiceToText(t1, s1, d1, b1), .voiceToText(t2, s2, d2, b2)): return t1 === t2 && s1 == s2 && d1 == d2 && b1 == b2
        case let (.downloadBooster(t1, s1, v1), .downloadBooster(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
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
        case let .securityHeader(_, text), let .ghostHeader(_, text), let .capabilitiesHeader(_, text), let .aboutHeader(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .threatActions(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.openThreatActions()
            })
        case let .threatAutoBlock(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleThreatAutoBlock(v)
            })
        case let .iosProfileShield(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleIosProfileShield(v)
            })
        case let .apkForwardGuard(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleApkForwardGuard(v)
            })
        case let .photoScamShield(_, title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { v in
                arguments.togglePhotoScam(v)
            })
        case let .securityInfo(_, text), let .ghostInfo(_, text):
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
        case let .downloadBooster(_, title, value):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.openDownloadBooster()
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
    let modeLabel: String
    switch cfg.threatDeleteMode {
    case .localSanitize: modeLabel = SafegramConfig.tr(uz: "Zararsizlantirish", ru: "Обезвредить", en: "Sanitize", lang: lang)
    case .serverForMe: modeLabel = SafegramConfig.tr(uz: "Menda o'chirish", ru: "У меня", en: "For me", lang: lang)
    case .serverRevoke: modeLabel = SafegramConfig.tr(uz: "Ikkala tomon", ru: "У обоих", en: "Both sides", lang: lang)
    case .none: modeLabel = SafegramConfig.tr(uz: "Ogohlantirish", ru: "Сигнал", en: "Alert only", lang: lang)
    }
    entries.append(.threatActions(theme, SafegramConfig.tr(uz: "Tahdid chorasi", ru: "Мера при угрозе", en: "Threat Action", lang: lang), modeLabel))
    entries.append(.threatAutoBlock(
        theme,
        SafegramConfig.tr(uz: "Avtomatik bloklash", ru: "Авто-блокировка", en: "Auto-Block Sender", lang: lang),
        SafegramConfig.tr(uz: "Xavfli fayl yoki fishing yuborganlarni darhol bloklaydi", ru: "Блокирует отправителя вирусов и фишинга", en: "Automatically block senders of malware or phishing", lang: lang),
        cfg.isThreatAutoBlockSender
    ))
    entries.append(.iosProfileShield(
        theme,
        SafegramConfig.tr(uz: "iOS profil himoyasi", ru: "Защита профилей iOS", en: "iOS Profile Shield", lang: lang),
        SafegramConfig.tr(uz: "Zararli .mobileconfig va MDM sertifikatlarini bloklaydi", ru: "Блокирует опасные .mobileconfig и MDM-профили", en: "Blocks dangerous .mobileconfig and MDM profiles", lang: lang),
        cfg.isIosProfileShieldEnabled
    ))
    entries.append(.apkForwardGuard(
        theme,
        SafegramConfig.tr(uz: "Virus fayllarni to'sish", ru: "Блок .APK / .EXE", en: "Malware Forward Guard", lang: lang),
        SafegramConfig.tr(uz: "Shubhali .APK va .EXE fayllarni boshqalarga uzatishni to'sadi", ru: "Запрещает пересылку опасных .APK и .EXE файлов", en: "Prevents forwarding suspicious .APK and .EXE files", lang: lang),
        cfg.isApkForwardGuardEnabled
    ))
    entries.append(.photoScamShield(
        theme,
        SafegramConfig.tr(uz: "Rasm OCR qalqoni", ru: "OCR-щит для фото", en: "Photo OCR Shield", lang: lang),
        SafegramConfig.tr(uz: "Rasmdagi soxta jarima, fishing va karta firibgarligini aniqlaydi", ru: "Находит фейковые штрафы, фишинг и мошенничество на фото", en: "Scans photos on-device for phishing, fake fines & scams", lang: lang),
        cfg.isPhotoScamScanEnabled
    ))
    entries.append(.securityInfo(theme, SafegramConfig.tr(
        uz: "777000 login kodlarini (matn va skrinshotda) o'g'irlashdan himoya va 5 soniyalik bank karta qalqoni doimiy faol.",
        ru: "Защита кодов входа 777000 (текст и скриншоты) и 5-секундный щит переводов по картам активны всегда.",
        en: "777000 login OTP protection (text & screenshots) and 5-second bank card guard are always active.",
        lang: lang
    )))

    // 2. Ghost Mode
    if !cfg.isReviewSafeMode {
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
            uz: "Sharpa rejimi yoqilganda tanlangan maxfiylik qoidalari darhol ishga tushadi.",
            ru: "При включении режима невидимки выбранные настройки работают мгновенно.",
            en: "When Ghost Mode is enabled, selected privacy rules take effect immediately.",
            lang: lang
        )))
    }

    // 3. Capabilities Section
    entries.append(.capabilitiesHeader(theme, SafegramConfig.tr(uz: "QO'SHIMCHA IMKONIYATLAR", ru: "ДОПОЛНИТЕЛЬНО", en: "CAPABILITIES", lang: lang)))
    let vaultCount = SafegramHiddenChatsManager.shared.hiddenPeerIds().count
    let vaultLabel = SafegramHiddenChatsManager.shared.isPasscodeConfigured ? "\(vaultCount)" : SafegramConfig.tr(uz: "O'rnatish", ru: "Настроить", en: "Set up", lang: lang)
    entries.append(.hiddenVault(theme, SafegramConfig.tr(uz: "Yashirin chatlar seyfi", ru: "Скрытые чаты (Сейф)", en: "Hidden Chats Vault", lang: lang), vaultLabel))
    entries.append(.showChatId(
        theme,
        SafegramConfig.tr(uz: "Chat va Profil ID", ru: "Показывать ID", en: "Show Chat & User ID", lang: lang),
        SafegramConfig.tr(uz: "Profil va guruh ma'lumotlarida raqamli ID ni ko'rsatadi", ru: "Отображает числовой ID в профилях и группах", en: "Display numeric IDs in profiles and groups", lang: lang),
        cfg.isShowChatId
    ))
    if !cfg.isReviewSafeMode {
        entries.append(.antiDelete(
            theme,
            SafegramConfig.tr(uz: "O'chirilgan xabarlarni saqlash", ru: "Анти-удаление сообщений", en: "Save Deleted Messages", lang: lang),
            SafegramConfig.tr(uz: "Suhbatdosh o'chirgan xabarlarni chatda saqlab qoladi", ru: "Сохраняет сообщения, удаленные собеседником", en: "Keep messages deleted by the other party", lang: lang),
            cfg.isAntiDeleteEnabled
        ))
        entries.append(.editHistory(
            theme,
            SafegramConfig.tr(uz: "Tahrirlangan xabarlar tarixi", ru: "История изменений", en: "Edited Messages History", lang: lang),
            SafegramConfig.tr(uz: "O'zgartirilgan xabarlarning avvalgi matnini saqlaydi", ru: "Сохраняет исходный текст измененных сообщений", en: "Keep original text before a message was edited", lang: lang),
            cfg.isEditHistoryEnabled
        ))
        entries.append(.saveViewOnce(
            theme,
            SafegramConfig.tr(uz: "O'chib ketuvchi medialarni saqlash", ru: "Сохранять таймерные медиа", en: "Save Expiring Media", lang: lang),
            SafegramConfig.tr(uz: "Bir martalik va taymerli rasm/videolarni chatda saqlab qoladi", ru: "Не дает исчезать одноразовым и таймерным фото/видео", en: "Keep view-once and self-destructing photos & videos", lang: lang),
            cfg.isSaveViewOnceEnabled
        ))
    }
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
    let boosterLabel: String
    switch cfg.downloadBoosterMode {
    case .normal: boosterLabel = SafegramConfig.tr(uz: "Oddiy (8x)", ru: "Обычный (8x)", en: "Normal (8x)", lang: lang)
    case .fast: boosterLabel = SafegramConfig.tr(uz: "Tez (12x)", ru: "Быстрый (12x)", en: "Fast (12x)", lang: lang)
    case .turbo: boosterLabel = SafegramConfig.tr(uz: "Turbo (16x)", ru: "Турбо (16x)", en: "Turbo (16x)", lang: lang)
    }
    entries.append(.downloadBooster(theme, SafegramConfig.tr(uz: "Yuklab olish tezligi", ru: "Ускорение загрузки", en: "Download Booster", lang: lang), boosterLabel))

    // 4. About Section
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
        openDownloadBooster: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let lang = presentationData.strings.baseLanguageCode
            let sheet = ActionSheetController(presentationData: presentationData)
            let modes: [(SafegramDownloadBoosterMode, String)] = [
                (.normal, SafegramConfig.tr(uz: "Oddiy (8 oqim)", ru: "Обычный (8 потоков)", en: "Normal (8 streams)", lang: lang)),
                (.fast, SafegramConfig.tr(uz: "Tez (12 oqim)", ru: "Быстрый (12 потоков)", en: "Fast (12 streams)", lang: lang)),
                (.turbo, SafegramConfig.tr(uz: "Turbo (16 oqim)", ru: "Турбо (16 потоков)", en: "Turbo (16 streams)", lang: lang))
            ]
            let items: [ActionSheetItem] = modes.map { mode, label in
                ActionSheetButtonItem(title: label, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    SafegramConfig.shared.downloadBoosterMode = mode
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
            presentControllerImpl?(sheet)
        },
        togglePhotoScam: { v in SafegramConfig.shared.isPhotoScamScanEnabled = v; bump() },
        toggleIosProfileShield: { v in SafegramConfig.shared.isIosProfileShieldEnabled = v; bump() },
        toggleApkForwardGuard: { v in SafegramConfig.shared.isApkForwardGuardEnabled = v; bump() },
        toggleThreatAutoBlock: { v in SafegramConfig.shared.isThreatAutoBlockSender = v; bump() },
        openThreatActions: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let lang = presentationData.strings.baseLanguageCode
            let sheet = ActionSheetController(presentationData: presentationData)
            let modes: [(SafegramThreatDeleteMode, String)] = [
                (.localSanitize, SafegramConfig.tr(uz: "Zararsizlantirish (Tavsiya)", ru: "Обезвредить (Рекомендуется)", en: "Sanitize locally (Recommended)", lang: lang)),
                (.serverForMe, SafegramConfig.tr(uz: "Barcha qurilmalarda o'chirish", ru: "Удалить на всех устройствах", en: "Delete on all my devices", lang: lang)),
                (.serverRevoke, SafegramConfig.tr(uz: "Ikkala tomondan o'chirish", ru: "Удалить для обеих сторон", en: "Delete for both sides", lang: lang)),
                (.none, SafegramConfig.tr(uz: "Faqat ogohlantirish", ru: "Только предупреждение", en: "Alert only (Do not delete)", lang: lang))
            ]
            let items: [ActionSheetItem] = modes.map { mode, label in
                ActionSheetButtonItem(title: label, color: .accent, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    SafegramConfig.shared.threatDeleteMode = mode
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
            presentControllerImpl?(sheet)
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
    return controller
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
    present: @escaping (ViewController) -> Void
) {
    let formatted = SafegramBankManager.formatCardNumber(cardMatch.cleanCard)
    UIPasteboard.general.string = cardMatch.cleanCard

    let apps = SafegramBankManager.availableBankAppsOnDevice()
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
