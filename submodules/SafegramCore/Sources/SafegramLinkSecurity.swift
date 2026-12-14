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

    private static let activeOtpsDefaultsKey = "safegram_active_otps_v2"

    private let lock = NSLock()
    private let defaults: UserDefaults
    private var activeOtps: [String: Date] = [:]

    /// Phrases that only ever introduce a login code. Text may sit between the phrase and the code: Telegram's Russian
    /// message is "Код для входа в Telegram: 12345", so up to 30 non-digit characters on the same line are skipped.
    private static let strongOtpRegex = try! NSRegularExpression(
        pattern: "(?:login\\s+code|login\\s+kodi|kirish\\s+kodi|код\\s+для\\s+входа|код\\s+подтверждения|confirmation\\s+code|tasdiqlash\\s+kodi|verification\\s+code)[^0-9\\n]{0,30}?([0-9][0-9\\-\\s]{4,9})",
        options: [.caseInsensitive]
    )

    /// Range of the code in a login-code message: the strong phrases first, then the bare "code" words.
    static func otpCodeRange(in text: String) -> Range<String.Index>? {
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        for regex in [strongOtpRegex, otpRegex] {
            if let match = regex.firstMatch(in: text, options: [], range: nsRange),
               match.numberOfRanges > 1,
               let codeRange = Range(match.range(at: 1), in: text) {
                return codeRange
            }
        }
        return nil
    }

    private static let otpRegex = try! NSRegularExpression(
        pattern: "(?:login\\s+code|login\\s+kodi|код\\s+для\\s+входа|confirmation\\s+code|tasdiqlash\\s+kodi|verification\\s+code|\\bkod\\b|\\bcode\\b|код)\\s*[:\\-]?\\s*([0-9\\-\\s]{5,10})",
        options: [.caseInsensitive]
    )

    private static let newLoginIgnoreTerms: [String] = [
        "new login", "yangi login", "новый вход", "вход с нового устройства",
        "we detected a login", "akkauntingizga kirildi", "logged into your account"
    ]


    private static let base64TokenRegex = try! NSRegularExpression(
        pattern: "(?<![A-Za-z0-9+/\\-_])[A-Za-z0-9+/\\-_]{6,40}={0,2}(?![A-Za-z0-9+/\\-_])",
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

    private static let shortenerHosts: Set<String> = [
        "bit.ly", "t.co", "clck.ru", "cutt.ly", "tinyurl.com", "rb.gy", "shorturl.at", "goo.gl", "ow.ly", "is.gd", "rebrand.ly", "vk.cc"
    ]

    /// Spelled-out single digits in Uzbek (Latin + Cyrillic), Russian, and English
    private static let wordToDigit: [String: Character] = [
        // Uzbek Latin
        "nol": "0", "bir": "1", "ikki": "2", "uch": "3", "tort": "4", "to'rt": "4",
        "besh": "5", "olti": "6", "yetti": "7", "sakkiz": "8", "toqqiz": "9", "to'qqiz": "9",
        // Uzbek Cyrillic
        "нол": "0", "бир": "1", "икки": "2", "уч": "3", "тўрт": "4", "турт": "4",
        "беш": "5", "олти": "6", "етти": "7", "саккиз": "8", "тўққиз": "9", "туккиз": "9",
        // Russian
        "ноль": "0", "нуль": "0", "один": "1", "раз": "1", "два": "2", "три": "3",
        "четыре": "4", "пять": "5", "шесть": "6", "семь": "7", "восемь": "8", "девять": "9",
        // English
        "zero": "0", "oh": "0", "one": "1", "two": "2", "three": "3",
        "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9"
    ]

    public init(defaults: UserDefaults? = nil) {
        if let defaults = defaults {
            self.defaults = defaults
        } else if let group = UserDefaults(suiteName: SafegramConfig.appGroupSuiteName) {
            self.defaults = group
        } else {
            self.defaults = .standard
        }
        loadPersistedOtps()
    }

    private func loadPersistedOtps(now: Date = Date()) {
        guard let stored = defaults.dictionary(forKey: Self.activeOtpsDefaultsKey) as? [String: Double] else {
            return
        }
        var loaded: [String: Date] = [:]
        for (code, ts) in stored {
            let exp = Date(timeIntervalSince1970: ts)
            if exp > now {
                loaded[code] = exp
            }
        }
        lock.lock()
        activeOtps = loaded
        lock.unlock()
    }

    private func persistOtpsLocked() {
        var dict: [String: Double] = [:]
        for (code, exp) in activeOtps {
            dict[code] = exp.timeIntervalSince1970
        }
        defaults.set(dict, forKey: Self.activeOtpsDefaultsKey)
    }

    // MARK: - 777000 Telegram Login OTP Theft Shield

    /// Records any 5-6 digit login code received from Telegram Service Notifications (`777000`) within the last 15 minutes.
    @discardableResult
    public func inspectIncomingServiceMessage(peerId: Int64, text: String, messageDate: Date = Date(), now: Date = Date()) -> String? {
        guard peerId == Self.telegramServicePeerId else { return nil }
        guard now.timeIntervalSince(messageDate) < Self.otpValiditySeconds else { return nil }

        let lower = text.lowercased()
        if Self.newLoginIgnoreTerms.contains(where: { lower.contains($0) }) {
            return nil
        }

        guard let codeRange = Self.otpCodeRange(in: text) else {
            return nil
        }

        let cleanDigits = String(text[codeRange].filter { $0.isNumber })
        guard cleanDigits.count >= 5 && cleanDigits.count <= 6 else { return nil }

        let expiry = messageDate.addingTimeInterval(Self.otpValiditySeconds)
        guard expiry > now else { return nil }

        lock.lock()
        activeOtps[cleanDigits] = expiry
        pruneExpiredLocked(now: now)
        persistOtpsLocked()
        lock.unlock()
        return cleanDigits
    }

    /// Whether a 777000 message is a login code (not Telegram's "new login" notice), as
    /// `inspectIncomingServiceMessage` decides, without recording the code. The login alerts use it.
    public static func isLoginCodeMessage(_ text: String) -> Bool {
        let lower = text.lowercased()
        if Self.newLoginIgnoreTerms.contains(where: { lower.contains($0) }) {
            return false
        }
        guard let codeRange = Self.otpCodeRange(in: text) else {
            return false
        }
        let digits = text[codeRange].filter { $0.isNumber }
        return digits.count >= 5 && digits.count <= 6
    }

    public func activeOtpCodes(now: Date = Date()) -> [String] {
        lock.lock()
        pruneExpiredLocked(now: now)
        let codes = Array(activeOtps.keys)
        lock.unlock()
        return codes
    }

    /// Checks whether arbitrary text (chat message, OCR output, or WebView form input) contains any active 777000 OTP
    /// even when obfuscated (spaced, hyphenated, reversed, Base64, URL-encoded, emoji/zero-width, or spelled out in UZ/RU/EN).
    public func matchesActiveOtp(in text: String, now: Date = Date()) -> Bool {
        let currentCodes = activeOtpCodes(now: now)
        guard !currentCodes.isEmpty, !text.isEmpty else { return false }

        let normalized = Self.normalizeUnicodeDigitsAndStripInvisibles(text)
        let urlDecoded = normalized.removingPercentEncoding ?? normalized
        let digitsOnly = String(urlDecoded.filter { $0.isNumber })
        let wordsDigits = Self.extractSpelledOutDigits(from: urlDecoded)

        for code in currentCodes {
            let reversedCode = String(code.reversed())
            if urlDecoded.contains(code) || urlDecoded.contains(reversedCode) {
                return true
            }
            if digitsOnly.contains(code) || digitsOnly.contains(reversedCode) {
                return true
            }
            if !wordsDigits.isEmpty && (wordsDigits.contains(code) || wordsDigits.contains(reversedCode)) {
                return true
            }
        }

        // Check Base64-encoded payloads (padded or unpadded)
        let nsRange = NSRange(urlDecoded.startIndex..<urlDecoded.endIndex, in: urlDecoded)
        for match in Self.base64TokenRegex.matches(in: urlDecoded, options: [], range: nsRange) {
            guard let range = Range(match.range, in: urlDecoded) else { continue }
            var token = String(urlDecoded[range])
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let remainder = token.count % 4
            if remainder > 0 {
                token += String(repeating: "=", count: 4 - remainder)
            }
            if let decodedData = Data(base64Encoded: token),
               let decodedStr = String(data: decodedData, encoding: .utf8) {
                let decodedDigits = String(decodedStr.filter { $0.isNumber })
                for code in currentCodes {
                    let reversedCode = String(code.reversed())
                    if decodedStr.contains(code) || decodedDigits.contains(code) || decodedDigits.contains(reversedCode) {
                        return true
                    }
                }
            }
        }

        return false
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
        return matchesActiveOtp(in: outgoingText, now: now)
    }

    /// Detects screenshots of Telegram/Safegram 777000 login code messages directly from OCR text,
    /// even if the active OTP cache has expired or the code arrived before Safegram was launched.
    public static func looksLikeTelegramOtpScreenshotText(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let normalized = normalizeUnicodeDigitsAndStripInvisibles(text)
        let lower = normalized.lowercased()
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")
        if newLoginIgnoreTerms.contains(where: { lower.contains($0) }) {
            return false
        }
        guard let codeRange = otpCodeRange(in: normalized) else {
            return false
        }
        let cleanDigits = String(normalized[codeRange].filter { $0.isNumber })
        guard cleanDigits.count >= 5 && cleanDigits.count <= 6 else { return false }

        let otpContextMarkers = [
            "telegram", "safegram", "телеграм",
            "do not give", "don't give", "never ask", "log in to your",
            "не сообщайте", "никому не", "войти в", "входа в аккаунт",
            "hech kimga", "akkauntingizga", "kirish uchun", "login code", "код для входа", "kirish kodi"
        ]
        return otpContextMarkers.contains { lower.contains($0) }
    }

    public func clearActiveOtpsForTesting() {
        lock.lock()
        activeOtps.removeAll()
        defaults.removeObject(forKey: Self.activeOtpsDefaultsKey)
        lock.unlock()
    }

    private func pruneExpiredLocked(now: Date) {
        let before = activeOtps.count
        activeOtps = activeOtps.filter { $0.value > now }
        if activeOtps.count != before {
            persistOtpsLocked()
        }
    }

    private static func normalizeUnicodeDigitsAndStripInvisibles(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            let v = scalar.value
            // Strip zero-width joiners/spaces, variation selectors, keycap combiner
            if v == 0x200B || v == 0x200C || v == 0x200D || v == 0xFEFF || v == 0xFE0F || v == 0x20E3 || v == 0x00AD {
                continue
            }
            // Fullwidth digits ０..９ -> 0..9
            if (0xFF10...0xFF19).contains(v), let ascii = UnicodeScalar(v - 0xFF10 + 0x30) {
                result.unicodeScalars.append(ascii)
                continue
            }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    private static func extractSpelledOutDigits(from input: String) -> String {
        let lower = input.lowercased()
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "`", with: "'")
        let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).subtracting(CharacterSet(charactersIn: "'"))
        let tokens = lower.components(separatedBy: separators).filter { !$0.isEmpty }
        var out = ""
        for token in tokens {
            if let digit = wordToDigit[token] {
                out.append(digit)
            } else if token.count == 1, let ch = token.first, ch.isNumber {
                out.append(ch)
            }
        }
        return out
    }

    // MARK: - Phishing, Spoofed Links, Shorteners & Dangerous Link Inspection

    public func extractUrls(from text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, options: [], range: range).compactMap { result in
            guard let url = result.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return nil
            }
            return url.absoluteString
        }
    }

    public func isShortenerUrl(_ rawUrl: String) -> Bool {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let host = URL(string: normalized)?.host?.lowercased() else { return false }
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return Self.shortenerHosts.contains(cleanHost)
    }

    /// Detects spoofed Markdown/HTML hyperlinks where visible text looks like `https://my.gov.uz` but points elsewhere.
    public func inspectDisplayedUrl(displayText: String, actualUrl: String, lang: String? = nil) -> SafegramUrlVerdict {
        let baseVerdict = inspectUrl(actualUrl, lang: lang)
        if baseVerdict.isDangerous {
            return baseVerdict
        }
        let displayedUrls = extractUrls(from: displayText)
        guard let firstDisplayed = displayedUrls.first else {
            return .safe
        }
        let normDisp = firstDisplayed.contains("://") ? firstDisplayed : "https://\(firstDisplayed)"
        let normAct = actualUrl.contains("://") ? actualUrl : "https://\(actualUrl)"
        guard let dispHostRaw = URL(string: normDisp)?.host?.lowercased(),
              let actHostRaw = URL(string: normAct)?.host?.lowercased() else {
            return .safe
        }
        let dispHost = dispHostRaw.hasPrefix("www.") ? String(dispHostRaw.dropFirst(4)) : dispHostRaw
        let actHost = actHostRaw.hasPrefix("www.") ? String(actHostRaw.dropFirst(4)) : actHostRaw
        if dispHost != actHost && !actHost.hasSuffix(".\(dispHost)") && !dispHost.hasSuffix(".\(actHost)") {
            return SafegramUrlVerdict(
                isDangerous: true,
                isHighRisk: true,
                reasonCode: "SPOOFED_DISPLAY_URL",
                localizedAlert: SafegramConfig.tr(
                    uz: "YASHIRIN HAVOLA ANIQLANDI! Ko'rinadigan manzil «\(dispHost)», lekin aslida «\(actHost)» saytiga olib boradi!",
                    ru: "ОБНАРУЖЕНА ПОДМЕНА ССЫЛКИ! В тексте «\(dispHost)», но ссылка ведет на «\(actHost)»!",
                    en: "SPOOFED LINK DETECTED! Text displays '\(dispHost)' but actually opens '\(actHost)'!",
                    lang: lang
                )
            )
        }
        return .safe
    }

    public func inspectUrl(_ rawUrl: String, lang: String? = nil) -> SafegramUrlVerdict {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .safe }

        let lowerTrimmed = trimmed.lowercased()
        // Ignore non-web schemes (email/phone) and plain email addresses like user@gmail.com
        if lowerTrimmed.hasPrefix("mailto:") || lowerTrimmed.hasPrefix("tel:") {
            return .safe
        }
        if !trimmed.contains("://") && !trimmed.contains("/") && trimmed.contains("@") {
            return .safe
        }

        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: normalized), let rawHost = url.host?.lowercased(), !rawHost.isEmpty else {
            return .safe
        }

        // 0. `@` Userinfo Phishing Deception (e.g. https://telegram.org@evil.xyz)
        if url.user != nil {
            return SafegramUrlVerdict(
                isDangerous: true,
                isHighRisk: true,
                reasonCode: "USERINFO_AT_SPOOF",
                localizedAlert: SafegramConfig.tr(
                    uz: "Chalg'ituvchi '@' belgili havola! Asl manzil: «\(rawHost)». Bu fishing usuli hisoblanadi.",
                    ru: "Обманная ссылка с символом '@'! Реальный адрес: «\(rawHost)». Это метод фишинга.",
                    en: "Deceptive '@' authority URL! Actual host is '\(rawHost)'. Likely a phishing trick.",
                    lang: lang
                )
            )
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
        if Self.isRawIpHost(host) {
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
        // Newer Foundation (iOS 18+/macOS 15+) may hand back the IDNA-decoded host, so also flag non-ASCII hosts.
        if host.contains("xn--") || host.unicodeScalars.contains(where: { !$0.isASCII }) {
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
        for entry in Self.protectedBrands {
            let isOfficial = entry.officialDomains.contains { official in
                host == official || host.hasSuffix("." + official)
            }
            if !isOfficial && Self.hostImpersonatesBrand(host, brand: entry.brand) {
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

    /// Resolves up to `maxHops` HTTP HEAD redirects for shortened links without executing page content.
    public func resolveRedirects(
        urlString: String,
        maxHops: Int = 4,
        completion: @escaping (String) -> Void
    ) {
        let normalized = urlString.contains("://") ? urlString : "https://\(urlString)"
        guard let initialUrl = URL(string: normalized), maxHops > 0 else {
            completion(urlString)
            return
        }
        resolveHop(currentUrl: initialUrl, remainingHops: maxHops, completion: completion)
    }

    private func resolveHop(currentUrl: URL, remainingHops: Int, completion: @escaping (String) -> Void) {
        guard remainingHops > 0 else {
            completion(currentUrl.absoluteString)
            return
        }
        let delegate = SafegramNoRedirectSessionDelegate()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4.0
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        var req = URLRequest(url: currentUrl)
        req.httpMethod = "HEAD"
        session.dataTask(with: req) { [weak self] _, response, _ in
            session.finishTasksAndInvalidate()
            guard let self = self,
                  let http = response as? HTTPURLResponse,
                  (300...399).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let nextUrl = URL(string: location, relativeTo: currentUrl)?.absoluteURL else {
                completion(currentUrl.absoluteString)
                return
            }
            self.resolveHop(currentUrl: nextUrl, remainingHops: remainingHops - 1, completion: completion)
        }.resume()
    }

    /// Folds lookalikes to one letter, in hosts and brands alike: "rn" reads as "m", and i, l, 1 and | all as "l"
    /// (so "cIick", "c1ick" and "click" share one skeleton).
    static func skeletonizeHomoglyphs(_ input: String) -> String {
        let map: [Character: Character] = [
            "0": "o", "1": "l", "i": "l", "|": "l", "3": "e", "5": "s",
            "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "l", "к": "k"
        ]
        let folded = input.lowercased().replacingOccurrences(of: "rn", with: "m")
        return String(folded.map { map[$0] ?? $0 })
    }

    /// Short brands that are also parts of ordinary words ("clickup", "payments") must stand alone between
    /// non-letters; longer ones are distinctive enough to match anywhere in the host.
    private static let boundaryOnlyBrands: Set<String> = ["click", "payme", "mygov"]

    static func hostImpersonatesBrand(_ host: String, brand: String) -> Bool {
        let hostSkeleton = skeletonizeHomoglyphs(host)
        let brandSkeleton = skeletonizeHomoglyphs(brand)
        guard boundaryOnlyBrands.contains(brand) else {
            return hostSkeleton.contains(brandSkeleton)
        }
        var searchStart = hostSkeleton.startIndex
        while let found = hostSkeleton.range(of: brandSkeleton, range: searchStart..<hostSkeleton.endIndex) {
            let letterBefore = found.lowerBound > hostSkeleton.startIndex && hostSkeleton[hostSkeleton.index(before: found.lowerBound)].isLetter
            let letterAfter = found.upperBound < hostSkeleton.endIndex && hostSkeleton[found.upperBound].isLetter
            if !letterBefore && !letterAfter {
                return true
            }
            searchStart = hostSkeleton.index(after: found.lowerBound)
        }
        return false
    }

    /// A numeric host in any form a browser accepts: dotted, a single integer, hex or octal parts, or IPv6.
    static func isRawIpHost(_ host: String) -> Bool {
        var lower = host.lowercased()
        if lower.hasPrefix("[") && lower.hasSuffix("]") {
            lower = String(lower.dropFirst().dropLast())
        }
        if lower.contains(":") {
            return true // only an IPv6 literal has a colon in the host
        }
        if lower.hasSuffix(".") {
            lower = String(lower.dropLast())
        }
        let parts = lower.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 4 else { return false }
        return parts.allSatisfy { part in
            guard !part.isEmpty else { return false }
            if part.hasPrefix("0x") {
                let digits = part.dropFirst(2)
                return !digits.isEmpty && digits.allSatisfy { $0.isHexDigit }
            }
            return part.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }
}

private final class SafegramNoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
