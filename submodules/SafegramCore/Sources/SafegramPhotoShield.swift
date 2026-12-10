import Foundation
import CoreGraphics
import Vision
import ImageIO
#if canImport(CoreImage)
import CoreImage
#endif

public enum SafegramPhotoScamCategory: Int, Equatable {
    case none = 0
    case phishingUrl = 1
    case fakeGovFine = 2
    case fakePrize = 3
    case fakeAccountBan = 4
    case coercionCard = 5
}

public struct SafegramPhotoScamResult: Equatable {
    public let isScam: Bool
    public let isHighDanger: Bool
    public let category: SafegramPhotoScamCategory
    public let matchedDetail: String?
    public let detectedCards: [String]
    public let detectedUrls: [String]

    public static let safe = SafegramPhotoScamResult(
        isScam: false,
        isHighDanger: false,
        category: .none,
        matchedDetail: nil,
        detectedCards: [],
        detectedUrls: []
    )

    public func formatAlertMessage(lang: String? = nil) -> String {
        guard isScam else { return "" }
        switch category {
        case .phishingUrl:
            return SafegramConfig.tr(
                uz: "Rasmda xavfli havola aniqlandi: fishing yoki zararli profil (.mobileconfig / .apk) bo'lishi mumkin!",
                ru: "Опасная ссылка на фото: возможен фишинг или вредоносный профиль!",
                en: "Dangerous link inside image: possible phishing or malware!",
                lang: lang
            )
        case .fakeGovFine:
            return SafegramConfig.tr(
                uz: "Shubhali rasm: soxta IIB/Sud jarimasi yoki qo'rqitish firibgarligi bo'lishi mumkin!",
                ru: "Подозрительное фото: похоже на фейковый штраф или угрозу!",
                en: "Suspicious image: looks like a fake fine or authority scam!",
                lang: lang
            )
        case .fakePrize:
            return SafegramConfig.tr(
                uz: "Diqqat: rasmda soxta yutuq yoki firibgarlik aksiyasi belgilari aniqlandi!",
                ru: "Осторожно: на фото признаки мошеннического розыгрыша/бонуса!",
                en: "Warning: image shows signs of a fake prize or giveaway scam!",
                lang: lang
            )
        case .fakeAccountBan:
            return SafegramConfig.tr(
                uz: "Rasmda fishing: akkaunt bloklanishi haqida soxta xabar — kod kiritmang!",
                ru: "Фишинг на фото: угроза блокировки аккаунта — не вводите код!",
                en: "Phishing image: fake account ban warning — never enter your code!",
                lang: lang
            )
        case .coercionCard:
            return SafegramConfig.tr(
                uz: "Rasmda shoshilinch pul so'rovi: pul o'tkazishdan oldin yaqiningizga qo'ng'iroq qilib tekshiring!",
                ru: "Подозрительный запрос на фото: позвоните перед переводом денег!",
                en: "Urgent money request in image: call your contact before sending funds!",
                lang: lang
            )
        case .none:
            return ""
        }
    }
}

public struct SafegramPhotoExifLocation: Equatable {
    public let latitude: Double
    public let longitude: Double
    public let cameraModel: String?
    public let dateTimeOriginal: String?
}

public struct SafegramRecognizedRegion: Equatable {
    public let text: String
    /// Normalized Vision bounding box (origin bottom-left, 0..1)
    public let normalizedBoundingBox: CGRect
    public let isSensitiveCardOrOtp: Bool
}

public final class SafegramPhotoShield {
    public static let shared = SafegramPhotoShield()

    private static let govAuthorityTerms = [
        "jarima", "жарима", "штраф", "iiv", "иив", "mvd", "мвд", "gyh", "гйх", "суд", "prokuratura", "прокуратура", "soliq", "солиқ"
    ]
    private static let govPressureTerms = [
        "to'lash", "тўлаш", "оплатить", "bloklan", "блокир", "qamoq", "қамоқ", "арест",
        "sudga oshiril", "судга оширил", "24 soat", "24 часа", "zudlik bilan", "немедленно", "muddat", "срок оплаты", "yuklab oling", "скачайте"
    ]
    private static let prizeBaitTerms = [
        "yutuq", "ютуқ", "выигрыш", "выиграли", "приз", "sovg'a", "совға", "розыгрыш",
        "10 mln", "10 млн", "миллион", "million", "kompensatsiya", "компенсация", "yordam puli", "ёрдам пули", "bepul kredit", "бесплатн"
    ]
    private static let prizeActionTerms = [
        "karta raqam", "карта рақам", "номер карты", "sms kod", "смс код", "tasdiqlash kodi",
        "код подтверждения", "havola orqali", "по ссылке", "перейдите", "ro'yxatdan o't", "получить приз", "yutuqni olish", "ютуқни олиш"
    ]
    private static let accountTerms = [
        "telegram", "телеграм", "akkaunt", "аккаунт", "hisobingiz", "учетная запись", "профиль"
    ]
    private static let accountThreatTerms = [
        "bloklanadi", "блокланади", "будет заблокирован", "заблокирован", "o'chiriladi",
        "ўчирилади", "будет удален", "удаление аккаунта", "account will be banned", "account suspended"
    ]
    private static let accountCredentialTerms = [
        "tasdiqlang", "тасдиқланг", "подтвердите", "verify", "kodni kiriting", "введите код",
        "havolaga o'ting", "перейдите по ссылке", "войдите", "kirish"
    ]
    private static let coercionTerms = [
        "shoshilinch", "шошилинч", "срочно", "kasalxona", "касалхона", "больниц",
        "operatsiya", "операци", "avariya", "авария", "дтп", "qarz", "қарз", "одолжи",
        "hech kimga aytma", "никому не говори", "urgent", "emergency"
    ]

