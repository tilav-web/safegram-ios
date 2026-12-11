import Foundation
import CoreGraphics
import Vision
import ImageIO

/// One OCR word of a photo, for Smart Blur's "tap a word to hide it".
public struct SafegramSmartBlurWord: Equatable {
    public let text: String
    public let lineIndex: Int
    /// Normalized box, origin top-left (0...1).
    public let box: CGRect
}

/// One automatically detected sensitive item of a photo.
public struct SafegramSmartBlurSensitiveBox: Equatable {
    public let kind: SafegramSensitiveKind
    public let text: String
    /// Normalized box, origin top-left (0...1).
    public let box: CGRect
    /// Bank cards only: the middle 8 digits (first 4 and last 4 stay visible).
    public let partialBox: CGRect?
}

public struct SafegramSmartBlurScan: Equatable {
    public let words: [SafegramSmartBlurWord]
    public let sensitive: [SafegramSmartBlurSensitiveBox]

    public static let empty = SafegramSmartBlurScan(words: [], sensitive: [])
}

/// Smart Blur (Safegram Android's `SafegramSmartBlurDialog`): on-device OCR of a photo before sending, automatic
/// detection of sensitive data, and an irreversible coarse mosaic baked into the pixels. CoreGraphics/Vision only.
public enum SafegramSmartBlur {
    /// Runs Vision OCR on a background queue; `completion` is called on that queue.
    public static func scan(cgImage: CGImage, completion: @escaping (SafegramSmartBlurScan) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            completion(self.scanSync(cgImage: cgImage))
        }
    }

    public static func scanSync(cgImage: CGImage) -> SafegramSmartBlurScan {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "ru-RU"]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return .empty
        }
        let observations = request.results ?? []
        let activeOtps = SafegramLinkSecurity.shared.activeOtpCodes()

        var words: [SafegramSmartBlurWord] = []
        var sensitive: [SafegramSmartBlurSensitiveBox] = []

        for (lineIndex, observation) in observations.enumerated() {
            guard let candidate = observation.topCandidates(1).first else {
                continue
            }
            let text = candidate.string
            let lineBox = self.topLeftBox(observation.boundingBox)

            var index = text.startIndex
            while index < text.endIndex {
                while index < text.endIndex, text[index].isWhitespace {
                    index = text.index(after: index)
                }
                if index >= text.endIndex {
                    break
                }
                let start = index
                while index < text.endIndex, !text[index].isWhitespace {
                    index = text.index(after: index)
                }
                let range = start ..< index
                let box = self.box(of: candidate, range: range) ?? lineBox
                words.append(SafegramSmartBlurWord(text: String(text[range]), lineIndex: lineIndex, box: box))
            }

            let region = SafegramRecognizedRegion(text: text, normalizedBoundingBox: observation.boundingBox, isSensitiveCardOrOtp: false)
            for match in SafegramLensEntityExtractor.extractSensitiveRegions(from: [region], activeOtps: activeOtps) {
                let range = text.range(of: match.matchedText) ?? self.rangeOfDigits(match.matchedText, in: text)
                var box = lineBox
                var partialBox: CGRect?
                if let range {
                    box = self.box(of: candidate, range: range) ?? lineBox
                    if match.kind == .bankCardFull, let middle = self.middleDigitsRange(in: text, range: range) {
                        partialBox = self.box(of: candidate, range: middle)
                    }
                }
                if sensitive.contains(where: { self.overlap($0.box, box) > 0.8 }) {
                    continue
                }
                sensitive.append(SafegramSmartBlurSensitiveBox(kind: match.kind, text: match.matchedText, box: box, partialBox: partialBox))
            }
        }
        return SafegramSmartBlurScan(words: words, sensitive: sensitive)
    }

    /// Intersection area over the smaller box's area (0...1).
    public static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        if intersection.isNull || intersection.isEmpty {
            return 0.0
        }
        let smaller = min(a.width * a.height, b.width * b.height)
        if smaller <= 0.0 {
            return 0.0
        }
        return (intersection.width * intersection.height) / smaller
    }

    /// Bakes an irreversible coarse mosaic into every region (normalized, origin top-left). The result has the source's
    /// pixel size and no metadata.
    public static func renderMosaic(cgImage: CGImage, regions: [CGRect]) -> CGImage? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else {
            return nil
        }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        let fullRect = CGRect(x: 0.0, y: 0.0, width: CGFloat(width), height: CGFloat(height))
        context.draw(cgImage, in: fullRect)

        let imageWidth = CGFloat(width)
        let imageHeight = CGFloat(height)
        let minimumBlock = max(6.0, min(imageWidth, imageHeight) / 120.0)

        for region in regions {
            var pixelRect = CGRect(x: region.minX * imageWidth, y: region.minY * imageHeight, width: region.width * imageWidth, height: region.height * imageHeight)
            let padX = max(2.0, pixelRect.height * 0.1)
            let padY = max(2.0, pixelRect.height * 0.12)
            pixelRect = pixelRect.insetBy(dx: -padX, dy: -padY).integral.intersection(fullRect)
            if pixelRect.isNull || pixelRect.width < 2.0 || pixelRect.height < 2.0 {
                continue
            }
            let block = max(minimumBlock, min(pixelRect.width, pixelRect.height) / 2.0)
            let tinyWidth = max(1, Int(ceil(pixelRect.width / block)))
            let tinyHeight = max(1, Int(ceil(pixelRect.height / block)))

            // `cropping(to:)` takes a top-left origin, as `pixelRect` is.
            guard let crop = cgImage.cropping(to: pixelRect), let tinyContext = CGContext(
                data: nil,
                width: tinyWidth,
                height: tinyHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else {
                context.setFillColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
                context.fill(self.contextRect(pixelRect, imageHeight: imageHeight))
                continue
            }
            tinyContext.interpolationQuality = .high
            tinyContext.draw(crop, in: CGRect(x: 0.0, y: 0.0, width: CGFloat(tinyWidth), height: CGFloat(tinyHeight)))
            guard let tiny = tinyContext.makeImage() else {
                context.setFillColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0)
                context.fill(self.contextRect(pixelRect, imageHeight: imageHeight))
                continue
            }
            context.saveGState()
            context.interpolationQuality = .none
            context.draw(tiny, in: self.contextRect(pixelRect, imageHeight: imageHeight))
            context.restoreGState()
        }
        return context.makeImage()
    }

    /// The image scaled down so that its longer side is at most `maxSide` pixels (the image itself when smaller).
    public static func scaled(cgImage: CGImage, maxSide: CGFloat) -> CGImage? {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        guard width > 0.0, height > 0.0 else {
            return nil
        }
        let ratio = min(1.0, maxSide / max(width, height))
        if ratio >= 1.0 {
            return cgImage
        }
        let targetWidth = max(1, Int((width * ratio).rounded()))
        let targetHeight = max(1, Int((height * ratio).rounded()))
        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0.0, y: 0.0, width: CGFloat(targetWidth), height: CGFloat(targetHeight)))
        return context.makeImage()
    }

    /// Writes a JPEG without any metadata (no EXIF, no GPS).
    public static func writeJPEG(_ cgImage: CGImage, to url: URL, quality: CGFloat) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
            return false
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    /// A new file URL for a Smart Blur result; results older than a day are removed first.
    public static func makeOutputURL() -> URL? {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("safegram-smartblur", isDirectory: true)
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        } catch {
            return nil
        }
        if let contents = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: []) {
            let limit = Date().addingTimeInterval(-24.0 * 60.0 * 60.0)
            for file in contents {
                if let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, date < limit {
                    try? fileManager.removeItem(at: file)
                }
            }
        }
        return directory.appendingPathComponent("\(UUID().uuidString).jpg")
    }

    private static func contextRect(_ topLeftRect: CGRect, imageHeight: CGFloat) -> CGRect {
        return CGRect(x: topLeftRect.minX, y: imageHeight - topLeftRect.maxY, width: topLeftRect.width, height: topLeftRect.height)
    }

    private static func topLeftBox(_ visionBox: CGRect) -> CGRect {
        return CGRect(x: visionBox.minX, y: 1.0 - visionBox.maxY, width: visionBox.width, height: visionBox.height)
    }

    private static func box(of candidate: VNRecognizedText, range: Range<String.Index>) -> CGRect? {
        guard let observation = try? candidate.boundingBox(for: range) else {
            return nil
        }
        let box = observation.boundingBox
        if box.width <= 0.0 || box.height <= 0.0 {
            return nil
        }
        return self.topLeftBox(box)
    }

    /// The range of `value`'s digits in `text`, allowing spaces, dashes and other separators between them.
    private static func rangeOfDigits(_ value: String, in text: String) -> Range<String.Index>? {
        let digits = Array(value.filter { $0.isNumber })
        guard !digits.isEmpty else {
            return nil
        }
        var start = text.startIndex
        while start < text.endIndex {
            if text[start] == digits[0] {
                var matched = 0
                var index = start
                var end = start
                while index < text.endIndex, matched < digits.count {
                    let character = text[index]
                    if character.isNumber {
                        if character != digits[matched] {
                            break
                        }
                        matched += 1
                        end = text.index(after: index)
                    } else if !(character == " " || character == "-" || character == "." || character == "(" || character == ")") {
                        break
                    }
                    index = text.index(after: index)
                }
                if matched == digits.count {
                    return start ..< end
                }
            }
            start = text.index(after: start)
        }
        return nil
    }

    /// Digits 5...12 of a 16-digit card number inside `range`.
    private static func middleDigitsRange(in text: String, range: Range<String.Index>) -> Range<String.Index>? {
        var digitIndex = 0
        var lower: String.Index?
        var upper: String.Index?
        var index = range.lowerBound
        while index < range.upperBound {
            if text[index].isNumber {
                if digitIndex == 4 {
                    lower = index
                }
                if digitIndex == 11 {
                    upper = text.index(after: index)
                }
                digitIndex += 1
            }
            index = text.index(after: index)
        }
        guard digitIndex >= 16, let lower, let upper, lower < upper else {
            return nil
        }
        return lower ..< upper
    }
}
