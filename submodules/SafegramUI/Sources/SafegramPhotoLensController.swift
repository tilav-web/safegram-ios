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

private struct SafegramLensSnapshot: Equatable {
    let isLoading: Bool
    let scamResult: SafegramPhotoScamResult
    let entities: [SafegramLensEntity]
    let sensitiveRegions: [SafegramSensitiveRegion]
    let exifLocation: SafegramPhotoExifLocation?
    let recognizedLines: [String]
    let smartBlurCopied: Bool
}

private enum SafegramLensSection: Int32 {
    case status
    case entities
    case privacy
    case text
}

private enum SafegramLensEntry: ItemListNodeEntry {
    case header(Int32, SafegramLensSection, PresentationTheme, String)
    case infoText(Int32, SafegramLensSection, PresentationTheme, String)
    case entityRow(Int32, PresentationTheme, SafegramLensEntity)
    case exifRow(PresentationTheme, String, SafegramPhotoExifLocation)
    case smartBlurAction(PresentationTheme, String)
    case copyAllAction(PresentationTheme, String)
    case textLine(Int32, PresentationTheme, String)

    var section: ItemListSectionId {
        switch self {
        case let .header(_, s, _, _), let .infoText(_, s, _, _): return s.rawValue
        case .entityRow: return SafegramLensSection.entities.rawValue
        case .exifRow, .smartBlurAction: return SafegramLensSection.privacy.rawValue
        case .copyAllAction, .textLine: return SafegramLensSection.text.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(id, _, _, _): return id
        case let .infoText(id, _, _, _): return id
        case let .entityRow(idx, _, _): return 100 + idx
        case .exifRow: return 300
        case .smartBlurAction: return 301
        case .copyAllAction: return 400
        case let .textLine(idx, _, _): return 500 + idx
        }
    }

    static func ==(lhs: SafegramLensEntry, rhs: SafegramLensEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(i1, s1, t1, txt1), .header(i2, s2, t2, txt2)): return i1 == i2 && s1 == s2 && t1 === t2 && txt1 == txt2
        case let (.infoText(i1, s1, t1, txt1), .infoText(i2, s2, t2, txt2)): return i1 == i2 && s1 == s2 && t1 === t2 && txt1 == txt2
        case let (.entityRow(i1, t1, e1), .entityRow(i2, t2, e2)): return i1 == i2 && t1 === t2 && e1 == e2
        case let (.exifRow(t1, s1, x1), .exifRow(t2, s2, x2)): return t1 === t2 && s1 == s2 && x1 == x2
        case let (.smartBlurAction(t1, s1), .smartBlurAction(t2, s2)): return t1 === t2 && s1 == s2
        case let (.copyAllAction(t1, s1), .copyAllAction(t2, s2)): return t1 === t2 && s1 == s2
        case let (.textLine(i1, t1, s1), .textLine(i2, t2, s2)): return i1 == i2 && t1 === t2 && s1 == s2
        default: return false
        }
    }

    static func <(lhs: SafegramLensEntry, rhs: SafegramLensEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! SafegramLensArguments
        switch self {
        case let .header(_, _, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .infoText(_, _, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .entityRow(_, _, entity):
            let badge: String
            switch entity.kind {
            case .bankCard: badge = "💳 \(entity.bankName ?? entity.cardSystem ?? "Card")"
            case .phone: badge = "📞 Call"
            case .url: badge = entity.isDangerous ? "⚠️ Phishing" : "🌐 Open"
            case .username: badge = "💬 Safegram"
            case .email: badge = "✉️ Email"
            }
            return ItemListDisclosureItem(presentationData: presentationData, title: entity.rawText, label: badge, sectionId: self.section, style: .blocks, action: {
                args.openEntity(entity)
            })
        case let .exifRow(_, title, loc):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: String(format: "%.4f, %.4f", loc.latitude, loc.longitude), sectionId: self.section, style: .blocks, action: {
                args.openLocation(loc)
            })
        case let .smartBlurAction(_, title):
            return ItemListActionItem(presentationData: presentationData, title: title, kind: .generic, alignment: .center, sectionId: self.section, style: .blocks, action: {
                args.applySmartBlur()
            })
        case let .copyAllAction(_, title):
            return ItemListActionItem(presentationData: presentationData, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                args.copyAllText()
            })
        case let .textLine(_, _, line):
            return ItemListDisclosureItem(presentationData: presentationData, title: line, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.copyText(line)
            })
        }
    }
}

