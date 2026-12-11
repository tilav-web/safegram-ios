import Foundation
import TelegramCore
import SafegramCore

// Safegram logic called from `GenerateTextEntities.swift` (`generateTextEntities`, `addLocallyGeneratedEntities`).
// Moved out of the upstream file verbatim (see ios/SAFEGRAM_HOOKS.md).

/// Anti-Fake Banking: marks bank card numbers as `.BankCard` entities, replacing overlapping phone-number entities.
func appendSafegramBankCardEntities(text: String, entities: inout [MessageTextEntity]) {
    guard SafegramConfig.shared.isAntiFakeBankingEnabled else { return }
    let matches = SafegramBankManager.findCardMatches(in: text)
    guard !matches.isEmpty else { return }
    for match in matches {
        let lower = match.range.location
        let upper = match.range.location + match.range.length
        let candidateRange = lower ..< upper
        let overlapsNonPhone = entities.contains { existing in
            existing.type != .PhoneNumber && existing.range.overlaps(candidateRange)
        }
        if overlapsNonPhone {
            continue
        }
        entities.removeAll { existing in
            existing.type == .PhoneNumber && existing.range.overlaps(candidateRange)
        }
        entities.append(MessageTextEntity(range: candidateRange, type: .BankCard))
    }
}