    public init() {}

    /// Pure text + entity multi-signal scam analyzer (identical 5-category accuracy to Android `SafegramPhotoScamDetector`)
    public static func analyzeRecognizedText(_ fullText: String) -> SafegramPhotoScamResult {
        let urls = SafegramLinkSecurity.shared.extractUrls(from: fullText)
        let cards = SafegramBankManager.findCardMatches(in: fullText).map { $0.cleanCard }

        // 1. Dangerous Phishing / Malware URL embedded inside screenshot/banner
        for u in urls {
            let verdict = SafegramLinkSecurity.shared.inspectUrl(u)
            if verdict.isDangerous {
                return SafegramPhotoScamResult(
                    isScam: true,
                    isHighDanger: true,
                    category: .phishingUrl,
                    matchedDetail: u,
                    detectedCards: cards,
                    detectedUrls: urls
                )
            }
        }

        let trimmed = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8 else {
            return SafegramPhotoScamResult(
                isScam: false,
                isHighDanger: false,
                category: .none,
                matchedDetail: nil,
                detectedCards: cards,
                detectedUrls: urls
            )
        }

        let lower = trimmed.lowercased()
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "`", with: "'")

        // 2. Fake Telegram Account Ban / Verification Phishing
        if containsAny(lower, accountTerms) && containsAny(lower, accountThreatTerms) && containsAny(lower, accountCredentialTerms) {
            return SafegramPhotoScamResult(isScam: true, isHighDanger: true, category: .fakeAccountBan, matchedDetail: nil, detectedCards: cards, detectedUrls: urls)
        }

        // 3. Fake Government / Police / Court Fine Banner
        if containsAny(lower, govAuthorityTerms) && containsAny(lower, govPressureTerms) {
            return SafegramPhotoScamResult(isScam: true, isHighDanger: true, category: .fakeGovFine, matchedDetail: nil, detectedCards: cards, detectedUrls: urls)
        }

        // 4. Fake Lottery / Million Giveaway requesting card, OTP, or link click
        if containsAny(lower, prizeBaitTerms) && containsAny(lower, prizeActionTerms) {
            return SafegramPhotoScamResult(isScam: true, isHighDanger: true, category: .fakePrize, matchedDetail: nil, detectedCards: cards, detectedUrls: urls)
        }

        // 5. Bank Card Photo combined with Urgent Emotional Coercion
        if !cards.isEmpty && containsAny(lower, coercionTerms) {
            return SafegramPhotoScamResult(isScam: true, isHighDanger: false, category: .coercionCard, matchedDetail: cards.first, detectedCards: cards, detectedUrls: urls)
        }

