import Foundation
import CoreGraphics
import Vision

public struct SafegramRecognizedRegion: Equatable {
    public let text: String
    /// Normalized Vision bounding box (origin bottom-left, 0..1)
    public let normalizedBoundingBox: CGRect
    public let isSensitiveCardOrOtp: Bool
}

public final class SafegramPhotoShield {
    public static let shared = SafegramPhotoShield()

    public init() {}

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
}
