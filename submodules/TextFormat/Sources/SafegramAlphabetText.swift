import Foundation
import TelegramCore
import SafegramCore

// Safegram: messages in the alphabet the user chose (Safegram Settings > Message Alphabet). Only what is drawn is
// converted; the message keeps its text, so editing, forwarding, quoting and the scam checks use the original.
// See ios/SAFEGRAM_HOOKS.md.

public func safegramAlphabetId(_ id: EngineMessage.Id) -> SafegramAlphabetOriginals.Id {
    return SafegramAlphabetOriginals.Id(peerId: id.peerId.toInt64(), namespace: id.namespace, id: id.id)
}

/// `text` and its entities as they are drawn; nil when they are drawn as they are.
public func safegramDrawnText(_ text: String, entities: [MessageTextEntity]?, messageId: EngineMessage.Id) -> (drawn: SafegramAlphabet.Drawn, entities: [MessageTextEntity]?)? {
    let alphabet = SafegramConfig.shared.messageAlphabet
    guard alphabet != .original, !text.isEmpty, !SafegramAlphabetOriginals.shared.contains(safegramAlphabetId(messageId)) else {
        return nil
    }
    let keep = (entities ?? []).filter({ !safegramIsPlainText($0.type) }).map(\.range)
    guard let drawn = alphabet.convert(text, keep: keep) else {
        return nil
    }
    let drawnEntities = entities?.map { entity -> MessageTextEntity in
        let lower = drawn.drawnOffset(entity.range.lowerBound)
        return MessageTextEntity(range: lower ..< max(lower, drawn.drawnOffset(entity.range.upperBound)), type: entity.type)
    }
    return (drawn, drawnEntities)
}

/// Formatting over ordinary words. The rest (links, names, code, dates, custom emoji) stays as it is written.
private func safegramIsPlainText(_ type: MessageTextEntityType) -> Bool {
    switch type {
    case .Bold, .Italic, .Strikethrough, .Underline, .Spoiler, .BlockQuote, .TextUrl:
        return true
    default:
        return false
    }
}