private final class SafegramLensArguments {
    let openEntity: (SafegramLensEntity) -> Void
    let openLocation: (SafegramPhotoExifLocation) -> Void
    let applySmartBlur: () -> Void
    let copyAllText: () -> Void
    let copyText: (String) -> Void

    init(
        openEntity: @escaping (SafegramLensEntity) -> Void,
        openLocation: @escaping (SafegramPhotoExifLocation) -> Void,
        applySmartBlur: @escaping () -> Void,
        copyAllText: @escaping () -> Void,
        copyText: @escaping (String) -> Void
    ) {
        self.openEntity = openEntity
        self.openLocation = openLocation
        self.applySmartBlur = applySmartBlur
        self.copyAllText = copyAllText
        self.copyText = copyText
    }
}

public func makeSafegramPhotoLensController(
    context: AccountContext,
    imageData: Data
) -> ViewController {
    let statePromise = ValuePromise<SafegramLensSnapshot>(
        SafegramLensSnapshot(
            isLoading: true,
            scamResult: .safe,
            entities: [],
            sensitiveRegions: [],
            exifLocation: nil,
            recognizedLines: [],
            smartBlurCopied: false
        ),
        ignoreRepeated: true
    )

    var latestSnapshot = SafegramLensSnapshot(
        isLoading: true,
        scamResult: .safe,
        entities: [],
        sensitiveRegions: [],
        exifLocation: nil,
        recognizedLines: [],
        smartBlurCopied: false
    )

    var presentImpl: ((ViewController) -> Void)?
    var dismissImpl: (() -> Void)?

    SafegramPhotoShield.shared.analyzeImageData(imageData) { scamResult, regions, exif in
        let lines = regions.map { $0.text }
        let entities = SafegramLensEntityExtractor.extractEntities(from: lines)
        let sensitive = SafegramLensEntityExtractor.extractSensitiveRegions(from: regions)
        let snap = SafegramLensSnapshot(
            isLoading: false,
            scamResult: scamResult,
            entities: entities,
            sensitiveRegions: sensitive,
            exifLocation: exif,
            recognizedLines: lines,
            smartBlurCopied: false
        )
        DispatchQueue.main.async {
            latestSnapshot = snap
            statePromise.set(snap)
        }
    }

    let args = SafegramLensArguments(
        openEntity: { entity in
            switch entity.kind {
            case .bankCard:
                if let match = SafegramBankManager.findCardMatches(in: entity.normalizedValue).first {
                    DispatchQueue.main.async {
                        presentSafegramPaymentGuard(
                            context: context,
                            cardMatch: match,
                            isSuspicious: latestSnapshot.scamResult.isScam,
                            present: { c in presentImpl?(c) }
                        )
                    }
                }
            case .phone:
                if let url = URL(string: "tel://\(entity.normalizedValue)") {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            case .url:
                if entity.isDangerous {
                    return
                }
                let raw = entity.normalizedValue.contains("://") ? entity.normalizedValue : "https://\(entity.normalizedValue)"
                if let url = URL(string: raw) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            case .username:
                if let url = URL(string: "https://t.me/\(entity.normalizedValue)") {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            case .email:
                if let url = URL(string: "mailto:\(entity.normalizedValue)") {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
        },
        openLocation: { loc in
            if let url = URL(string: "https://maps.apple.com/?ll=\(loc.latitude),\(loc.longitude)") {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        },
        applySmartBlur: {
            DispatchQueue.global(qos: .userInitiated).async {
                let blurredData = SafegramPhotoShield.applyIrreversibleSmartBlur(
                    to: imageData,
                    regions: latestSnapshot.sensitiveRegions
                ) ?? SafegramPhotoShield.stripExifMetadata(from: imageData)
                if let blurredData = blurredData, let image = UIImage(data: blurredData) {
                    DispatchQueue.main.async {
                        UIPasteboard.general.image = image
                        let updated = SafegramLensSnapshot(
                            isLoading: false,
                            scamResult: latestSnapshot.scamResult,
                            entities: latestSnapshot.entities,
                            sensitiveRegions: latestSnapshot.sensitiveRegions,
                            exifLocation: latestSnapshot.exifLocation,
                            recognizedLines: latestSnapshot.recognizedLines,
                            smartBlurCopied: true
                        )
                        latestSnapshot = updated
                        statePromise.set(updated)
                    }
                }
            }
        },
        copyAllText: {
            UIPasteboard.general.string = latestSnapshot.recognizedLines.joined(separator: "\n")
        },
        copyText: { line in
            UIPasteboard.general.string = line
        }
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, statePromise.get())
    |> map { presentationData, snap -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let theme = presentationData.theme
        var entries: [SafegramLensEntry] = []

        if snap.isLoading {
            entries.append(.infoText(1, .status, theme, SafegramConfig.tr(uz: "🔍 Apple Vision oflayn tahlil qilmoqda...", ru: "🔍 Анализ фото через Apple Vision...", en: "🔍 Scanning photo on-device with Apple Vision...", lang: lang)))
        } else {
            if snap.scamResult.isScam {
                entries.append(.header(2, .status, theme, SafegramConfig.tr(uz: "⚠️ FIRIBGARLIK OGOHLANTIRISHI", ru: "⚠️ ОБНАРУЖЕН СКАМ", en: "⚠️ SCAM ALERT", lang: lang)))
                entries.append(.infoText(3, .status, theme, snap.scamResult.formatAlertMessage(lang: lang)))
            }

            if !snap.entities.isEmpty {
                entries.append(.header(10, .entities, theme, SafegramConfig.tr(uz: "AQLLI TUGMALAR (SMART CHIPS)", ru: "УМНЫЕ ДЕЙСТВИЯ", en: "SMART ENTITIES", lang: lang)))
                for (idx, entity) in snap.entities.enumerated() {
                    entries.append(.entityRow(Int32(idx), theme, entity))
                }
            }

            entries.append(.header(20, .privacy, theme, SafegramConfig.tr(uz: "MAXFIYLIK VA SMART BLUR", ru: "ПРИВАТНОСТЬ И SMART BLUR", en: "PRIVACY & SMART BLUR", lang: lang)))
            if let exif = snap.exifLocation {
                entries.append(.exifRow(theme, SafegramConfig.tr(uz: "📍 EXIF GPS joylashuvi aniqlandi", ru: "📍 Обнаружена GPS-метка EXIF", en: "📍 EXIF GPS Location Found", lang: lang), exif))
            }
            let blurTitle = snap.smartBlurCopied
                ? SafegramConfig.tr(uz: "✅ Smart Blur qo'llandi va buferga nusxalandi!", ru: "✅ Smart Blur применён и скопирован!", en: "✅ Smart Blurred & Copied (EXIF Stripped)!", lang: lang)
                : SafegramConfig.tr(
                    uz: "🛡️ Smart Blur (\(snap.sensitiveRegions.count) ta maxfiy hudud + EXIF tozalash)",
                    ru: "🛡️ Smart Blur (\(snap.sensitiveRegions.count) скрытых зон + очистка EXIF)",
                    en: "🛡️ Smart Blur (\(snap.sensitiveRegions.count) PII regions + Strip EXIF)",
                    lang: lang
                )
            entries.append(.smartBlurAction(theme, blurTitle))

            if !snap.recognizedLines.isEmpty {
                entries.append(.header(30, .text, theme, SafegramConfig.tr(uz: "RASMDAGI MATN (NUSXALASH UCHUN BOSING)", ru: "ТЕКСТ НА ФОТО (НАЖМИТЕ ДЛЯ КОПИРОВАНИЯ)", en: "RECOGNIZED TEXT (TAP TO COPY)", lang: lang)))
                entries.append(.copyAllAction(theme, SafegramConfig.tr(uz: "📋 Barcha matnni nusxalash", ru: "📋 Скопировать весь текст", en: "📋 Copy All Text", lang: lang)))
                for (idx, line) in snap.recognizedLines.prefix(40).enumerated() {
                    entries.append(.textLine(Int32(idx), theme, line))
                }
            } else {
                entries.append(.infoText(31, .text, theme, SafegramConfig.tr(uz: "Rasmda matn topilmadi.", ru: "Текст на фото не найден.", en: "No text detected in image.", lang: lang)))
            }
        }

        let state = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text("🔍 Safegram Photo Lens"),
            leftNavigationButton: ItemListNavigationButton(content: .text(presentationData.strings.Common_Close), style: .regular, enabled: true, action: {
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
    dismissImpl = { [weak controller] in
        controller?.dismiss()
    }
    return controller
}
