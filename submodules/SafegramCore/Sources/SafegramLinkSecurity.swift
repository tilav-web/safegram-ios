import Foundation

public struct SafegramUrlVerdict: Equatable {
    public let isDangerous: Bool
    public let isHighRisk: Bool
    public let reasonCode: String
    public let localizedAlert: String

    public static let safe = SafegramUrlVerdict(
        isDangerous: false,
        isHighRisk: false,
        reasonCode: "SAFE",
        localizedAlert: ""
    )
}

public final class SafegramLinkSecurity {
    public static let shared = SafegramLinkSecurity()

    public static let telegramServicePeerId: Int64 = 777000
    public static let otpValiditySeconds: TimeInterval = 15 * 60

    private let lock = NSLock()
    private var activeOtps: [String: Date] = [:]

    private static let otpRegex = try! NSRegularExpression(
        pattern: "(?:login\\s+code|login\\s+kodi|код\\s+для\\s+входа|confirmation\\s+code|tasdiqlash\\s+kodi|verification\\s+code|\\bkod\\b|\\bcode\\b|код)\\s*[:\\-]?\\s*([0-9\\-]{5,8})",
        options: [.caseInsensitive]
    )

    private static let ipv4HostRegex = try! NSRegularExpression(
        pattern: "^\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}$",
        options: []
    )

    /// Official Uzbekistan banking, government, and Telegram domains protected against typosquatting/phishing
    private static let protectedBrands: [(brand: String, officialDomains: Set<String>)] = [
        ("click", ["click.uz", "my.click.uz"]),
        ("payme", ["payme.uz", "checkout.paycom.uz"]),
        ("uzumbank", ["uzumbank.uz", "uzum.uz"]),
        ("kapitalbank", ["kapitalbank.uz"]),
        ("anorbank", ["anorbank.uz"]),
        ("tbcbank", ["tbcbank.uz"]),
        ("openbudget", ["openbudget.uz"]),
        ("mygov", ["my.gov.uz", "gov.uz", "id.egov.uz"]),
        ("telegram", ["telegram.org", "t.me", "telegram.me", "fragment.com", "telegra.ph"])
    ]

    private static let suspiciousTlds: Set<String> = [
        "xyz", "top", "icu", "buzz", "cfd", "sbs", "click", "shop", "site", "online", "live", "monster", "tk", "ml", "ga", "cf"
    ]

    public init() {}

    // MARK: - 777000 Telegram Login OTP Theft Shield

    /// Records any 5-6 digit login code received from Telegram Service Notifications (`777000`) within the last 15 minutes.
    @discardableResult
    public func inspectIncomingServiceMessage(peerId: Int64, text: String, messageDate: Date = Date(), now: Date = Date()) -> String? {
        guard peerId == Self.telegramServicePeerId else { return nil }
        guard now.timeIntervalSince(messageDate) < Self.otpValiditySeconds else { return nil }

        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = Self.otpRegex.firstMatch(in: text, options: [], range: nsRange),
              match.numberOfRanges > 1,
              let codeRange = Range(match.range(at: 1), in: text) else {
            return nil
        }

        let cleanDigits = text[codeRange].filter { $0.isNumber }
        guard cleanDigits.count >= 5 && cleanDigits.count <= 6 else { return nil }

        let expiry = messageDate.addingTimeInterval(Self.otpValiditySeconds)
        guard expiry > now else { return nil }

        lock.lock()
        activeOtps[cleanDigits] = expiry
        pruneExpiredLocked(now: now)
        lock.unlock()
        return cleanDigits
    }

    /// Blocks outgoing messages or forwards if they leak an active Telegram login OTP to another user, group, or bot.
    public func shouldBlockOutgoingTextForOtpLeak(
        outgoingText: String,
        targetPeerId: Int64,
        savedMessagesPeerId: Int64?,
        now: Date = Date()
    ) -> Bool {
        if let selfId = savedMessagesPeerId, targetPeerId == selfId {
            return false
        }
        lock.lock()
        pruneExpiredLocked(now: now)
        let currentCodes = Array(activeOtps.keys)
        lock.unlock()

        guard !currentCodes.isEmpty else { return false }

        // Normalize obfuscated spacing/hyphens like "1 2 3 4 5" or "12-345" that scam bots instruct victims to type!
        let strippedDigits = outgoingText.filter { $0.isNumber }
        for code in currentCodes {
            if outgoingText.contains(code) || strippedDigits.contains(code) {
                return true
            }
        }
        return false
    }

    public func clearActiveOtpsForTesting() {
        lock.lock()
        activeOtps.removeAll()
        lock.unlock()
    }

    private func pruneExpiredLocked(now: Date) {
        activeOtps = activeOtps.filter { $0.value > now }
    }

    // MARK: - Phishing, Homograph & Dangerous Link Inspection

