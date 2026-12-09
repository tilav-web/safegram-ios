import Foundation
import CoreGraphics

public enum SafegramLensEntityKind: String, Equatable {
    case bankCard
    case phone
    case url
    case username
    case email
}

public struct SafegramLensEntity: Equatable {
    public let kind: SafegramLensEntityKind
    public let rawText: String
    public let normalizedValue: String
    public let isDangerous: Bool
    public let bankName: String?
    public let cardSystem: String?
}

public enum SafegramSensitiveKind: String, Equatable {
    case bankCardFull
    case bankCardMiddle8
    case uzBankAccount20
    case pinflJshshir14
    case uzPassport
    case cvvCvc
    case phone
    case otpCode
    case password
}

public struct SafegramSensitiveRegion: Equatable {
    public let kind: SafegramSensitiveKind
    public let matchedText: String
    /// Normalized Vision bounding box (origin bottom-left, 0..1)
    public let normalizedBoundingBox: CGRect
}

public final class SafegramLensEntityExtractor {
    private static let phoneRegex = try! NSRegularExpression(
        pattern: "(?<!\\d)(\\+?998[\\s\\-()]?\\d{2}[\\s\\-()]?\\d{3}[\\s\\-]?\\d{2}[\\s\\-]?\\d{2}|\\b(?:90|91|93|94|95|97|98|99|88|77|50|33|20)[\\s\\-]?\\d{3}[\\s\\-]?\\d{2}[\\s\\-]?\\d{2})(?!\\d)",
        options: []
    )

    private static let usernameRegex = try! NSRegularExpression(
        pattern: "(?<![A-Za-z0-9._%+-])@([A-Za-z][A-Za-z0-9_]{3,31})\\b",
        options: []
    )

    private static let emailRegex = try! NSRegularExpression(
        pattern: "\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,12}\\b",
        options: []
    )

    private static let uzAccount20Regex = try! NSRegularExpression(
        pattern: "(?<!\\d)((?:2020|2261|2262|2260|2310|2320|2340|2350|1610|1990)\\d{16})(?!\\d)",
        options: []
    )

    private static let pinfl14Regex = try! NSRegularExpression(
        pattern: "(?<!\\d)([3-6]\\d{13})(?!\\d)",
        options: []
    )

    private static let uzPassportRegex = try! NSRegularExpression(
        pattern: "\\b((?:AA|AB|AC|AD|AE|FA|KA|XS)[\\s\\-]?\\d{7})\\b",
        options: []
    )

    private static let cvvRegex = try! NSRegularExpression(
        pattern: "(?i)(?:cvv|cvc|cvv2|security\\s*code)\\s*[:#\\-]?\\s*(\\d{3,4})\\b",
        options: []
    )

    private static let contextualOtpRegex = try! NSRegularExpression(
        pattern: "(?i)(?:kod|code|код|sms|смс|otp|pin|пин)\\s*[:#\\-]?\\s*(\\d{4,6})\\b",
        options: []
    )

    private static let passwordRegex = try! NSRegularExpression(
        pattern: "(?i)(?:parol|password|pass|пароль)\\s*[:=]\\s*(\\S{4,40})",
        options: []
    )

    private static let publicTaxCodeIgnoreTerms: [String] = [
        "ifut", "oked", "mxik", "ифут", "окед", "мхик", "mfo", "мфо", "stir", "стир", "инн", "inn"
    ]

    public static func extractEntities(from lines: [String]) -> [SafegramLensEntity] {
        let fullText = lines.joined(separator: "\n")
        var entities: [SafegramLensEntity] = []
        var seen = Set<String>()

        // 1. Bank Cards (strict Luhn + UZ BIN)
        for card in SafegramBankManager.findCardMatches(in: fullText) {
            let key = "card:\(card.cleanCard)"
            if seen.insert(key).inserted {
                entities.append(SafegramLensEntity(
                    kind: .bankCard,
                    rawText: SafegramBankManager.formatCardNumber(card.cleanCard),
                    normalizedValue: card.cleanCard,
                    isDangerous: false,
                    bankName: card.bankName,
                    cardSystem: card.cardSystem
                ))
            }
        }

        // 2. URLs (with phishing verdict)
        for url in SafegramLinkSecurity.shared.extractUrls(from: fullText) {
            let key = "url:\(url.lowercased())"
            if seen.insert(key).inserted {
                let verdict = SafegramLinkSecurity.shared.inspectUrl(url)
                entities.append(SafegramLensEntity(
                    kind: .url,
                    rawText: url,
                    normalizedValue: url,
                    isDangerous: verdict.isDangerous,
                    bankName: nil,
                    cardSystem: nil
                ))
            }
        }

        let nsRange = NSRange(fullText.startIndex..<fullText.endIndex, in: fullText)

        // 3. Emails
        for match in emailRegex.matches(in: fullText, options: [], range: nsRange) {
            guard let r = Range(match.range, in: fullText) else { continue }
            let val = String(fullText[r])
            let key = "email:\(val.lowercased())"
            if seen.insert(key).inserted {
                entities.append(SafegramLensEntity(kind: .email, rawText: val, normalizedValue: val, isDangerous: false, bankName: nil, cardSystem: nil))
            }
        }

        // 4. Telegram @usernames
        for match in usernameRegex.matches(in: fullText, options: [], range: nsRange) {
            guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: fullText) else { continue }
            let uname = String(fullText[r])
            let key = "user:\(uname.lowercased())"
            if seen.insert(key).inserted {
                entities.append(SafegramLensEntity(kind: .username, rawText: "@\(uname)", normalizedValue: uname, isDangerous: false, bankName: nil, cardSystem: nil))
            }
        }

