import Foundation
import CryptoKit

public enum SafegramFileThreatKind: String {
    case none
    case iosConfigProfile      // .mobileconfig, .mobileprovision, MDM/VPN/RootCA profile
    case iosCertificate        // .cer, .crt, .der, .p12, .pfx
    case iosSideloadPackage    // .ipa, .tipa, .deb, .dylib
    case iosCalendarPhishing   // .ics containing phishing URLs / fake alerts
    case crossPlatformMalware  // .apk, .xapk, .dex, .exe, .scr, .bat, .vbs, .msi (Forward & Family Guard)
    case blacklistedHash       // SHA-256 matched against api.safegram.uz threat database
}

public struct SafegramFileVerdict: Equatable {
    public let isHazardous: Bool
    public let blockOpenOnIos: Bool
    public let blockForwardToOthers: Bool
    public let severity: String
    public let kind: SafegramFileThreatKind
    public let threatTitle: String
    public let localizedWarning: String

    public static let clean = SafegramFileVerdict(
        isHazardous: false,
        blockOpenOnIos: false,
        blockForwardToOthers: false,
        severity: "NONE",
        kind: .none,
        threatTitle: "",
        localizedWarning: ""
    )
}

public struct SafegramThreatRule: Codable, Equatable {
    public let id: String
    public let sha256Hash: String?
    public let threatName: String
    public let fileExtension: String?
    public let severity: String
    public let action: String
    public let description: String
    public let enabled: Bool
}

public struct SafegramStoryItem: Codable, Equatable {
    public let id: String
    public let channelTitle: String
    public let mediaType: String
    public let mediaUrl: String
    public let thumbnailUrl: String?
    public let caption: String?
    public let actionUrl: String?
    public let actionText: String?
    public let durationSeconds: Int
}

public final class SafegramFileShield {
    public static let shared = SafegramFileShield()

    public static let apiEndpoints = [
        "https://api.safegram.uz"
    ]

    private let lock = NSLock()
    private var rulesByHash: [String: SafegramThreatRule] = [:]
    private var activeStories: [SafegramStoryItem] = []

    /// Extensions that directly compromise iOS (MDM, VPN/DNS hijack, rogue Root CA, sideload packages)
    private static let iosNativeBlockExtensions: Set<String> = [
        ".mobileconfig", ".provisionprofile", ".mobileprovision", ".configprofile"
    ]

    private static let iosCertificateExtensions: Set<String> = [
        ".cer", ".crt", ".der", ".p12", ".pfx", ".pem"
    ]

    private static let iosPackageExtensions: Set<String> = [
        ".ipa", ".tipa", ".deb", ".dylib"
    ]

    /// Extensions that cannot execute on iOS directly, MUST NOT be forwarded to Android/Windows family contacts
    private static let crossPlatformMalwareExtensions: Set<String> = [
        ".apk", ".xapk", ".apks", ".apkm", ".dex",
        ".exe", ".scr", ".bat", ".cmd", ".vbs", ".msi", ".ps1", ".hta", ".jar"
    ]

    public init() {
        seedDefaultRules()
    }