        return SafegramPhotoScamResult(isScam: false, isHighDanger: false, category: .none, matchedDetail: nil, detectedCards: cards, detectedUrls: urls)
    }

    private static func containsAny(_ haystack: String, _ needles: [String]) -> Bool {
        return needles.contains { haystack.contains($0) }
    }

    // MARK: - Hardware-Accelerated Apple Vision On-Device OCR (Zero External Model Bloat)

    public func analyzeImageData(
        _ imageData: Data,
        completion: @escaping (SafegramPhotoScamResult, [SafegramRecognizedRegion], SafegramPhotoExifLocation?) -> Void
    ) {
        let exif = Self.inspectExifLocation(from: imageData)
        let request = VNRecognizeTextRequest { req, _ in
            let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
            var lines: [String] = []
            var regions: [SafegramRecognizedRegion] = []

            for obs in observations {
                guard let top = obs.topCandidates(1).first else { continue }
                lines.append(top.string)
                let hasCard = !SafegramBankManager.findCardMatches(in: top.string).isEmpty
                regions.append(SafegramRecognizedRegion(
                    text: top.string,
                    normalizedBoundingBox: obs.boundingBox,
                    isSensitiveCardOrOtp: hasCard
                ))
            }

            let joined = lines.joined(separator: "\n")
            let scamResult = Self.analyzeRecognizedText(joined)
            completion(scamResult, regions, exif)
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US", "ru-RU"]

        let handler = VNImageRequestHandler(data: imageData, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try handler.perform([request])
            } catch {
                completion(.safe, [], exif)
            }
        }
    }

    /// Synchronous on-device Vision OCR check used to block outgoing screenshots containing an active `777000` login OTP
    /// or a direct Telegram/Safegram login code message screenshot.
    public func containsActiveOtpSync(imageData: Data, now: Date = Date()) -> Bool {
        var foundOtp = false
        let request = VNRecognizeTextRequest { req, _ in
            let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
            let joined = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            if SafegramLinkSecurity.shared.matchesActiveOtp(in: joined, now: now) ||
               SafegramLinkSecurity.looksLikeTelegramOtpScreenshotText(joined) {
                foundOtp = true
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "ru-RU"]

        let handler = VNImageRequestHandler(data: imageData, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return false
        }
        return foundOtp
    }

    // MARK: - EXIF / GPS Location Inspector & Privacy Stripper (`ImageIO`)

    public static func inspectExifLocation(from imageData: Data) -> SafegramPhotoExifLocation? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              var lat = gps[kCGImagePropertyGPSLatitude] as? Double,
              var lon = gps[kCGImagePropertyGPSLongitude] as? Double else {
            return nil
        }
        if let latRef = gps[kCGImagePropertyGPSLatitudeRef] as? String, latRef.uppercased() == "S" {
            lat = -abs(lat)
        }
        if let lonRef = gps[kCGImagePropertyGPSLongitudeRef] as? String, lonRef.uppercased() == "W" {
            lon = -abs(lon)
        }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return SafegramPhotoExifLocation(
            latitude: lat,
            longitude: lon,
            cameraModel: tiff?[kCGImagePropertyTIFFModel] as? String,
            dateTimeOriginal: exif?[kCGImagePropertyExifDateTimeOriginal] as? String
        )
    }

    /// Strips GPS, EXIF, and TIFF metadata from an image using `ImageIO`, returning a clean JPEG.
    public static func stripExifMetadata(from imageData: Data, compressionQuality: CGFloat = 0.9) -> Data? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality,
            kCGImagePropertyGPSDictionary: kCFNull as Any,
            kCGImagePropertyExifDictionary: kCFNull as Any,
            kCGImagePropertyTIFFDictionary: kCFNull as Any
        ]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return nil
        }
        return outData as Data
    }

    /// Bakes irreversible block-mosaic pixelation directly onto detected sensitive PII regions and strips EXIF GPS.
    public static func applyIrreversibleSmartBlur(
        to imageData: Data,
        regions: [SafegramSensitiveRegion],
        compressionQuality: CGFloat = 0.9
    ) -> Data? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        #if canImport(CoreImage)
        let ciContext = CIContext(options: nil)
        let baseCI = CIImage(cgImage: cgImage)
        let pixelScale = max(12.0, Double(min(width, height)) / 40.0)
        let pixellatedFull: CGImage?
        if let filter = CIFilter(name: "CIPixellate") {
            filter.setValue(baseCI, forKey: kCIInputImageKey)
            filter.setValue(pixelScale, forKey: kCIInputScaleKey)
            if let outCI = filter.outputImage {
                pixellatedFull = ciContext.createCGImage(outCI, from: baseCI.extent)
            } else {
                pixellatedFull = nil
            }
        } else {
            pixellatedFull = nil
        }
        #else
        let pixellatedFull: CGImage? = nil
        #endif

        for region in regions {
            let norm = region.normalizedBoundingBox
            // Vision origin is bottom-left, matching CGContext origin (bottom-left)
            let rect = CGRect(
                x: max(0, floor(norm.minX * CGFloat(width)) - 4),
                y: max(0, floor(norm.minY * CGFloat(height)) - 4),
                width: min(CGFloat(width), ceil(norm.width * CGFloat(width)) + 8),
                height: min(CGFloat(height), ceil(norm.height * CGFloat(height)) + 8)
            )
            if let pix = pixellatedFull {
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.draw(pix, in: CGRect(x: 0, y: 0, width: width, height: height))
                ctx.restoreGState()
            } else {
                ctx.setFillColor(UIColor_blackCGColorFallback)
                ctx.fill(rect)
            }
        }

        guard let baked = ctx.makeImage() else { return nil }
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality
        ]
        CGImageDestinationAddImage(dest, baked, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outData as Data
    }

    private static var UIColor_blackCGColorFallback: CGColor {
        let cs = CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: cs, components: [0.08, 0.10, 0.14, 1.0])!
    }
}
