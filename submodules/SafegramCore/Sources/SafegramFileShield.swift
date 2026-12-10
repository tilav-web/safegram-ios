import Foundation
import CryptoKit

public enum SafegramFileThreatKind: String {
    case none
    case iosConfigProfile      // .mobileconfig, .mobileprovision, MDM/VPN/RootCA profile
    case iosCertificate        // .cer, .crt, .der, .p12, .pfx
    case iosSideloadPackage    // .ipa, .tipa, .deb, .dylib
    case iosCalendarPhishing   // .ics containing phishing URLs / fake alerts
    case maliciousDocument     // RTL spoofing, double extension, PDF JS/Launch, ZIP ZipSlip, HTML/SVG/Office phishing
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

    public init(
        id: String,
        sha256Hash: String?,
        threatName: String,
        fileExtension: String? = nil,
        severity: String,
        action: String,
        description: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.sha256Hash = sha256Hash
        self.threatName = threatName
        self.fileExtension = fileExtension
        self.severity = severity
        self.action = action
        self.description = description
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, sha256Hash, threatName, fileExtension, severity, action, description, enabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        self.sha256Hash = try? c.decodeIfPresent(String.self, forKey: .sha256Hash)
        self.threatName = (try? c.decode(String.self, forKey: .threatName)) ?? "Malicious File"
        self.fileExtension = try? c.decodeIfPresent(String.self, forKey: .fileExtension)
        self.severity = (try? c.decode(String.self, forKey: .severity)) ?? "HIGH"
        self.action = (try? c.decode(String.self, forKey: .action)) ?? "BLOCK_AND_DELETE"
        self.description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
    }
}

public struct SafegramStoryItem: Codable, Equatable {
    public let id: String
    public let channelUsername: String?
    public let telegramMessageId: Int?
    public let channelTitle: String
    public let mediaType: String
    public let mediaUrl: String
    public let thumbnailUrl: String?
    public let caption: String?
    public let actionUrl: String?
    public let actionText: String?
    public let durationSeconds: Int
    public let likesCount: Int?
    public let createdAt: String?
    public let expiresAt: String?

    public init(
        id: String,
        channelUsername: String? = nil,
        telegramMessageId: Int? = nil,
        channelTitle: String,
        mediaType: String,
        mediaUrl: String,
        thumbnailUrl: String? = nil,
        caption: String? = nil,
        actionUrl: String? = nil,
        actionText: String? = nil,
        durationSeconds: Int = 5,
        likesCount: Int? = nil,
        createdAt: String? = nil,
        expiresAt: String? = nil
    ) {
        self.id = id
        self.channelUsername = channelUsername
        self.telegramMessageId = telegramMessageId
        self.channelTitle = channelTitle
        self.mediaType = mediaType
        self.mediaUrl = mediaUrl
        self.thumbnailUrl = thumbnailUrl
        self.caption = caption
        self.actionUrl = actionUrl
        self.actionText = actionText
        self.durationSeconds = durationSeconds
        self.likesCount = likesCount
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, channelUsername, telegramMessageId, channelTitle, mediaType, mediaUrl, thumbnailUrl, caption, actionUrl, actionText, durationSeconds, likesCount, createdAt, expiresAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.channelUsername = try? c.decodeIfPresent(String.self, forKey: .channelUsername)
        self.telegramMessageId = try? c.decodeIfPresent(Int.self, forKey: .telegramMessageId)
        self.channelTitle = (try? c.decodeIfPresent(String.self, forKey: .channelTitle)) ?? "Safegram"
        self.mediaType = (try? c.decodeIfPresent(String.self, forKey: .mediaType)) ?? "photo"
        self.mediaUrl = (try? c.decodeIfPresent(String.self, forKey: .mediaUrl)) ?? ""
        self.thumbnailUrl = try? c.decodeIfPresent(String.self, forKey: .thumbnailUrl)
        self.caption = try? c.decodeIfPresent(String.self, forKey: .caption)
        self.actionUrl = try? c.decodeIfPresent(String.self, forKey: .actionUrl)
        self.actionText = try? c.decodeIfPresent(String.self, forKey: .actionText)
        self.durationSeconds = (try? c.decodeIfPresent(Int.self, forKey: .durationSeconds)) ?? 5
        self.likesCount = try? c.decodeIfPresent(Int.self, forKey: .likesCount)
        self.createdAt = try? c.decodeIfPresent(String.self, forKey: .createdAt)
        self.expiresAt = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
    }
}