    public func extractUrls(from text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, options: [], range: range).compactMap { result in
            result.url?.absoluteString
        }
    }

    public func inspectUrl(_ rawUrl: String, lang: String? = nil) -> SafegramUrlVerdict {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .safe }

        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: normalized), let rawHost = url.host?.lowercased(), !rawHost.isEmpty else {
            return .safe
        }

        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let pathLower = url.path.lowercased()

        // 1. Direct Malware / Rogue iOS Profile Download Link
        if pathLower.hasSuffix(".mobileconfig") || pathLower.hasSuffix(".mobileprovision") || pathLower.hasSuffix(".apk") || pathLower.hasSuffix(".exe") || pathLower.hasSuffix(".ipa") {
            return SafegramUrlVerdict(
                isDangerous: true,
                isHighRisk: true,
                reasonCode: "MALWARE_DOWNLOAD_URL",
                localizedAlert: SafegramConfig.tr(
                    uz: "Xavfli havola! Ushbu manzil zararli dastur yoki iOS tizim profilini (.mobileconfig / .apk) yuklab olishga urinmoqda.",
                    ru: "Опасная ссылка! Попытка загрузки вредоносного файла или системного профиля iOS (.mobileconfig / .apk).",
                    en: "Dangerous link! Attempts to download malware or a rogue iOS profile (.mobileconfig / .apk).",
                    lang: lang
                )
            )
        }

        // 2. Raw IPv4 Phishing Server
        let hostRange = NSRange(host.startIndex..<host.endIndex, in: host)
        if Self.ipv4HostRegex.firstMatch(in: host, options: [], range: hostRange) != nil {
            return SafegramUrlVerdict(
                isDangerous: true,
                isHighRisk: true,
                reasonCode: "RAW_IP_HOST",
                localizedAlert: SafegramConfig.tr(
                    uz: "Shubhali IP-manzilli havola (\(host))! Rasmiy banklar va davlat xizmatlari hech qachon bunday manzildan foydalanmaydi.",
                    ru: "Подозрительная IP-ссылка (\(host))! Официальные банки и сервисы никогда не используют прямые IP-адреса.",
                    en: "Suspicious raw IP address link (\(host))! Likely a phishing server.",
                    lang: lang
                )
            )
        }

        // 3. Punycode / IDN Homograph Attack (e.g. xn--clck-epa.uz)
        if host.contains("xn--") {
            return SafegramUrlVerdict(
                isDangerous: true,
                isHighRisk: true,
                reasonCode: "IDN_HOMOGRAPH",
                localizedAlert: SafegramConfig.tr(
                    uz: "Qalbaki (homograf) domen aniqlandi! Firibgarlar harflarni almashtirib rasmiy saytni soxtalashtirgan bo'lishi mumkin.",
                    ru: "Обнаружен поддельный домен-двойник (Punycode)! Возможна фишинговая атака.",
                    en: "Lookalike IDN domain detected! Possible homograph phishing site.",
                    lang: lang
                )
            )
        }

        // 4. Protected Uzbek Banking / OpenBudget / Telegram Brand Impersonation
        let normalizedSkeleton = Self.skeletonizeHomoglyphs(host)
        for entry in Self.protectedBrands {
            let isOfficial = entry.officialDomains.contains { official in
                host == official || host.hasSuffix("." + official)
            }
            if !isOfficial && (host.contains(entry.brand) || normalizedSkeleton.contains(entry.brand)) {
                return SafegramUrlVerdict(
                    isDangerous: true,
                    isHighRisk: true,
                    reasonCode: "BRAND_PHISHING_\(entry.brand.uppercased())",
                    localizedAlert: SafegramConfig.tr(
                        uz: "FISHING XAVFI! «\(host)» manzili rasmiy \(entry.brand.capitalized) sayti EMAS! Karta raqami yoki SMS kodingizni aslo kiritmang!",
                        ru: "ФИШИНГ! Сайт «\(host)» НЕ является официальным сервисом \(entry.brand.capitalized)! Не вводите код или данные карты!",
                        en: "PHISHING ALERT! '\(host)' is NOT the official \(entry.brand.capitalized) website! Never enter your SMS code or card details!",
                        lang: lang
                    )
                )
            }
        }

        // 5. High-risk disposable TLD + login/bonus/prize keywords
        let tld = host.split(separator: ".").last.map(String.init) ?? ""
        if Self.suspiciousTlds.contains(tld) && (host.contains("bonus") || host.contains("yutuq") || host.contains("sovga") || host.contains("login") || host.contains("auth") || host.contains("vote") || host.contains("ovoz")) {
            return SafegramUrlVerdict(
                isDangerous: true,
                isHighRisk: false,
                reasonCode: "SUSPICIOUS_TLD_BAIT",
                localizedAlert: SafegramConfig.tr(
                    uz: "Shubhali aksiya/ovoz berish havolasi (\(host))! Telegram akkauntingizni o'g'irlashga qaratilgan fishing sayt bo'lishi mumkin.",
                    ru: "Подозрительная ссылка (\(host))! Возможен фишинг для кражи Telegram-аккаунта.",
                    en: "Suspicious giveaway/voting link (\(host))! Possible Telegram account phishing.",
                    lang: lang
                )
            )
        }

        return .safe
    }

    private static func skeletonizeHomoglyphs(_ input: String) -> String {
        let map: [Character: Character] = [
            "0": "o", "1": "l", "3": "e", "5": "s",
            "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "i", "к": "k"
        ]
        return String(input.map { map[$0] ?? $0 })
    }
}