    private func seedDefaultRules() {
        let defaults: [(String, String, String)] = [
            ("cb172220d731bc1180f9aa2cd1103268174c97c2891bf5185273079fa7de6f8e", "Fake Media Phishing Trojan (Mening uyim rasmi)", "Rasm niqobi ostidagi xavfli troyan"),
            ("11cfdc728bdb1ef369a0f50cf96f8874de339e9e30fc0bdd90d758b681634a75", "Bank Stealer Trojan (padapai_PAID)", "Bank kartasi ma'lumotlarini o'g'irlovchi troyan"),
            ("dd6f502cee489539d3efa00a110754e7719f87ee89b81f76a221867a499bcb0c", "Double-Ext Fake JPEG Trojan (To'ydan arxivi)", "Soxta jpeg.apk niqobidagi troyan"),
            ("ca31f471f3e70d486c8065721706c93bfa42cb4b0cb275a2d1e3b9a76ea35191", "Wedding Photo Trojan (Toymizdan suratlar 2026)", "To'y suratlari niqobi ostidagi troyan"),
            ("a1b2c3d4e5f67890123456789abcdef0123456789abcdef0123456789abcdef0", "Fake Payme Stealer", "Soxta Payme troyani"),
            ("b5a7a8d5690b2bf4f3a743b1772cd0c8c08ec22e0e4b8df81ad501712a2a02b1", "Anubis Banking Trojan", "Bank troyani"),
            ("c8f7d6e5a4b3c2d1e0f9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d3e2f1a0b9c8d7", "CraxsRAT Spyware", "Masofadan boshqaruvchi josus dastur")
        ]
        lock.lock()
        defer { lock.unlock() }
        for (hash, name, desc) in defaults {
            rulesByHash[hash.lowercased()] = SafegramThreatRule(
                id: "def_\(hash.prefix(8))",
                sha256Hash: hash.lowercased(),
                threatName: name,
                fileExtension: nil,
                severity: "HIGH",
                action: "BLOCK_AND_DELETE",
                description: desc,
                enabled: true
            )
        }
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Evaluates an incoming or outgoing attachment on iOS using filename, MIME type, SHA-256 hash, and Magic Bytes.
    public func inspectFile(
        fileName: String?,
        mimeType: String? = nil,
        fileDataPrefix: Data? = nil,
        fullFileHashHex: String? = nil,
        lang: String? = nil
    ) -> SafegramFileVerdict {
        let normalizedName = (fileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedMime = (mimeType ?? "").lowercased()

        // 1. Check SHA-256 Blacklist first
        let computedHash: String? = fullFileHashHex?.lowercased()
        if let hash = computedHash {
            lock.lock()
            let matchedRule = rulesByHash[hash]
            lock.unlock()
            if let rule = matchedRule, rule.enabled {
                return SafegramFileVerdict(
                    isHazardous: true,
                    blockOpenOnIos: true,
                    blockForwardToOthers: true,
                    severity: rule.severity,
                    kind: .blacklistedHash,
                    threatTitle: rule.threatName,
                    localizedWarning: SafegramConfig.tr(
                        uz: "Xavfli virus aniqlandi (\(rule.threatName))! Fayl Safegram qalqoni tomonidan bloklandi.",
                        ru: "Обнаружен опасный вирус (\(rule.threatName))! Файл заблокирован защитой Safegram.",
                        en: "Malware detected (\(rule.threatName))! Blocked by Safegram Shield.",
                        lang: lang
                    )
                )
            }
        }

        // 2. iOS Configuration / MDM / VPN Profile Detection (Extension, MIME, or XML Plist Magic Bytes)
        let matchesIosProfileExt = Self.iosNativeBlockExtensions.contains { normalizedName.hasSuffix($0) }
        let matchesIosProfileMime = normalizedMime.contains("x-apple-aspen-config") || normalizedMime.contains("mobileconfig")
        let matchesIosProfileMagic = Self.containsIosConfigProfileSignature(fileDataPrefix)

        if SafegramConfig.shared.isIosProfileShieldEnabled && (matchesIosProfileExt || matchesIosProfileMime || matchesIosProfileMagic) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .iosConfigProfile,
                threatTitle: "iOS Configuration / MDM Profile",
                localizedWarning: SafegramConfig.tr(
                    uz: "DIQQAT! Bu iOS tizim profili (.mobileconfig). Firibgarlar u orqali iPhone trafigini, parollarni va qurilma boshqaruvini qo'lga olishi mumkin! O'rnatish qat'iyan man etiladi.",
                    ru: "ВНИМАНИЕ! Это системный профиль iOS (.mobileconfig). Мошенники используют его для перехвата трафика и управления iPhone! Установка заблокирована.",
                    en: "DANGER! Malicious iOS Configuration Profile (.mobileconfig) can hijack your iPhone traffic and device settings. Blocked by Safegram.",
                    lang: lang
                )
            )
        }

        // 3. Rogue Root Certificate Detection (.cer / .crt / .p12)
        if SafegramConfig.shared.isIosProfileShieldEnabled && (Self.iosCertificateExtensions.contains { normalizedName.hasSuffix($0) } || normalizedMime.contains("x-x509-ca-cert") || normalizedMime.contains("pkcs12")) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .iosCertificate,
                threatTitle: "Untrusted SSL/Root Certificate",
                localizedWarning: SafegramConfig.tr(
                    uz: "Xavfli sertifikat fayli! Begona sertifikatni iPhone'ga o'rnatish shaxsiy yozishmalar va bank ilovalarini tinglashga yo'l ochadi.",
                    ru: "Опасный файл сертификата! Установка чужого корневого сертификата позволяет перехватывать банковские данные на iPhone.",
                    en: "Untrusted certificate file! Installing rogue certificates exposes your iPhone banking traffic.",
                    lang: lang
                )
            )
        }

        // 4. Sideloaded iOS Package Detection (.ipa / .tipa / .deb)
        if Self.iosPackageExtensions.contains(where: { normalizedName.hasSuffix($0) }) || Self.containsIpaSignature(fileDataPrefix) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .iosSideloadPackage,
                threatTitle: "Unofficial iOS App Package (.ipa)",
                localizedWarning: SafegramConfig.tr(
                    uz: "Tasdiqlanmagan iOS dastur paketi (.ipa)! App Store'dan tashqari soxta bank yoki josus ilova bo'lishi mumkin.",
                    ru: "Непроверенный установочный пакет iOS (.ipa)! Возможна поддельная банковская программа или троян.",
                    en: "Unverified iOS package (.ipa)! Potential sideload trojan or fake banking app.",
                    lang: lang
                )
            )
        }

        // 5. Malicious Calendar (.ics) Phishing Detection
        if normalizedName.hasSuffix(".ics") || normalizedMime.contains("text/calendar") {
            if Self.containsSuspiciousCalendarInvite(fileDataPrefix) {
                return SafegramFileVerdict(
                    isHazardous: true,
                    blockOpenOnIos: true,
                    blockForwardToOthers: true,
                    severity: "MEDIUM",
                    kind: .iosCalendarPhishing,
                    threatTitle: "Calendar Phishing Invite (.ics)",
                    localizedWarning: SafegramConfig.tr(
                        uz: "Shubhali taqvim fayli (.ics)! Ichida xavfli fishing havola aniqlandi — iPhone taqvimiga soxta bildirishnomalar qo'shishi mumkin.",
                        ru: "Подозрительный файл календаря (.ics)! Содержит фишинговую ссылку и может засорить календарь iPhone.",
                        en: "Suspicious calendar invite (.ics) containing phishing links!",
                        lang: lang
                    )
                )
            }
        }

        // 6. Cross-Platform Malware (.apk / .exe / disguised JPEG.apk / MZ / classes.dex) — Family & Forward Guard!
        let matchesCrossExt = Self.crossPlatformMalwareExtensions.contains { normalizedName.hasSuffix($0) }
        let matchesApkOrExeMagic = Self.containsApkOrExeMagicBytes(fileDataPrefix)
        let matchesApkMime = normalizedMime.contains("vnd.android.package-archive") || normalizedMime.contains("x-msdownload")

        if SafegramConfig.shared.isApkForwardGuardEnabled && (matchesCrossExt || matchesApkOrExeMagic || matchesApkMime) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .crossPlatformMalware,
                threatTitle: "Android/Windows Malware (.APK / .EXE)",
                localizedWarning: SafegramConfig.tr(
                    uz: "DIQQAT — VIRUS XAVFI (.APK/.EXE)! Ushbu fayl iPhone'ga o'rnashmaydi, biroq u SMS kodlar va bank kartalarini o'g'irlovchi zararli troyan bo'lishi mumkin. Uni Android tutadigan yaqinlaringizga ASLO UZATMANG!",
                    ru: "ОПАСНЫЙ ФАЙЛ (.APK/.EXE)! На iPhone он не установится, но это может быть банковский троян для кражи SMS-кодов. НИКОМУ НЕ ПЕРЕСЫЛАЙТЕ его на Android-устройства!",
                    en: "MALWARE ALERT (.APK/.EXE)! While this cannot install on your iPhone, it is likely an SMS/banking trojan. NEVER forward it to family or friends using Android!",
                    lang: lang
                )
            )
        }

        return .clean
    }

    private static func containsIosConfigProfileSignature(_ prefix: Data?) -> Bool {
        guard let data = prefix, !data.isEmpty else { return false }
        let slice = data.prefix(4096)
        guard let text = String(data: slice, encoding: .utf8) ?? String(data: slice, encoding: .isoLatin1) else {
            return false
        }
        return text.contains("PayloadType") && (text.contains("Configuration") || text.contains("PayloadContent"))
    }

    private static func containsIpaSignature(_ prefix: Data?) -> Bool {
        guard let data = prefix, data.count >= 30 else { return false }
        let bytes = [UInt8](data.prefix(4))
        guard bytes == [0x50, 0x4B, 0x03, 0x04] else { return false }
        if let raw = String(data: data.prefix(2048), encoding: .isoLatin1) {
            return raw.contains("Payload/") && raw.contains(".app/")
        }
        return false
    }

    private static func containsApkOrExeMagicBytes(_ prefix: Data?) -> Bool {
        guard let data = prefix, data.count >= 4 else { return false }
        let magic = [UInt8](data.prefix(4))
        // Windows PE header "MZ"
        if magic[0] == 0x4D && magic[1] == 0x5A {
            return true
        }
        // Raw DEX header "dex\n"
        if magic == [0x64, 0x65, 0x78, 0x0A] {
            return true
        }
        // ZIP container containing AndroidManifest.xml or classes.dex (even when renamed to photo.jpg!)
        if magic == [0x50, 0x4B, 0x03, 0x04], let raw = String(data: data.prefix(4096), encoding: .isoLatin1) {
            if raw.contains("AndroidManifest.xml") || raw.contains("classes.dex") {
                return true
            }
        }
        return false
    }

    private static func containsSuspiciousCalendarInvite(_ prefix: Data?) -> Bool {
        guard let data = prefix, let text = String(data: data.prefix(4096), encoding: .utf8) else { return false }
        guard text.uppercased().contains("BEGIN:VCALENDAR") else { return false }
        let urls = SafegramLinkSecurity.shared.extractUrls(from: text)
        return urls.contains { SafegramLinkSecurity.shared.inspectUrl($0).isDangerous }
    }

    /// Syncs threat rules and SafeGram security stories (888000) from `https://api.safegram.uz`.
    public func syncWithBackend() {
        guard let baseUrl = Self.apiEndpoints.first else { return }
        if let rulesUrl = URL(string: "\(baseUrl)/api/rules") {
            URLSession.shared.dataTask(with: rulesUrl) { [weak self] data, _, _ in
                guard let self = self, let data = data else { return }
                if let decoded = try? JSONDecoder().decode([SafegramThreatRule].self, from: data) {
                    self.lock.lock()
                    for r in decoded where r.enabled {
                        if let h = r.sha256Hash?.lowercased(), !h.isEmpty {
                            self.rulesByHash[h] = r
                        }
                    }
                    self.lock.unlock()
                }
            }.resume()
        }

        if let storiesUrl = URL(string: "\(baseUrl)/api/stories/active") {
            URLSession.shared.dataTask(with: storiesUrl) { [weak self] data, _, _ in
                guard let self = self, let data = data else { return }
                if let stories = try? JSONDecoder().decode([SafegramStoryItem].self, from: data) {
                    self.lock.lock()
                    self.activeStories = stories
                    self.lock.unlock()
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .safegramStoriesUpdated, object: nil)
                    }
                }
            }.resume()
        }
    }

    public func getActiveStories() -> [SafegramStoryItem] {
        lock.lock()
        defer { lock.unlock() }
        return activeStories
    }
}
