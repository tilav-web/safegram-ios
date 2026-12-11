import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramPresentationData
import PresentationDataUtils
import OverlayStatusController
import AccountContext
import ImageContentAnalysis
import SafegramCore
import SafegramUI

// Safegram additions to the photo gallery's Live Text overlay (`RecognizedContentContainer` in
// Items/ChatImageGalleryItem.swift, hooks listed in SAFEGRAM_HOOKS.md):
// - bank cards (Luhn + supported BIN), phone numbers, links, @usernames and emails found in the recognized text are
//   outlined on the image and open Safegram's quick actions on tap (SafegramUI/Sources/SafegramEntityActions.swift);
// - "Translate" in the text selection menu uses SafegramTranslator first.

private let safegramEntityColor = UIColor(rgb: 0x10b981)
private let safegramDangerousEntityColor = UIColor(rgb: 0xff3b30)

private struct SafegramRecognizedEntity {
    let entity: SafegramLensEntity
    /// Normalized (Vision) rects of the words the entity covers, or of its whole line.
    let rects: [RecognizedContent.Rect]
}

/// Outlines the entities and handles taps on them. Its parent gives it the parent's bounds as its frame, so a point in
/// the parent's coordinate space is a point in its own.
///
/// The node itself takes no touches (text selection keeps working on the words below it): its tap recognizer sits on
/// the parent's view, receives only touches that start on an entity and recognizes together with the selection's
/// recognizer. A press held long enough to start a text selection does not open the actions.
final class SafegramRecognizedEntitiesNode: ASDisplayNode, UIGestureRecognizerDelegate {
    private let entities: [SafegramRecognizedEntity]
    private let isSuspiciousContext: Bool

    private var highlightLayers: [CAShapeLayer] = []
    private var entityFrames: [CGRect] = []

    private var context: AccountContext?
    private var present: ((ViewController) -> Void)?
    private var openUrl: ((String) -> Void)?

    private var touchStartTimestamp: Double = 0.0

    /// Adds the node to `parent` when the recognized text has at least one entity. Returns nil (and adds nothing)
    /// otherwise, so the overlay stays exactly upstream's.
    static func attach(to parent: ASDisplayNode, recognitions: [RecognizedContent]) -> SafegramRecognizedEntitiesNode? {
        var lines: [(text: String, words: [(Range<String.Index>, RecognizedContent.Rect)], rect: RecognizedContent.Rect)] = []
        for recognition in recognitions {
            if case let .text(text, words) = recognition.content {
                lines.append((text, words, recognition.rect))
            }
        }
        let fullText = lines.map { $0.text }.joined(separator: "\n")
        guard !lines.isEmpty, !SafegramLensEntityExtractor.extractEntities(from: [fullText]).isEmpty else {
            return nil
        }

        var entities: [SafegramRecognizedEntity] = []
        var foundCards = Set<String>()
        for line in lines {
            for entity in SafegramLensEntityExtractor.extractEntities(from: [line.text]) {
                if entity.kind == .bankCard {
                    foundCards.insert(entity.normalizedValue)
                }
                var rects: [RecognizedContent.Rect] = []
                if let range = safegramLocate(entity, in: line.text) {
                    rects = line.words.filter { $0.0.overlaps(range) }.map { $0.1 }
                }
                if rects.isEmpty {
                    rects = [line.rect]
                }
                entities.append(SafegramRecognizedEntity(entity: entity, rects: rects))
            }
        }
        // A card number that Vision split into two neighbouring observations ("8600 1234" | "5678 9012").
        if lines.count > 1 {
            for i in 0 ..< lines.count - 1 {
                let joined = lines[i].text + " " + lines[i + 1].text
                let hasNewCard = SafegramBankManager.findCardMatches(in: joined).contains(where: { !foundCards.contains($0.cleanCard) })
                if !hasNewCard {
                    continue
                }
                for entity in SafegramLensEntityExtractor.extractEntities(from: [joined]) where entity.kind == .bankCard && !foundCards.contains(entity.normalizedValue) {
                    foundCards.insert(entity.normalizedValue)
                    entities.append(SafegramRecognizedEntity(entity: entity, rects: [lines[i].rect, lines[i + 1].rect]))
                }
            }
        }
        if entities.isEmpty {
            return nil
        }

        let node = SafegramRecognizedEntitiesNode(
            entities: entities,
            isSuspiciousContext: SafegramBankManager.isPaymentRequestSuspicious(in: fullText)
        )
        parent.addSubnode(node)
        return node
    }

    private init(entities: [SafegramRecognizedEntity], isSuspiciousContext: Bool) {
        self.entities = entities
        self.isSuspiciousContext = isSuspiciousContext

        super.init()

        self.isUserInteractionEnabled = false
    }

    /// `present` shows a controller above the gallery; `openUrl` opens a URL through the gallery's normal link
    /// handling (it dismisses the gallery and resolves t.me links in-app).
    func configure(context: AccountContext, present: @escaping (ViewController) -> Void, openUrl: @escaping (String) -> Void) {
        self.context = context
        self.present = present
        self.openUrl = openUrl
    }

