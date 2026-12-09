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

private enum SafegramEditHistorySection: Int32 {
    case versions
}

private enum SafegramEditHistoryEntry: ItemListNodeEntry {
    case header(PresentationTheme, String)
    case version(Int32, PresentationTheme, String, String)

    var section: ItemListSectionId {
        return SafegramEditHistorySection.versions.rawValue
    }

    var stableId: Int32 {
        switch self {
        case .header: return 1
        case let .version(idx, _, _, _): return 10 + idx
        }
    }

    static func ==(lhs: SafegramEditHistoryEntry, rhs: SafegramEditHistoryEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(t1, s1), .header(t2, s2)): return t1 === t2 && s1 == s2
        case let (.version(i1, t1, a1, b1), .version(i2, t2, a2, b2)): return i1 == i2 && t1 === t2 && a1 == a2 && b1 == b2
        default: return false
        }
    }

    static func <(lhs: SafegramEditHistoryEntry, rhs: SafegramEditHistoryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let copyAction = arguments as! (String) -> Void
        switch self {
        case let .header(_, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .version(_, _, timestampText, bodyText):
            return ItemListDisclosureItem(
                presentationData: presentationData,
                title: bodyText,
                label: timestampText,
                sectionId: self.section,
                style: .blocks,
                disclosureStyle: .none,
                action: {
                    copyAction(bodyText)
                }
            )
        }
    }
}

public func makeSafegramEditHistoryController(
    context: AccountContext,
    currentText: String,
    history: [SafegramEditedVersion]
) -> ViewController {
    let copyAction: (String) -> Void = { text in
        UIPasteboard.general.string = text
    }

    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short

    var dismissImpl: (() -> Void)?

    let signal = context.sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let lang = presentationData.strings.baseLanguageCode
        let theme = presentationData.theme
        var entries: [SafegramEditHistoryEntry] = [
            .header(theme, SafegramConfig.tr(uz: "TAHRIRLANGAN VERSIYALAR (NUSXALASH UCHUN BOSING)", ru: "ИСТОРИЯ ИЗМЕНЕНИЙ (НАЖМИТЕ ДЛЯ КОПИРОВАНИЯ)", en: "EDIT HISTORY (TAP TO COPY)", lang: lang))
        ]
        for (idx, rev) in history.enumerated() {
            let dateStr = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(rev.editedAtUnix)))
            entries.append(.version(Int32(idx), theme, "#\(idx + 1) • \(dateStr)", rev.text))
        }
        if !currentText.isEmpty {
            entries.append(.version(Int32(history.count + 1), theme, SafegramConfig.tr(uz: "Hozirgi", ru: "Текущий", en: "Current", lang: lang), currentText))
        }

        let state = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(SafegramConfig.tr(uz: "Tahrirlar tarixi", ru: "История правок", en: "Edit History", lang: lang)),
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
        return (state, (listState, copyAction))
    }

    let controller = ItemListController(context: context, state: signal)
    controller.navigationPresentation = .modal
    dismissImpl = { [weak controller] in
        controller?.dismiss()
    }
    return controller
}
