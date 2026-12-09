import Foundation
#if canImport(UIKit)
import UIKit
#endif

public struct SafegramBankApp: Codable, Equatable {
    public let name: String
    public let urlSchemeCheck: String
    public let p2pUrlTemplate: String
    public let order: Int

    public init(name: String, urlSchemeCheck: String, p2pUrlTemplate: String, order: Int) {
        self.name = name
        self.urlSchemeCheck = urlSchemeCheck
        self.p2pUrlTemplate = p2pUrlTemplate
        self.order = order
    }
}

public struct SafegramCardMatch: Equatable {
    public let range: NSRange
    public let rawCard: String
    public let cleanCard: String
    public let cardSystem: String
    public let bankName: String
}

public final class SafegramBankManager {
    public static let shared = SafegramBankManager()

    private static let cardRegex = try! NSRegularExpression(
        pattern: "(?<!\\d)((?:8600|9860|5614|4\\d{3}|5[1-5]\\d{2}|222[1-9]|22[3-9]\\d|2[3-6]\\d{2}|27[01]\\d|2720|62\\d{2})[\\s.\\-–—]?\\d{4}[\\s.\\-–—]?\\d{4}[\\s.\\-–—]?\\d{4})(?!\\d)",
        options: []
    )

    private static let binMap: [String: String] = [
        // Uzcard BINs
        "860002": "Agrobank",
        "860003": "Asakabank",
        "860004": "Kapitalbank",
        "860005": "Aloqabank",
        "860006": "Ipak Yo'li Banki",
        "860011": "Xalq Banki",
        "860012": "SQB (O'zsanoatqurilishbank)",
        "860014": "Hamkorbank",
        "860017": "Trastbank",
        "860021": "Ipoteka Bank",
        "860025": "NBU (O'zmilliybank)",
        "860031": "Mikrokreditbank",
        "860033": "Turonbank",
        "860038": "Orient Finans Bank",
        "860048": "Davrbank",
        "860049": "Anorbank",
        "860051": "Infinbank",
        "860053": "SQB",
        "860055": "TBC Bank",
        "860057": "TBC Bank",
        "860059": "Uzum Bank",
        // Humo BINs
        "986001": "NBU (O'zmilliybank)",
        "986002": "Agrobank",
        "986003": "Asakabank",
        "986005": "Aloqabank",
        "986006": "Biznesni Rivojlantirish Banki",
        "986012": "SQB (O'zsanoatqurilishbank)",
        "986014": "Hamkorbank",
        "986016": "Hamkorbank",
        "986017": "Trastbank",
        "986018": "Ipak Yo'li Banki",
        "986019": "Xalq Banki",
        "986021": "Ipoteka Bank",
        "986023": "SQB",
        "986024": "Turonbank",
        "986025": "NBU",
        "986026": "Aloqabank",
        "986027": "Trastbank",
        "986028": "Infinbank",
        "986030": "Davrbank",
        "986031": "Mikrokreditbank",
        "986035": "Agrobank",
        "986050": "Anorbank",
        "986055": "TBC Bank",
        "986060": "Kapitalbank",
        "986088": "Uzum Bank",
        // Virtual & Cobadge Uzcard
        "5614": "Uzcard",
        "6262": "Uzcard UnionPay"
    ]

    public static let defaultIosBankApps: [SafegramBankApp] = [
        SafegramBankApp(name: "Click Up", urlSchemeCheck: "clickup://", p2pUrlTemplate: "https://my.click.uz/clickp2p/{card}", order: 1),
        SafegramBankApp(name: "Payme", urlSchemeCheck: "payme://", p2pUrlTemplate: "payme://p2p/{card}", order: 2),
        SafegramBankApp(name: "Uzum Bank", urlSchemeCheck: "uzumbank://", p2pUrlTemplate: "uzumbank://goto?action=transfer_to_card", order: 3),
        SafegramBankApp(name: "Paynet", urlSchemeCheck: "paynet://", p2pUrlTemplate: "https://app.paynet.uz", order: 4),
        SafegramBankApp(name: "Anorbank", urlSchemeCheck: "anorbank://", p2pUrlTemplate: "anorbank://p2p?card={card}", order: 5),
        SafegramBankApp(name: "TBC Bank", urlSchemeCheck: "tbcbank://", p2pUrlTemplate: "tbcbank://transfer?card={card}", order: 6),
        SafegramBankApp(name: "Kapitalbank", urlSchemeCheck: "kapitalbank://", p2pUrlTemplate: "kapitalbank://p2p?card={card}", order: 7),
        SafegramBankApp(name: "Ipak Yo'li Mobile", urlSchemeCheck: "iym://", p2pUrlTemplate: "iym://", order: 8),
        SafegramBankApp(name: "Zoomrad", urlSchemeCheck: "zoomrad://", p2pUrlTemplate: "https://transfer.zoomrad.uz", order: 9),
        SafegramBankApp(name: "Milliy (NBU)", urlSchemeCheck: "nbu://", p2pUrlTemplate: "nbu://p2p?card={card}", order: 10),
        SafegramBankApp(name: "Agrobank", urlSchemeCheck: "agrobank://", p2pUrlTemplate: "agrobank://p2p?card={card}", order: 11),
        SafegramBankApp(name: "Xalq Banki", urlSchemeCheck: "xalqbank://", p2pUrlTemplate: "xalqbank://p2p?card={card}", order: 12)
    ]

    private let lock = NSLock()
    private var syncedBankApps: [SafegramBankApp] = []

    public init() {}

    public func applyRemoteBankApps(_ apps: [SafegramBankApp]) {
        lock.lock()
        syncedBankApps = apps.sorted { $0.order < $1.order }
        lock.unlock()
    }