        // 5. Phone numbers (UZ & formatted)
        for match in phoneRegex.matches(in: fullText, options: [], range: nsRange) {
            guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: fullText) else { continue }
            let raw = String(fullText[r])
            var digits = String(raw.filter { $0.isNumber })
            if digits.count == 9 {
                digits = "998" + digits
            }
            let normalized = "+\(digits)"
            let key = "phone:\(normalized)"
            if seen.insert(key).inserted {
                entities.append(SafegramLensEntity(kind: .phone, rawText: raw, normalizedValue: normalized, isDangerous: false, bankName: nil, cardSystem: nil))
            }
        }

        return entities
    }

    public static func extractSensitiveRegions(
        from regions: [SafegramRecognizedRegion],
        activeOtps: [String] = SafegramLinkSecurity.shared.activeOtpCodes()
    ) -> [SafegramSensitiveRegion] {
        var results: [SafegramSensitiveRegion] = []

        for region in regions {
            let text = region.text
            let lower = text.lowercased()
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            let box = region.normalizedBoundingBox
            let isPublicTaxLine = publicTaxCodeIgnoreTerms.contains { lower.contains($0) }

            // 1. Bank Cards
            for card in SafegramBankManager.findCardMatches(in: text) {
                results.append(SafegramSensitiveRegion(kind: .bankCardFull, matchedText: card.rawCard, normalizedBoundingBox: box))
            }

            // 2. 20-digit UZ Bank Accounts
            for m in uzAccount20Regex.matches(in: text, options: [], range: nsRange) {
                if let r = Range(m.range(at: 1), in: text) {
                    results.append(SafegramSensitiveRegion(kind: .uzBankAccount20, matchedText: String(text[r]), normalizedBoundingBox: box))
                }
            }

            // 3. 14-digit JSHSHIR / PINFL (skip if line is explicitly an IFUT/OKED/MXIK code)
            if !isPublicTaxLine {
                for m in pinfl14Regex.matches(in: text, options: [], range: nsRange) {
                    if let r = Range(m.range(at: 1), in: text) {
                        results.append(SafegramSensitiveRegion(kind: .pinflJshshir14, matchedText: String(text[r]), normalizedBoundingBox: box))
                    }
                }
            }

            // 4. UZ Passport / ID Series
            for m in uzPassportRegex.matches(in: text, options: [], range: nsRange) {
                if let r = Range(m.range(at: 1), in: text) {
                    results.append(SafegramSensitiveRegion(kind: .uzPassport, matchedText: String(text[r]), normalizedBoundingBox: box))
                }
            }

            // 5. CVV / CVC
            for m in cvvRegex.matches(in: text, options: [], range: nsRange) {
                if let r = Range(m.range(at: 1), in: text) {
                    results.append(SafegramSensitiveRegion(kind: .cvvCvc, matchedText: String(text[r]), normalizedBoundingBox: box))
                }
            }

            // 6. Active or contextual OTP / SMS codes (ignoring IFUT/OKED/MXIK)
            let digitsOnly = String(text.filter { $0.isNumber })
            var matchedOtp = false
            for otp in activeOtps where digitsOnly.contains(otp) {
                results.append(SafegramSensitiveRegion(kind: .otpCode, matchedText: otp, normalizedBoundingBox: box))
                matchedOtp = true
            }
            if !matchedOtp && !isPublicTaxLine {
                for m in contextualOtpRegex.matches(in: text, options: [], range: nsRange) {
                    if let r = Range(m.range(at: 1), in: text) {
                        results.append(SafegramSensitiveRegion(kind: .otpCode, matchedText: String(text[r]), normalizedBoundingBox: box))
                    }
                }
            }

            // 7. Inline Passwords
            for m in passwordRegex.matches(in: text, options: [], range: nsRange) {
                if let r = Range(m.range(at: 1), in: text) {
                    results.append(SafegramSensitiveRegion(kind: .password, matchedText: String(text[r]), normalizedBoundingBox: box))
                }
            }

            // 8. Phone Numbers
            for m in phoneRegex.matches(in: text, options: [], range: nsRange) {
                if let r = Range(m.range(at: 1), in: text) {
                    results.append(SafegramSensitiveRegion(kind: .phone, matchedText: String(text[r]), normalizedBoundingBox: box))
                }
            }
        }

        return results
    }
}