    override func layout() {
        super.layout()

        let size = self.bounds.size
        guard size.width > 0.0, size.height > 0.0 else {
            return
        }

        self.entityFrames = self.entities.map { entity in
            var result = CGRect.null
            for rect in entity.rects {
                result = result.union(rect.convertTo(size: size).boundingFrame)
            }
            return result.insetBy(dx: -3.0, dy: -2.0)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while self.highlightLayers.count < self.entities.count {
            let layer = CAShapeLayer()
            layer.lineWidth = 1.5
            self.layer.addSublayer(layer)
            self.highlightLayers.append(layer)
        }
        for i in 0 ..< self.entities.count {
            let layer = self.highlightLayers[i]
            let frame = self.entityFrames[i]
            let color = self.entities[i].entity.isDangerous ? safegramDangerousEntityColor : safegramEntityColor
            layer.frame = CGRect(origin: CGPoint(), size: size)
            layer.path = UIBezierPath(roundedRect: frame, cornerRadius: min(5.0, frame.height / 3.0)).cgPath
            layer.fillColor = color.withAlphaComponent(0.16).cgColor
            layer.strokeColor = color.cgColor
        }
        CATransaction.commit()
    }

    /// Called by the parent once its view is loaded; `view` is the parent's view.
    func installTapRecognizer(on view: UIView) {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(self.tapGesture(_:)))
        recognizer.delegate = self
        view.addGestureRecognizer(recognizer)
    }

    private func entityIndex(at point: CGPoint) -> Int? {
        let hitIndex = self.entityFrames.firstIndex(where: { $0.contains(point) }) ?? self.entityFrames.firstIndex(where: { $0.insetBy(dx: -8.0, dy: -8.0).contains(point) })
        guard let index = hitIndex, index < self.entities.count else {
            return nil
        }
        return index
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard self.entityIndex(at: touch.location(in: gestureRecognizer.view)) != nil else {
            return false
        }
        self.touchStartTimestamp = CACurrentMediaTime()
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc private func tapGesture(_ recognizer: UITapGestureRecognizer) {
        guard case .ended = recognizer.state else {
            return
        }
        // The text selection starts after 0.3s of pressing (RecognizedTextSelectionNode).
        guard CACurrentMediaTime() - self.touchStartTimestamp < 0.3 else {
            return
        }
        guard let context = self.context, let present = self.present, let openUrl = self.openUrl else {
            return
        }
        guard let index = self.entityIndex(at: recognizer.location(in: recognizer.view)) else {
            return
        }
        presentSafegramEntityActions(
            context: context,
            entity: self.entities[index].entity,
            isSuspiciousContext: self.isSuspiciousContext,
            present: present,
            openUrl: openUrl
        )
    }
}

private func safegramLocate(_ entity: SafegramLensEntity, in text: String) -> Range<String.Index>? {
    if entity.kind == .bankCard {
        guard let match = SafegramBankManager.findCardMatches(in: text).first(where: { $0.cleanCard == entity.normalizedValue }) else {
            return nil
        }
        return Range(match.range, in: text)
    }
    var candidates: [String] = [entity.rawText]
    // Links come back with a scheme ("http://example.uz") that the image may not show.
    if let schemeRange = entity.rawText.range(of: "://") {
        let tail = String(entity.rawText[schemeRange.upperBound...])
        candidates.append(tail)
        if tail.hasSuffix("/") {
            candidates.append(String(tail.dropLast()))
        }
    }
    for candidate in candidates where !candidate.isEmpty {
        if let range = text.range(of: candidate, options: .caseInsensitive) {
            return range
        }
    }
    return nil
}

/// "Translate" in the Live Text selection menu: Safegram's translator into the app language (Uzbek when unknown),
/// shown in an alert with Copy. When it is rate limited or does not support the language, upstream's translation
/// screen (`fallback`) opens instead; after another error the alert offers it.
func safegramTranslateRecognizedText(_ text: String, presentationData: PresentationData, present: @escaping (ViewController, Any?) -> Void, fallback: @escaping () -> Void) {
    let lang = presentationData.strings.baseLanguageCode
    let targetLanguage = lang.isEmpty ? "uz" : lang
    let alertTheme = AlertControllerTheme(presentationData: presentationData)

    // "On-device translation only": the text never goes to Safegram's online translator.
    if SafegramConfig.shared.isOnDeviceTranslationOnly {
        fallback()
        return
    }

    let progressController = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: nil))
    present(progressController, nil)

    SafegramTranslator.shared.translate(text, from: nil, to: targetLanguage, completion: { result in
        progressController.dismiss()
        switch result {
        case let .success(translation):
            let alert = standardTextAlertController(theme: alertTheme, title: SafegramConfig.tr(uz: "🌐 Tarjima", ru: "🌐 Перевод", en: "🌐 Translation", lang: lang), text: translation, actions: [
                TextAlertAction(type: .genericAction, title: SafegramConfig.tr(uz: "Nusxalash", ru: "Копировать", en: "Copy", lang: lang), action: {
                    UIPasteboard.general.string = translation
                }),
                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_Close, action: {})
            ])
            present(alert, nil)
        case .failure(.rateLimited), .failure(.unsupported):
            fallback()
        case .failure:
            let alert = standardTextAlertController(theme: alertTheme, title: nil, text: SafegramConfig.tr(uz: "Tarjima qilib bo'lmadi. Internet aloqasini tekshiring.", ru: "Не удалось перевести. Проверьте подключение к интернету.", en: "Could not translate. Check your internet connection.", lang: lang), actions: [
                TextAlertAction(type: .genericAction, title: SafegramConfig.tr(uz: "Telegram tarjimasi", ru: "Перевод Telegram", en: "Telegram translation", lang: lang), action: {
                    fallback()
                }),
                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_Close, action: {})
            ])
            present(alert, nil)
        }
    })
}
