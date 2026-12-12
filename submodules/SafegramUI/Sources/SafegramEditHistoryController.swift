import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import SafegramCore

/// Edit History as a compact bottom sheet (not a full-screen page): every earlier version with its time, then the
/// current text. "Copy" copies all versions.
public func makeSafegramEditHistoryController(
    context: AccountContext,
    currentText: String,
    history: [SafegramEditedVersion]
) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let lang = presentationData.strings.baseLanguageCode

    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short

    var versions: [(label: String, text: String)] = []
    for (idx, rev) in history.enumerated() {
        let dateStr = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(rev.editedAtUnix)))
        versions.append((label: "#\(idx + 1) · \(dateStr)", text: rev.text))
    }
    if !currentText.isEmpty {
        versions.append((label: SafegramConfig.tr(uz: "Hozirgi", ru: "Текущий", en: "Current", lang: lang), text: currentText))
    }

    let actionSheet = ActionSheetController(presentationData: presentationData)
    var items: [ActionSheetItem] = []
    items.append(ActionSheetTextItem(title: SafegramConfig.tr(uz: "Tahrirlar tarixi", ru: "История правок", en: "Edit History", lang: lang), font: .large, parseMarkdown: false))
    for version in versions {
        items.append(ActionSheetTextItem(title: "\(version.label)\n\(version.text)", parseMarkdown: false))
    }
    items.append(ActionSheetButtonItem(title: SafegramConfig.tr(uz: "Nusxalash", ru: "Копировать", en: "Copy", lang: lang), color: .accent, action: { [weak actionSheet] in
        actionSheet?.dismissAnimated()
        UIPasteboard.general.string = versions.map { "\($0.label)\n\($0.text)" }.joined(separator: "\n\n")
    }))
    actionSheet.setItemGroups([
        ActionSheetItemGroup(items: items),
        ActionSheetItemGroup(items: [
            ActionSheetButtonItem(title: presentationData.strings.Common_Close, color: .accent, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])
    ])
    return actionSheet
}