    public func currentBankApps() -> [SafegramBankApp] {
        lock.lock()
        let apps = syncedBankApps
        lock.unlock()
        return apps.isEmpty ? Self.defaultIosBankApps : apps
    }

    public static func cleanDigits(_ raw: String) -> String {
        return String(raw.filter { $0.isNumber })
    }

    /// Strict Mod-10 Luhn checksum validation
    public static func isValidLuhn(_ cardNumber: String) -> Bool {
        guard cardNumber.count == 16 else { return false }
        var sum = 0
        var alternate = false
        for ch in cardNumber.reversed() {
            guard let digit = ch.wholeNumberValue else { return false }
            var n = digit
            if alternate {
                n *= 2
                if n > 9 {
                    n = (n % 10) + 1
                }
            }
            sum += n
            alternate.toggle()
        }
        return (sum % 10) == 0
    }

    public static func hasSupportedPrefix(_ clean16: String) -> Bool {
        guard clean16.count == 16 else { return false }
        if clean16.hasPrefix("8600") || clean16.hasPrefix("9860") || clean16.hasPrefix("5614") || clean16.hasPrefix("4") || clean16.hasPrefix("62") {
            return true
        }
        if let p2 = Int(clean16.prefix(2)), (51...55).contains(p2) {
            return true
        }
        if let p4 = Int(clean16.prefix(4)), (2221...2720).contains(p4) {
            return true
        }
        return false
    }

    public static func isValidBankCard(_ raw: String) -> Bool {
        let clean = cleanDigits(raw)
        guard clean.count == 16, hasSupportedPrefix(clean) else { return false }
        // Reject zero-filled placeholders like 8600 0000 0000 000x
        let tailZeros = clean.dropFirst(4).filter { $0 == "0" }.count
        if tailZeros >= 10 {
            return false
        }
        return isValidLuhn(clean)
    }

    public static func formatCardNumber(_ raw: String) -> String {
        let clean = cleanDigits(raw)
        guard clean.count == 16 else { return raw }
        let g1 = clean.prefix(4)
        let g2 = clean.dropFirst(4).prefix(4)
        let g3 = clean.dropFirst(8).prefix(4)
        let g4 = clean.suffix(4)
        return "\(g1) \(g2) \(g3) \(g4)"
    }

    public static func cardSystem(for clean16: String) -> String {
        if clean16.hasPrefix("9860") { return "HUMO" }
        if clean16.hasPrefix("8600") || clean16.hasPrefix("5614") { return "UZCARD" }
        if clean16.hasPrefix("6262") { return "UZCARD / UNIONPAY" }
        if clean16.hasPrefix("4") { return "VISA" }
        if let p2 = Int(clean16.prefix(2)), (51...55).contains(p2) { return "MASTERCARD" }
        if let p4 = Int(clean16.prefix(4)), (2221...2720).contains(p4) { return "MASTERCARD" }
        if clean16.hasPrefix("62") { return "UNIONPAY" }
        return "CARD"
    }

    public static func bankName(for clean16: String, lang: String? = nil) -> String {
        guard clean16.count >= 6 else {
            return SafegramConfig.tr(uz: "O'zbekiston Banki", ru: "Банк", en: "Bank", lang: lang)
        }
        let bin6 = String(clean16.prefix(6))
        if let mapped = binMap[bin6] { return mapped }
        let bin4 = String(clean16.prefix(4))
        if let mapped4 = binMap[bin4] { return mapped4 }
        let sys = cardSystem(for: clean16)
        return SafegramConfig.tr(uz: "\(sys) Banki", ru: "Банк \(sys)", en: "\(sys) Bank", lang: lang)
    }

    private static let coercionKeywords: [String] = [
        "shoshilinch", "шошилинч", "срочно", "tezda", "тезда",
        "kasalxona", "касалхона", "больниц", "operatsiya", "операци",
        "avariya", "авария", "дтп", "qarz", "қарз", "одолжи", "в долг",
        "ertaga qaytaraman", "эртага қайтараман", "завтра верну",
        "hech kimga aytma", "никому не говори", "yutuq", "выигрыш", "urgent", "emergency"
    ]

    public static func isPaymentRequestSuspicious(in text: String) -> Bool {
        let lower = text.lowercased()
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")
        return coercionKeywords.contains { lower.contains($0) }
    }

    public static func findCardMatches(in text: String) -> [SafegramCardMatch] {
        guard !text.isEmpty else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var results: [SafegramCardMatch] = []
        for match in cardRegex.matches(in: text, options: [], range: nsRange) {
            guard match.numberOfRanges > 1, let swiftRange = Range(match.range(at: 1), in: text) else { continue }
            let raw = String(text[swiftRange])
            let clean = cleanDigits(raw)
            if isValidBankCard(clean) {
                results.append(SafegramCardMatch(
                    range: match.range(at: 1),
                    rawCard: raw,
                    cleanCard: clean,
                    cardSystem: cardSystem(for: clean),
                    bankName: bankName(for: clean)
                ))
            }
        }
        return results
    }

    #if canImport(UIKit) && !os(watchOS)
    /// Uses `LSApplicationQueriesSchemes` in `Info.plist` to return installed Uzbek banking apps on the user's iPhone,
    /// falling back to universal HTTPS P2P links (Click Up / Paynet) when none are detected.
    @MainActor
    public static func availableBankAppsOnDevice() -> [SafegramBankApp] {
        let candidates = SafegramBankManager.shared.currentBankApps()
        var installed: [SafegramBankApp] = []
        for app in candidates {
            if let checkUrl = URL(string: app.urlSchemeCheck), UIApplication.shared.canOpenURL(checkUrl) {
                installed.append(app)
            }
        }
        if installed.isEmpty {
            return Array(candidates.prefix(3))
        }
        return installed
    }
    #endif
}