public final class SafegramFileShield {
    public static let shared = SafegramFileShield()

    public static let apiEndpoints = [
        "https://api.safegram.uz"
    ]

    private let lock = NSLock()
    private var rulesByHash: [String: SafegramThreatRule] = [:]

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
        let rawName = (fileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedName = rawName.lowercased()
        let normalizedMime = (mimeType ?? "").lowercased()
        let magicEnabled = SafegramConfig.shared.isMagicBytesScanEnabled

        // 0. Unicode RTL Override Spoofing (e.g. "photo_\u{202E}gpj.apk") & Deceptive Double Extensions
        if Self.hasUnicodeRtlSpoofing(rawName) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .maliciousDocument,
                threatTitle: "Unicode RTL Spoofed Filename",
                localizedWarning: SafegramConfig.tr(
                    uz: "DIQQAT! Fayl nomida yashirin Unicode RTL belgisi aniqlandi — firibgarlar virus kengaytmasini rasm/hujjat kabi ko'rsatishga uringan!",
                    ru: "ВНИМАНИЕ! В имени файла скрытый символ Unicode RTL — попытка замаскировать опасный файл под фото или документ!",
                    en: "DANGER! Filename contains hidden Unicode RTL override characters used to disguise malware!",
                    lang: lang
                )
            )
        }

        if Self.hasDeceptiveDoubleExtension(normalizedName) {
            let isIosTarget = Self.iosNativeBlockExtensions.contains { normalizedName.hasSuffix($0) }
                || Self.iosPackageExtensions.contains { normalizedName.hasSuffix($0) }
                || Self.iosCertificateExtensions.contains { normalizedName.hasSuffix($0) }
            if isIosTarget || SafegramConfig.shared.isApkForwardGuardEnabled {
                return SafegramFileVerdict(
                    isHazardous: true,
                    blockOpenOnIos: isIosTarget,
                    blockForwardToOthers: true,
                    severity: isIosTarget ? "HIGH" : "MEDIUM",
                    kind: .maliciousDocument,
                    threatTitle: "Deceptive Double-Extension File",
                    localizedWarning: SafegramConfig.tr(
                        uz: "DIQQAT! Rasm yoki hujjat niqobidagi ikki qavatli kengaytmali zararli fayl aniqlandi!",
                        ru: "ВНИМАНИЕ! Обнаружен файл с двойным расширением, замаскированный под фото или документ!",
                        en: "DANGER! Deceptive double-extension file disguised as an image or document!",
                        lang: lang
                    )
                )
            }
        }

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
        let matchesIosProfileMagic = magicEnabled && Self.containsIosConfigProfileSignature(fileDataPrefix)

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
        let matchesApkOrExeMagic = magicEnabled && Self.containsApkOrExeMagicBytes(fileDataPrefix)
        let matchesApkMime = normalizedMime.contains("vnd.android.package-archive") || normalizedMime.contains("x-msdownload")

        if SafegramConfig.shared.isApkForwardGuardEnabled && (matchesCrossExt || matchesApkOrExeMagic || matchesApkMime) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: false,
                blockForwardToOthers: true,
                severity: "MEDIUM",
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

        // 7. Malicious PDF / ZIP / HTML / SVG / Macro-Enabled Office Document Inspection
        if let pdfReason = Self.inspectPdfForThreats(fileName: normalizedName, mimeType: normalizedMime, data: fileDataPrefix) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .maliciousDocument,
                threatTitle: "Suspicious PDF (\(pdfReason))",
                localizedWarning: SafegramConfig.tr(
                    uz: "XAVFLI PDF HUJJAT! Fayl ichida zararli skript yoki yashirin buyruq (\(pdfReason)) aniqlandi!",
                    ru: "ОПАСНЫЙ PDF-ДОКУМЕНТ! Внутри обнаружен вредоносный скрипт или команда (\(pdfReason))!",
                    en: "DANGEROUS PDF! Embedded script or suspicious action (\(pdfReason)) detected!",
                    lang: lang
                )
            )
        }

        if let zipReason = Self.inspectZipForThreats(fileName: normalizedName, mimeType: normalizedMime, data: fileDataPrefix) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .maliciousDocument,
                threatTitle: "Hazardous Archive (\(zipReason))",
                localizedWarning: SafegramConfig.tr(
                    uz: "XAVFLI ARXIV! Arxiv ichida zararli fayl yoki ZipSlip hujumi (\(zipReason)) aniqlandi!",
                    ru: "ОПАСНЫЙ АРХИВ! Обнаружен вредоносный файл или атака ZipSlip (\(zipReason))!",
                    en: "HAZARDOUS ARCHIVE! Hidden malware or ZipSlip traversal (\(zipReason)) detected!",
                    lang: lang
                )
            )
        }

        if let docReason = Self.inspectHtmlSvgOrOfficeForThreats(fileName: normalizedName, mimeType: normalizedMime, data: fileDataPrefix) {
            return SafegramFileVerdict(
                isHazardous: true,
                blockOpenOnIos: true,
                blockForwardToOthers: true,
                severity: "HIGH",
                kind: .maliciousDocument,
                threatTitle: "Phishing / Script Document (\(docReason))",
                localizedWarning: SafegramConfig.tr(
                    uz: "FISHING / SKRIPT XAVFI! Hujjat ichida zararli skript, makro yoki karta/parol o'g'irlovchi shakl (\(docReason)) aniqlandi!",
                    ru: "УГРОЗА ФИШИНГА! В файле обнаружен вредоносный скрипт, макрос или форма кражи данных (\(docReason))!",
                    en: "PHISHING / SCRIPT ALERT! Malicious script, macro, or credential harvesting form (\(docReason)) detected!",
                    lang: lang
                )
            )
        }

        return .clean
    }

    public static func hasUnicodeRtlSpoofing(_ fileName: String) -> Bool {
        for scalar in fileName.unicodeScalars {
            let v = scalar.value
            if v == 0x202E || v == 0x202D || v == 0x202A || v == 0x202B || (0x2066...0x2069).contains(v) {
                return true
            }
        }
        return false
    }

    public static func hasDeceptiveDoubleExtension(_ normalizedName: String) -> Bool {
        let baitExts = [".jpg", ".jpeg", ".png", ".gif", ".webp", ".pdf", ".doc", ".docx", ".xls", ".xlsx", ".mp4", ".mp3", ".txt"]
        let dangerExts = [".apk", ".exe", ".scr", ".bat", ".cmd", ".vbs", ".msi", ".ps1", ".hta", ".jar", ".mobileconfig", ".mobileprovision", ".ipa", ".p12"]
        for danger in dangerExts where normalizedName.hasSuffix(danger) {
            let stem = String(normalizedName.dropLast(danger.count))
            if baitExts.contains(where: { stem.hasSuffix($0) }) {
                return true
            }
        }
        return false
    }

    private static func inspectPdfForThreats(fileName: String, mimeType: String, data: Data?) -> String? {
        guard let data = data, !data.isEmpty else { return nil }
        let isPdf = fileName.hasSuffix(".pdf") || mimeType.contains("pdf") || data.prefix(5) == Data("%PDF-".utf8)
        guard isPdf, let raw = String(data: data.prefix(16384), encoding: .isoLatin1) else { return nil }
        let markers = ["/JavaScript", "/JS ", "/JS(", "/Launch", "/RichMedia", "/EmbeddedFiles"]
        for m in markers where raw.contains(m) {
            return m.trimmingCharacters(in: .whitespaces)
        }
        if raw.contains("/URI") {
            let urls = SafegramLinkSecurity.shared.extractUrls(from: raw)
            if urls.contains(where: { SafegramLinkSecurity.shared.inspectUrl($0).isDangerous }) {
                return "Phishing /URI"
            }
        }
        return nil
    }

    private static func inspectZipForThreats(fileName: String, mimeType: String, data: Data?) -> String? {
        guard let data = data, data.count >= 4 else { return nil }
        let isZip = fileName.hasSuffix(".zip") || fileName.hasSuffix(".rar") || mimeType.contains("zip")
        let hasZipMagic = [UInt8](data.prefix(4)) == [0x50, 0x4B, 0x03, 0x04]
        guard (isZip || hasZipMagic), let raw = String(data: data.prefix(16384), encoding: .isoLatin1) else { return nil }
        if raw.contains("../") || raw.contains("..\\") {
            return "ZipSlip"
        }
        if isZip {
            let lower = raw.lowercased()
            let hiddenDanger = [".mobileconfig", ".mobileprovision", ".ipa"]
            for ext in hiddenDanger where lower.contains(ext) {
                return ext
            }
        }
        return nil
    }

    private static func inspectHtmlSvgOrOfficeForThreats(fileName: String, mimeType: String, data: Data?) -> String? {
        if fileName.hasSuffix(".docm") || fileName.hasSuffix(".xlsm") || fileName.hasSuffix(".pptm") {
            return "Office Macro"
        }
        guard let data = data, !data.isEmpty,
              let raw = String(data: data.prefix(16384), encoding: .utf8) ?? String(data: data.prefix(16384), encoding: .isoLatin1) else {
            return nil
        }
        let lower = raw.lowercased()
        if lower.contains("vbaproject.bin") {
            return "VBA Macro"
        }
        let isSvg = fileName.hasSuffix(".svg") || mimeType.contains("svg")
        if isSvg && (lower.contains("<script") || lower.contains("javascript:") || lower.contains("onload=")) {
            return "SVG Script"
        }
        let isHtml = fileName.hasSuffix(".html") || fileName.hasSuffix(".htm") || fileName.hasSuffix(".mht") || mimeType.contains("text/html")
        if isHtml {
            if lower.contains("api.telegram.org/bot") {
                return "Telegram Bot Exfiltration"
            }
            if lower.contains("<form") && (lower.contains("type=\"password\"") || lower.contains("8600") || lower.contains("9860") || lower.contains("cvv")) {
                return "Phishing Form"
            }
            if lower.contains(".apk") && (lower.contains("download") || lower.contains("location.href")) {
                return "Hidden APK Downloader"
            }
        }
        return nil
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

    /// Merges remote rules synced from `https://api.safegram.uz/api/safegram/rules`.
    public func applyRemoteRules(_ rules: [SafegramThreatRule]) {
        lock.lock()
        defer { lock.unlock() }
        for r in rules {
            guard let h = r.sha256Hash?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !h.isEmpty else {
                continue
            }
            if r.enabled {
                rulesByHash[h] = r
            } else {
                rulesByHash.removeValue(forKey: h)
            }
        }
    }

    /// Syncs threat rules, stories, profile, and bank configs from `https://api.safegram.uz/api/safegram/*`.
    public func syncWithBackend() {
        SafegramSyncService.shared.syncAllPublicResources()
    }

    public func getActiveStories() -> [SafegramStoryItem] {
        return SafegramSyncService.shared.getActiveStories()
    }
}
