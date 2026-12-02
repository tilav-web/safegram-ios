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
    let toggleShowId: (Bool) -> Void
    let toggleAntiDelete: (Bool) -> Void
    let toggleEditHistory: (Bool) -> Void
    let toggleViewOnce: (Bool) -> Void
    let toggleConfirmVoiceVideo: (Bool) -> Void
    let togglePhotoScam: (Bool) -> Void
    let toggleIosProfileShield: (Bool) -> Void
    let toggleApkForwardGuard: (Bool) -> Void
    let openThreatActions: () -> Void
    let openChannel: () -> Void

    init(
        toggleGhostEnable: @escaping (Bool) -> Void,
        toggleGhostActive: @escaping (Bool) -> Void,
        toggleHideRead: @escaping (Bool) -> Void,
        toggleHideVoice: @escaping (Bool) -> Void,
        toggleHideStories: @escaping (Bool) -> Void,
        toggleHideTyping: @escaping (Bool) -> Void,
        toggleShowId: @escaping (Bool) -> Void,
        toggleAntiDelete: @escaping (Bool) -> Void,
        toggleEditHistory: @escaping (Bool) -> Void,
        toggleViewOnce: @escaping (Bool) -> Void,
        toggleConfirmVoiceVideo: @escaping (Bool) -> Void,
        togglePhotoScam: @escaping (Bool) -> Void,
        toggleIosProfileShield: @escaping (Bool) -> Void,
        toggleApkForwardGuard: @escaping (Bool) -> Void,
        openThreatActions: @escaping () -> Void,
        openChannel: @escaping () -> Void
    ) {
        self.toggleGhostEnable = toggleGhostEnable
        self.toggleGhostActive = toggleGhostActive
        self.toggleHideRead = toggleHideRead
        self.toggleHideVoice = toggleHideVoice
        self.toggleHideStories = toggleHideStories
        self.toggleHideTyping = toggleHideTyping
        self.toggleShowId = toggleShowId
        self.toggleAntiDelete = toggleAntiDelete
        self.toggleEditHistory = toggleEditHistory
        self.toggleViewOnce = toggleViewOnce
        self.toggleConfirmVoiceVideo = toggleConfirmVoiceVideo
        self.togglePhotoScam = togglePhotoScam
        self.toggleIosProfileShield = toggleIosProfileShield
        self.toggleApkForwardGuard = toggleApkForwardGuard
        self.openThreatActions = openThreatActions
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
    case iosProfileShield(PresentationTheme, String, Bool)
    case apkForwardGuard(PresentationTheme, String, Bool)
    case photoScamShield(PresentationTheme, String, Bool)
    case securityInfo(PresentationTheme, String)

    case ghostHeader(PresentationTheme, String)
    case ghostEnable(PresentationTheme, String, Bool)
    case ghostActive(PresentationTheme, String, Bool)
    case hideRead(PresentationTheme, String, Bool)
    case hideVoice(PresentationTheme, String, Bool)
    case hideStories(PresentationTheme, String, Bool)
    case hideTyping(PresentationTheme, String, Bool)
    case ghostInfo(PresentationTheme, String)

    case capabilitiesHeader(PresentationTheme, String)
    case showChatId(PresentationTheme, String, Bool)
    case antiDelete(PresentationTheme, String, Bool)
    case editHistory(PresentationTheme, String, Bool)
    case saveViewOnce(PresentationTheme, String, Bool)
    case confirmVoiceVideo(PresentationTheme, String, Bool)

    case aboutHeader(PresentationTheme, String)
    case aboutVersion(PresentationTheme, String, String)
    case aboutChannel(PresentationTheme, String, String)

    var section: ItemListSectionId {
        switch self {
        case .securityHeader, .threatActions, .iosProfileShield, .apkForwardGuard, .photoScamShield, .securityInfo:
            return SafegramSettingsSection.security.rawValue
        case .ghostHeader, .ghostEnable, .ghostActive, .hideRead, .hideVoice, .hideStories, .hideTyping, .ghostInfo:
            return SafegramSettingsSection.ghost.rawValue
        case .capabilitiesHeader, .showChatId, .antiDelete, .editHistory, .saveViewOnce, .confirmVoiceVideo:
            return SafegramSettingsSection.capabilities.rawValue
        case .aboutHeader, .aboutVersion, .aboutChannel:
            return SafegramSettingsSection.about.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .securityHeader: return 1
        case .threatActions: return 2
        case .iosProfileShield: return 3
        case .apkForwardGuard: return 4
        case .photoScamShield: return 5
        case .securityInfo: return 6
        case .ghostHeader: return 10
        case .ghostEnable: return 11
        case .ghostActive: return 12
        case .hideRead: return 13
        case .hideVoice: return 14
        case .hideStories: return 15
        case .hideTyping: return 16
        case .ghostInfo: return 17
        case .capabilitiesHeader: return 20
        case .showChatId: return 21
        case .antiDelete: return 22
        case .editHistory: return 23
        case .saveViewOnce: return 24
        case .confirmVoiceVideo: return 25
        case .aboutHeader: return 30
        case .aboutVersion: return 31
        case .aboutChannel: return 32
        }
    }

    static func ==(lhs: SafegramSettingsEntry, rhs: SafegramSettingsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.securityHeader(t1, s1), .securityHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.threatActions(t1, s1, v1), .threatActions(t2, s2, v2)): return t1 === t2 && s1 == s2 && v1 == v2
        case let (.iosProfileShield(t1, s1, b1), .iosProfileShield(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.apkForwardGuard(t1, s1, b1), .apkForwardGuard(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.photoScamShield(t1, s1, b1), .photoScamShield(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.securityInfo(t1, s1), .securityInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.ghostHeader(t1, s1), .ghostHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.ghostEnable(t1, s1, b1), .ghostEnable(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.ghostActive(t1, s1, b1), .ghostActive(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.hideRead(t1, s1, b1), .hideRead(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.hideVoice(t1, s1, b1), .hideVoice(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.hideStories(t1, s1, b1), .hideStories(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.hideTyping(t1, s1, b1), .hideTyping(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.ghostInfo(t1, s1), .ghostInfo(t2, s2)): return t1 === t2 && s1 == s2
        case let (.capabilitiesHeader(t1, s1), .capabilitiesHeader(t2, s2)): return t1 === t2 && s1 == s2
        case let (.showChatId(t1, s1, b1), .showChatId(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.antiDelete(t1, s1, b1), .antiDelete(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.editHistory(t1, s1, b1), .editHistory(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.saveViewOnce(t1, s1, b1), .saveViewOnce(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
        case let (.confirmVoiceVideo(t1, s1, b1), .confirmVoiceVideo(t2, s2, b2)): return t1 === t2 && s1 == s2 && b1 == b2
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
        case let .iosProfileShield(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleIosProfileShield(v)
            })
        case let .apkForwardGuard(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleApkForwardGuard(v)
            })
        case let .photoScamShield(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.togglePhotoScam(v)
            })
        case let .securityInfo(_, text), let .ghostInfo(_, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .ghostEnable(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleGhostEnable(v)
            })
        case let .ghostActive(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleGhostActive(v)
            })
        case let .hideRead(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideRead(v)
            })
        case let .hideVoice(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideVoice(v)
            })
        case let .hideStories(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideStories(v)
            })
        case let .hideTyping(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleHideTyping(v)
            })
        case let .showChatId(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleShowId(v)
            })
        case let .antiDelete(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleAntiDelete(v)
            })
        case let .editHistory(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleEditHistory(v)
            })
        case let .saveViewOnce(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleViewOnce(v)
            })
        case let .confirmVoiceVideo(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { v in
                arguments.toggleConfirmVoiceVideo(v)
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

    // 1. Security Section (Always visible, App Store compliant core identity)
    entries.append(.securityHeader(theme, SafegramConfig.tr(uz: "XAVFSIZLIK VA QALQONLAR", ru: "БЕЗОПАСНОСТЬ И ЩИТЫ", en: "SECURITY SHIELDS", lang: lang)))
    let modeLabel: String
    switch cfg.threatDeleteMode {
    case .localSanitize: modeLabel = SafegramConfig.tr(uz: "Zararsizlantirish", ru: "Обезвредить", en: "Sanitize", lang: lang)
    case .serverForMe: modeLabel = SafegramConfig.tr(uz: "Menda o'chirish", ru: "Удалить у меня", en: "Delete for me", lang: lang)
    case .serverRevoke: modeLabel = SafegramConfig.tr(uz: "Ikkala tomonda", ru: "У обеих сторон", en: "Both sides", lang: lang)
    case .none: modeLabel = SafegramConfig.tr(uz: "Faqat ogohlantirish", ru: "Только сигнал", en: "Alert only", lang: lang)
    }
    entries.append(.threatActions(theme, SafegramConfig.tr(uz: "Tahdidga qarshi choralar", ru: "Меры при угрозах", en: "Threat Actions", lang: lang), modeLabel))
    entries.append(.iosProfileShield(theme, SafegramConfig.tr(uz: "iOS profil va sertifikat himoyasi (.mobileconfig)", ru: "Защита профилей iOS (.mobileconfig)", en: "iOS Profile & Cert Shield (.mobileconfig)", lang: lang), cfg.isIosProfileShieldEnabled))
    entries.append(.apkForwardGuard(theme, SafegramConfig.tr(uz: ".APK / .EXE viruslarni uzatishdan himoya", ru: "Защита от пересылки .APK / .EXE вирусов", en: "Block .APK / .EXE Malware Forwarding", lang: lang), cfg.isApkForwardGuardEnabled))
    entries.append(.photoScamShield(theme, SafegramConfig.tr(uz: "Rasmdagi firibgarlik va karta OCR qalqoni", ru: "Анти-скам по фото и защита карт (Vision)", en: "Photo Scam & Card OCR Shield", lang: lang), cfg.isPhotoScamScanEnabled))
    entries.append(.securityInfo(theme, SafegramConfig.tr(
        uz: "777000 login kodlarini (OTP) o'g'irlashdan himoya va O'zbekiston bank kartalari 5 soniyalik to'lov qalqoni doimiy faol.",
        ru: "Защита кодов входа 777000 (OTP) и 5-секундный щит переводов по банковским картам активны постоянно.",
        en: "777000 OTP leak prevention and 5-second bank card transfer guard are always active.",
        lang: lang
    )))

    // 2. Ghost Mode & Anti-Delete (Hidden automatically only when remote ReviewSafeMode is enabled)
    if !cfg.isReviewSafeMode {
        entries.append(.ghostHeader(theme, SafegramConfig.tr(uz: "SHARPA REJIMI", ru: "РЕЖИМ НЕВИДИМКИ", en: "GHOST MODE", lang: lang)))
        entries.append(.ghostEnable(theme, SafegramConfig.tr(uz: "Sharpa rejimini yoqish", ru: "Включить режим невидимки", en: "Enable Ghost Mode", lang: lang), cfg.isGhostModeEnabled))
        if cfg.isGhostModeEnabled {
            entries.append(.ghostActive(theme, SafegramConfig.tr(uz: "Sharpa rejimi faol", ru: "Режим невидимки активен", en: "Ghost Mode Active", lang: lang), cfg.isGhostModeActive))
            entries.append(.hideRead(theme, SafegramConfig.tr(uz: "Xabarlarni yashirin o'qish", ru: "Скрывать прочтение", en: "Hide Read Status", lang: lang), cfg.hideReadSetting))
            entries.append(.hideVoice(theme, SafegramConfig.tr(uz: "Ovozli xabarlarni yashirin eshitish", ru: "Слушать голосовые скрытно", en: "Secret Voice/Video Listen", lang: lang), cfg.hideVoiceReadSetting))
            entries.append(.hideStories(theme, SafegramConfig.tr(uz: "Hikoyalarni yashirin ko'rish", ru: "Смотреть истории анонимно", en: "View Stories Anonymously", lang: lang), cfg.hideStoriesSetting))
            entries.append(.hideTyping(theme, SafegramConfig.tr(uz: "Yozmoqda statusini yashirish", ru: "Скрывать статус «печатает»", en: "Hide Typing Status", lang: lang), cfg.hideTypingSetting))
        }
        entries.append(.ghostInfo(theme, SafegramConfig.tr(
            uz: "Xabarlarni bildirmasdan o'qish, ovozli xabarlarni yashirin eshitish va hikoyalarni anonim ko'rish.",
            ru: "Читайте сообщения незаметно и просматривайте истории анонимно.",
            en: "Read messages and view stories without sending read receipts.",
            lang: lang
        )))
    }

    // 3. Capabilities Section
    entries.append(.capabilitiesHeader(theme, SafegramConfig.tr(uz: "QO'SHIMCHA IMKONIYATLAR", ru: "ДОПОЛНИТЕЛЬНО", en: "ADDITIONAL CAPABILITIES", lang: lang)))
    entries.append(.showChatId(theme, SafegramConfig.tr(uz: "Chat va Profil ID ko'rsatish", ru: "Показывать ID чата и профиля", en: "Show Chat & User ID", lang: lang), cfg.isShowChatId))
    if !cfg.isReviewSafeMode {
        entries.append(.antiDelete(theme, SafegramConfig.tr(uz: "O'chirilgan xabarlarni saqlash", ru: "Сохранять удаленные сообщения", en: "Save Deleted Messages", lang: lang), cfg.isAntiDeleteEnabled))
        entries.append(.editHistory(theme, SafegramConfig.tr(uz: "Tahrirlangan xabarlar tarixi", ru: "История изменений сообщений", en: "Edited Messages History", lang: lang), cfg.isEditHistoryEnabled))
        entries.append(.saveViewOnce(theme, SafegramConfig.tr(uz: "Bir martalik medialarni saqlash", ru: "Сохранять одноразовые медиа", en: "Save View-Once Media", lang: lang), cfg.isSaveViewOnceEnabled))
    }
    entries.append(.confirmVoiceVideo(theme, SafegramConfig.tr(uz: "Ovozli/video xabar yuborishni tasdiqlash", ru: "Подтверждать отправку аудио/видео", en: "Confirm Voice/Video Sending", lang: lang), cfg.isConfirmVoiceVideoEnabled))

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
        toggleShowId: { v in SafegramConfig.shared.isShowChatId = v; bump() },
        toggleAntiDelete: { v in SafegramConfig.shared.isAntiDeleteEnabled = v; bump() },
        toggleEditHistory: { v in SafegramConfig.shared.isEditHistoryEnabled = v; bump() },
        toggleViewOnce: { v in SafegramConfig.shared.isSaveViewOnceEnabled = v; bump() },
        toggleConfirmVoiceVideo: { v in SafegramConfig.shared.isConfirmVoiceVideoEnabled = v; bump() },
        togglePhotoScam: { v in SafegramConfig.shared.isPhotoScamScanEnabled = v; bump() },
        toggleIosProfileShield: { v in SafegramConfig.shared.isIosProfileShieldEnabled = v; bump() },
        toggleApkForwardGuard: { v in SafegramConfig.shared.isApkForwardGuardEnabled = v; bump() },
        openThreatActions: {
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let lang = presentationData.strings.baseLanguageCode
            let sheet = ActionSheetController(presentationData: presentationData)
            let modes: [(SafegramThreatDeleteMode, String)] = [
                (.localSanitize, SafegramConfig.tr(uz: "Faqat Safegramda zararsizlantirish (Tavsiya)", ru: "Обезвредить только в Safegram", en: "Sanitize in Safegram only (Recommended)", lang: lang)),
                (.serverForMe, SafegramConfig.tr(uz: "Barcha qurilmalardan o'chirish", ru: "Удалить на всех устройствах", en: "Delete across all devices", lang: lang)),
                (.serverRevoke, SafegramConfig.tr(uz: "Ikkala tomon uchun ham o'chirish", ru: "Удалить для обеих сторон", en: "Delete for both sides", lang: lang)),
                (.none, SafegramConfig.tr(uz: "O'chirilmasin (Faqat ogohlantirish)", ru: "Не удалять (Только предупреждение)", en: "Do not delete (Alert only)", lang: lang))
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

// MARK: - 5-Second Payment Guard Interlock Sheet for iOS Bank Card Transfers

@MainActor
public func presentSafegramPaymentGuard(
    context: AccountContext,
    cardMatch: SafegramCardMatch,
    present: @escaping (ViewController) -> Void
) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode
    let formatted = SafegramBankManager.formatCardNumber(cardMatch.cleanCard)

    let warningTitle = SafegramConfig.tr(
        uz: "🛡️ Safegram To'lov Qalqoni (\(cardMatch.bankName))",
        ru: "🛡️ Защита перевода Safegram (\(cardMatch.bankName))",
        en: "🛡️ Safegram Payment Guard (\(cardMatch.bankName))",
        lang: lang
    )
    let warningText = SafegramConfig.tr(
        uz: "Karta: \(formatted) (\(cardMatch.cardSystem))\n\nDIQQAT: Agar tanishingiz shoshilinch qarz so'rayotgan bo'lsa yoki yutuq/investitsiya va'da qilinsa, pul o'tkazishdan oldin albatta ovozli qo'ng'iroq qilib tekshiring! Karta raqami nusxalandi.",
        ru: "Карта: \(formatted) (\(cardMatch.cardSystem))\n\nВНИМАНИЕ: Если знакомый срочно просит в долг или обещают выигрыш — позвоните и убедитесь лично перед переводом! Номер карты скопирован.",
        en: "Card: \(formatted) (\(cardMatch.cardSystem))\n\nWARNING: Always verify urgent money requests via voice call before transferring funds! Card number copied.",
        lang: lang
    )

    UIPasteboard.general.string = cardMatch.cleanCard

    // Enforce 5-second reflection delay before launching banking app P2P transfer
    let apps = SafegramBankManager.availableBankAppsOnDevice()
    let sheet = ActionSheetController(presentationData: presentationData)
    var actionItems: [ActionSheetItem] = [
        ActionSheetTextItem(title: "\(warningTitle)\n\n\(warningText)")
    ]

    for app in apps {
        actionItems.append(ActionSheetButtonItem(title: "\(app.name) (5s...)", color: .accent, action: { [weak sheet] in
            sheet?.dismissAnimated()
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                let target = app.p2pUrlTemplate.replacingOccurrences(of: "{card}", with: cardMatch.cleanCard)
                if let url = URL(string: target) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
        }))
    }

    sheet.setItemGroups([
        ActionSheetItemGroup(items: actionItems),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })
        ])
    ])
    present(sheet)
}
