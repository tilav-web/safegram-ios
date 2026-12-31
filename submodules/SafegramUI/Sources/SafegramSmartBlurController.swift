import Foundation
import UIKit
import SafegramCore

// Smart Blur before sending a photo (Safegram Android's `SafegramSmartBlurDialog`): sensitive data found by on-device
// OCR is pre-selected; a tap on a word marks it, a one-finger drag marks an area, a tap on a marked region removes it
// (a bank card first shrinks to its middle 8 digits), two fingers zoom and pan. "Hide" bakes an irreversible mosaic
// into a new JPEG; the caller swaps it in for the original and can restore the original later.

public struct SafegramSmartBlurOutput {
    public let path: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let thumbnail: UIImage
    /// Normalized, origin top-left.
    public let regions: [CGRect]
}

public enum SafegramSmartBlurResult {
    case cancelled
    case applied(SafegramSmartBlurOutput)
    case restoredOriginal
}

public enum SafegramSmartBlurStrings {
    public static var title: String {
        return SafegramConfig.tr(uz: "Maxfiy ma'lumotlarni yashirish", ru: "Скрытие личных данных", en: "Hide Sensitive Data")
    }
    public static var applied: String {
        return SafegramConfig.tr(uz: "Maxfiy ma'lumotlar yashirildi", ru: "Личные данные скрыты", en: "Sensitive data hidden")
    }
    public static var restored: String {
        return SafegramConfig.tr(uz: "Asl rasm qaytarildi", ru: "Исходное фото восстановлено", en: "Original photo restored")
    }
    static var scanning: String {
        return SafegramConfig.tr(uz: "Rasm tahlil qilinmoqda...", ru: "Анализ изображения...", en: "Analyzing image...")
    }
    static var noneFound: String {
        return SafegramConfig.tr(uz: "Rasmda maxfiy ma'lumotlar topilmadi. Agar mavjud bo'lsa, qo'lda belgilang.", ru: "Конфиденциальные данные не найдены. Если они есть, выделите их вручную.", en: "No sensitive data found. Select manually on the image if needed.")
    }
    static func found(_ count: Int) -> String {
        return SafegramConfig.tr(uz: "Topildi: \(count) ta maxfiy ma'lumot", ru: "Найдено личных данных: \(count)", en: "Sensitive items found: \(count)")
    }
    static var cardMiddle: String {
        return SafegramConfig.tr(uz: "Kartaning faqat o'rtadagi 8 raqami yashiriladi. Yana bosing — olib tashlash.", ru: "Скрыты только средние 8 цифр карты. Нажмите ещё раз, чтобы убрать.", en: "Only the card's middle 8 digits are hidden. Tap again to remove.")
    }
    static var hint: String {
        return SafegramConfig.tr(uz: "So'zga bosing — belgilash · torting — soha · ikki barmoq — kattalashtirish", ru: "Нажмите на слово — выделить · проведите — область · двумя пальцами — масштаб", en: "Tap a word to select · drag to mark an area · pinch to zoom")
    }
    static var hide: String {
        return SafegramConfig.tr(uz: "Yashirish", ru: "Скрыть", en: "Hide")
    }
    static var clear: String {
        return SafegramConfig.tr(uz: "Tozalash", ru: "Очистить", en: "Clear")
    }
    static var restore: String {
        return SafegramConfig.tr(uz: "Asl rasmni qaytarish", ru: "Вернуть оригинал", en: "Restore original")
    }
    static var close: String {
        return SafegramConfig.tr(uz: "Yopish", ru: "Закрыть", en: "Close")
    }
    static var loadFailed: String {
        return SafegramConfig.tr(uz: "Rasmni yuklab bo'lmadi", ru: "Не удалось загрузить фото", en: "Couldn't load the photo")
    }
    static var saveFailed: String {
        return SafegramConfig.tr(uz: "Rasmni saqlab bo'lmadi", ru: "Не удалось сохранить фото", en: "Couldn't save the photo")
    }
}

private let safegramSmartBlurEmerald = UIColor(red: 0x10 / 255.0, green: 0xB9 / 255.0, blue: 0x81 / 255.0, alpha: 1.0)
private let safegramSmartBlurDisplayMaxSide: CGFloat = 2048.0
private let safegramSmartBlurThumbnailMaxSide: CGFloat = 320.0

/// Presents Smart Blur full screen over the topmost controller of `view`'s window. `loadImage` delivers the original,
/// upright (`.up`), at the pixel size the result must have.
public func safegramPresentSmartBlur(
    from view: UIView,
    loadImage: @escaping (@escaping (UIImage?) -> Void) -> Void,
    initialRegions: [CGRect],
    hasAppliedRedaction: Bool,
    completion: @escaping (SafegramSmartBlurResult) -> Void
) {
    guard let rootViewController = view.window?.rootViewController else {
        completion(.cancelled)
        return
    }
    var presenter: UIViewController = rootViewController
    while let presented = presenter.presentedViewController {
        presenter = presented
    }
    let controller = SafegramSmartBlurController(loadImage: loadImage, initialRegions: initialRegions, hasAppliedRedaction: hasAppliedRedaction, completion: completion)
    presenter.present(controller, animated: true, completion: nil)
}

/// A short status pill over `view` that fades out by itself.
public func safegramShowSmartBlurToast(in view: UIView, text: String) {
    let label = SafegramSmartBlurPillLabel()
    label.text = text
    label.alpha = 0.0
    view.addSubview(label)
    let maxWidth = max(100.0, view.bounds.width - 48.0)
    let size = label.sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
    label.frame = CGRect(x: floor((view.bounds.width - size.width) / 2.0), y: floor(view.bounds.height * 0.2), width: size.width, height: size.height)
    UIView.animate(withDuration: 0.2, animations: {
        label.alpha = 1.0
    }, completion: { _ in
        UIView.animate(withDuration: 0.3, delay: 2.0, options: [], animations: {
            label.alpha = 0.0
        }, completion: { _ in
            label.removeFromSuperview()
        })
    })
}

private final class SafegramSmartBlurPillLabel: UILabel {
    private let insets = UIEdgeInsets(top: 8.0, left: 14.0, bottom: 8.0, right: 14.0)

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.font = UIFont.systemFont(ofSize: 14.0, weight: .medium)
        self.textColor = .white
        self.textAlignment = .center
        self.numberOfLines = 0
        self.backgroundColor = UIColor(white: 0.08, alpha: 0.85)
        self.layer.cornerRadius = 16.0
        self.layer.masksToBounds = true
        self.isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = super.sizeThatFits(CGSize(width: max(1.0, size.width - self.insets.left - self.insets.right), height: size.height))
        return CGSize(width: ceil(inner.width + self.insets.left + self.insets.right), height: ceil(inner.height + self.insets.top + self.insets.bottom))
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: self.insets))
    }
}

private struct SafegramSmartBlurRegion {
    enum Source {
        case detected
        case word(Int)
        case manual
    }

    let source: Source
    let rect: CGRect
    let alternateRect: CGRect?
    var usesAlternate: Bool

    var effectiveRect: CGRect {
        if self.usesAlternate, let alternateRect = self.alternateRect {
            return alternateRect
        }
        return self.rect
    }
}

private final class SafegramSmartBlurOverlayView: UIView {
    var words: [CGRect] = []
    var regions: [CGRect] = []
    var dragRect: CGRect?
    var zoomScale: CGFloat = 1.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isOpaque = false
        self.backgroundColor = .clear
        self.contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func denormalized(_ rect: CGRect) -> CGRect {
        let size = self.bounds.size
        return CGRect(x: rect.minX * size.width, y: rect.minY * size.height, width: rect.width * size.width, height: rect.height * size.height)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else {
            return
        }
        let lineScale = 1.0 / max(1.0, self.zoomScale)

        context.setStrokeColor(UIColor(white: 1.0, alpha: 0.3).cgColor)
        context.setLineWidth(1.0 * lineScale)
        for word in self.words {
            let path = UIBezierPath(roundedRect: self.denormalized(word).insetBy(dx: -1.0, dy: -1.0), cornerRadius: 2.0 * lineScale)
            context.addPath(path.cgPath)
        }
        context.strokePath()

        context.setStrokeColor(safegramSmartBlurEmerald.cgColor)
        context.setLineWidth(2.0 * lineScale)
        for region in self.regions {
            let path = UIBezierPath(roundedRect: self.denormalized(region).insetBy(dx: -2.0, dy: -2.0), cornerRadius: 3.0 * lineScale)
            context.addPath(path.cgPath)
        }
        context.strokePath()

        if let dragRect = self.dragRect {
            let frame = self.denormalized(dragRect)
            context.setFillColor(safegramSmartBlurEmerald.withAlphaComponent(0.18).cgColor)
            context.fill(frame)
            context.setStrokeColor(safegramSmartBlurEmerald.cgColor)
            context.setLineWidth(2.0 * lineScale)
            context.setLineDash(phase: 0.0, lengths: [6.0 * lineScale, 4.0 * lineScale])
            context.stroke(frame)
        }
    }
}

private func safegramSmartBlurMakeOutput(fullImage: CGImage, regions: [CGRect]) -> SafegramSmartBlurOutput? {
    guard let rendered = SafegramSmartBlur.renderMosaic(cgImage: fullImage, regions: regions), let url = SafegramSmartBlur.makeOutputURL() else {
        return nil
    }
    guard SafegramSmartBlur.writeJPEG(rendered, to: url, quality: 0.92) else {
        try? FileManager.default.removeItem(at: url)
        return nil
    }
    let thumbnail = SafegramSmartBlur.scaled(cgImage: rendered, maxSide: safegramSmartBlurThumbnailMaxSide) ?? rendered
    return SafegramSmartBlurOutput(path: url.path, pixelWidth: rendered.width, pixelHeight: rendered.height, thumbnail: UIImage(cgImage: thumbnail), regions: regions)
}

private final class SafegramSmartBlurController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let loadImage: (@escaping (UIImage?) -> Void) -> Void
    private let initialRegions: [CGRect]
    private let hasAppliedRedaction: Bool
    private var completion: ((SafegramSmartBlurResult) -> Void)?

    private var fullImage: CGImage?
    private var displayImage: CGImage?
    private var scanResult: SafegramSmartBlurScan?
    private var regions: [SafegramSmartBlurRegion] = []
    private var dragStart: CGPoint?
    private var isScanning = true
    private var isSaving = false
    private var previewGeneration = 0
    private var statusGeneration = 0
    private var laidOutImageSize: CGSize?

    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let clearButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let imageView = UIImageView()
    private let overlayView = SafegramSmartBlurOverlayView(frame: .zero)
    private let statusLabel = SafegramSmartBlurPillLabel()
    private let hintLabel = UILabel()
    private let restoreButton = UIButton(type: .system)
    private let hideButton = UIButton(type: .system)
    private let activityIndicator = UIActivityIndicatorView(style: .large)

    init(loadImage: @escaping (@escaping (UIImage?) -> Void) -> Void, initialRegions: [CGRect], hasAppliedRedaction: Bool, completion: @escaping (SafegramSmartBlurResult) -> Void) {
        self.loadImage = loadImage
        self.initialRegions = initialRegions
        self.hasAppliedRedaction = hasAppliedRedaction
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .fullScreen
        self.modalPresentationCapturesStatusBarAppearance = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return .allButUpsideDown
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .black

        self.closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17.0, weight: .semibold)), for: .normal)
        self.closeButton.tintColor = .white
        self.closeButton.accessibilityLabel = SafegramSmartBlurStrings.close
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.view.addSubview(self.closeButton)

        self.titleLabel.text = SafegramSmartBlurStrings.title
        self.titleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.titleLabel.textColor = .white
        self.titleLabel.textAlignment = .center
        self.titleLabel.adjustsFontSizeToFitWidth = true
        self.titleLabel.minimumScaleFactor = 0.7
        self.view.addSubview(self.titleLabel)

        self.clearButton.setTitle(SafegramSmartBlurStrings.clear, for: .normal)
        self.clearButton.titleLabel?.font = UIFont.systemFont(ofSize: 16.0, weight: .regular)
        self.clearButton.tintColor = .white
        self.clearButton.addTarget(self, action: #selector(self.clearPressed), for: .touchUpInside)
        self.view.addSubview(self.clearButton)

        self.scrollView.delegate = self
        self.scrollView.minimumZoomScale = 1.0
        self.scrollView.maximumZoomScale = 6.0
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.showsHorizontalScrollIndicator = false
        self.scrollView.delaysContentTouches = false
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.panGestureRecognizer.minimumNumberOfTouches = 2
        self.view.addSubview(self.scrollView)

        self.imageView.contentMode = .scaleToFill
        self.contentView.addSubview(self.imageView)
        self.overlayView.isUserInteractionEnabled = true
        self.contentView.addSubview(self.overlayView)
        self.scrollView.addSubview(self.contentView)

        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(self.handleTap(_:)))
        self.overlayView.addGestureRecognizer(tapRecognizer)
        let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
        panRecognizer.maximumNumberOfTouches = 1
        panRecognizer.delegate = self
        self.overlayView.addGestureRecognizer(panRecognizer)

        self.statusLabel.alpha = 0.0
        self.view.addSubview(self.statusLabel)

        self.hintLabel.text = SafegramSmartBlurStrings.hint
        self.hintLabel.font = UIFont.systemFont(ofSize: 12.0)
        self.hintLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.hintLabel.textAlignment = .center
        self.hintLabel.numberOfLines = 2
        self.hintLabel.adjustsFontSizeToFitWidth = true
        self.hintLabel.minimumScaleFactor = 0.8
        self.view.addSubview(self.hintLabel)

        self.restoreButton.setTitle(SafegramSmartBlurStrings.restore, for: .normal)
        self.restoreButton.titleLabel?.font = UIFont.systemFont(ofSize: 16.0, weight: .regular)
        self.restoreButton.tintColor = .white
        self.restoreButton.isHidden = !self.hasAppliedRedaction
        self.restoreButton.addTarget(self, action: #selector(self.restorePressed), for: .touchUpInside)
        self.view.addSubview(self.restoreButton)

        self.hideButton.titleLabel?.font = UIFont.systemFont(ofSize: 16.0, weight: .semibold)
        self.hideButton.tintColor = .white
        self.hideButton.backgroundColor = safegramSmartBlurEmerald
        self.hideButton.layer.cornerRadius = 22.0
        self.hideButton.addTarget(self, action: #selector(self.hidePressed), for: .touchUpInside)
        self.view.addSubview(self.hideButton)

        self.activityIndicator.color = .white
        self.activityIndicator.hidesWhenStopped = true
        self.view.addSubview(self.activityIndicator)
        self.activityIndicator.startAnimating()

        self.updateControls()
        self.showStatus(SafegramSmartBlurStrings.scanning, duration: nil)

        self.loadImage({ [weak self] image in
            DispatchQueue.main.async {
                self?.imageLoaded(image)
            }
        })
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        let sideInset: CGFloat = 16.0

        let topBarY = safe.top
        let topBarHeight: CGFloat = 48.0
        self.closeButton.frame = CGRect(x: safe.left + 6.0, y: topBarY, width: 44.0, height: topBarHeight)
        let clearSize = self.clearButton.sizeThatFits(CGSize(width: 160.0, height: topBarHeight))
        let clearWidth = min(160.0, clearSize.width + 12.0)
        self.clearButton.frame = CGRect(x: bounds.width - safe.right - 8.0 - clearWidth, y: topBarY, width: clearWidth, height: topBarHeight)
        let titleInset = max(self.closeButton.frame.maxX, bounds.width - self.clearButton.frame.minX) + 8.0
        self.titleLabel.frame = CGRect(x: titleInset, y: topBarY, width: max(0.0, bounds.width - titleInset * 2.0), height: topBarHeight)

        let bottomButtonHeight: CGFloat = 44.0
        let bottomY = bounds.height - max(safe.bottom, 12.0) - bottomButtonHeight - 8.0
        let hideWidth: CGFloat = min(220.0, bounds.width * 0.45)
        self.hideButton.frame = CGRect(x: bounds.width - safe.right - sideInset - hideWidth, y: bottomY, width: hideWidth, height: bottomButtonHeight)
        self.restoreButton.frame = CGRect(x: safe.left + sideInset, y: bottomY, width: max(0.0, self.hideButton.frame.minX - safe.left - sideInset * 2.0), height: bottomButtonHeight)
        self.restoreButton.contentHorizontalAlignment = .left
        let hintHeight: CGFloat = 34.0
        self.hintLabel.frame = CGRect(x: safe.left + sideInset, y: bottomY - hintHeight - 6.0, width: max(0.0, bounds.width - safe.left - safe.right - sideInset * 2.0), height: hintHeight)

        let scrollFrame = CGRect(x: safe.left, y: topBarY + topBarHeight, width: max(1.0, bounds.width - safe.left - safe.right), height: max(1.0, self.hintLabel.frame.minY - 6.0 - (topBarY + topBarHeight)))
        if self.scrollView.frame != scrollFrame {
            self.scrollView.frame = scrollFrame
            self.laidOutImageSize = nil
        }
        self.layoutImage()

        self.activityIndicator.center = CGPoint(x: scrollFrame.midX, y: scrollFrame.midY)
        self.layoutStatus()
    }

    private func layoutImage() {
        guard let displayImage = self.displayImage else {
            return
        }
        let imageSize = CGSize(width: CGFloat(displayImage.width), height: CGFloat(displayImage.height))
        let available = self.scrollView.bounds.size
        guard imageSize.width > 0.0, imageSize.height > 0.0, available.width > 0.0, available.height > 0.0 else {
            return
        }
        let scale = min(available.width / imageSize.width, available.height / imageSize.height)
        let fitted = CGSize(width: floor(imageSize.width * scale), height: floor(imageSize.height * scale))
        if self.laidOutImageSize != fitted {
            self.laidOutImageSize = fitted
            self.scrollView.zoomScale = 1.0
            self.contentView.frame = CGRect(origin: .zero, size: fitted)
            self.imageView.frame = CGRect(origin: .zero, size: fitted)
            self.overlayView.frame = CGRect(origin: .zero, size: fitted)
            self.scrollView.contentSize = fitted
            self.overlayView.setNeedsDisplay()
        }
        self.centerContent()
    }

    private func centerContent() {
        let available = self.scrollView.bounds.size
        let content = self.contentView.frame.size
        let horizontal = max(0.0, (available.width - content.width) / 2.0)
        let vertical = max(0.0, (available.height - content.height) / 2.0)
        self.scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    private func layoutStatus() {
        let bounds = self.view.bounds
        let maxWidth = max(100.0, bounds.width - 48.0)
        let size = self.statusLabel.sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
        self.statusLabel.frame = CGRect(x: floor((bounds.width - size.width) / 2.0), y: self.scrollView.frame.minY + 12.0, width: size.width, height: size.height)
    }

    private func showStatus(_ text: String, duration: Double?) {
        self.statusGeneration += 1
        let generation = self.statusGeneration
        self.statusLabel.text = text
        self.layoutStatus()
        UIView.animate(withDuration: 0.2, animations: {
            self.statusLabel.alpha = 1.0
        })
        if let duration {
            DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: { [weak self] in
                self?.hideStatus(generation: generation)
            })
        }
    }

    private func hideStatus(generation: Int? = nil) {
        if let generation, generation != self.statusGeneration {
            return
        }
        UIView.animate(withDuration: 0.25, animations: {
            self.statusLabel.alpha = 0.0
        })
    }

    private func updateControls() {
        let isBusy = self.isScanning || self.isSaving
        let count = self.regions.count
        let title = count > 0 ? "\(SafegramSmartBlurStrings.hide) (\(count))" : SafegramSmartBlurStrings.hide
        self.hideButton.setTitle(title, for: .normal)
        self.hideButton.isEnabled = !isBusy && count > 0
        self.hideButton.alpha = self.hideButton.isEnabled ? 1.0 : 0.45
        self.clearButton.isEnabled = !isBusy && count > 0
        self.clearButton.alpha = self.clearButton.isEnabled ? 1.0 : 0.45
        self.restoreButton.isEnabled = !self.isSaving
        self.overlayView.isUserInteractionEnabled = !isBusy
    }

    private func regionsChanged() {
        self.overlayView.regions = self.regions.map { $0.effectiveRect }
        self.overlayView.setNeedsDisplay()
        self.updateControls()
        self.rebuildPreview()
    }

    private func rebuildPreview() {
        guard let displayImage = self.displayImage else {
            return
        }
        self.previewGeneration += 1
        let generation = self.previewGeneration
        let rects = self.regions.map { $0.effectiveRect }
        if rects.isEmpty {
            self.imageView.image = UIImage(cgImage: displayImage)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let rendered = SafegramSmartBlur.renderMosaic(cgImage: displayImage, regions: rects) ?? displayImage
            DispatchQueue.main.async { [weak self] in
                guard let self, self.previewGeneration == generation else {
                    return
                }
                self.imageView.image = UIImage(cgImage: rendered)
            }
        }
    }

    private func imageLoaded(_ image: UIImage?) {
        guard let cgImage = image?.cgImage else {
            self.activityIndicator.stopAnimating()
            self.showStatus(SafegramSmartBlurStrings.loadFailed, duration: nil)
            return
        }
        self.fullImage = cgImage
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let display = SafegramSmartBlur.scaled(cgImage: cgImage, maxSide: safegramSmartBlurDisplayMaxSide) ?? cgImage
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.displayImage = display
                self.imageView.image = UIImage(cgImage: display)
                self.laidOutImageSize = nil
                self.view.setNeedsLayout()
                self.regions = self.initialRegions.map { SafegramSmartBlurRegion(source: .manual, rect: $0, alternateRect: nil, usesAlternate: false) }
                self.regionsChanged()
            }
            let scan = SafegramSmartBlur.scanSync(cgImage: cgImage)
            DispatchQueue.main.async { [weak self] in
                self?.scanFinished(scan)
            }
        }
    }

    private func scanFinished(_ scan: SafegramSmartBlurScan) {
        self.scanResult = scan
        self.isScanning = false
        self.activityIndicator.stopAnimating()

        var added = 0
        for item in scan.sensitive {
            let isCovered = self.regions.contains(where: { region in
                if SafegramSmartBlur.overlap(region.effectiveRect, item.box) > 0.5 {
                    return true
                }
                if let partialBox = item.partialBox, SafegramSmartBlur.overlap(region.effectiveRect, partialBox) > 0.8 {
                    return true
                }
                return false
            })
            if isCovered {
                continue
            }
            self.regions.append(SafegramSmartBlurRegion(source: .detected, rect: item.box, alternateRect: item.partialBox, usesAlternate: false))
            added += 1
        }
        self.overlayView.words = scan.words.map { $0.box }
        self.regionsChanged()

        if added > 0 {
            self.showStatus(SafegramSmartBlurStrings.found(added), duration: 2.5)
        } else if self.regions.isEmpty {
            self.showStatus(SafegramSmartBlurStrings.noneFound, duration: 3.6)
        } else {
            self.hideStatus()
        }
    }

    private func normalizedPoint(_ point: CGPoint) -> CGPoint {
        let size = self.overlayView.bounds.size
        guard size.width > 0.0, size.height > 0.0 else {
            return .zero
        }
        return CGPoint(x: min(1.0, max(0.0, point.x / size.width)), y: min(1.0, max(0.0, point.y / size.height)))
    }

    private func touchTolerance() -> CGSize {
        let size = self.overlayView.bounds.size
        let zoom = max(1.0, self.scrollView.zoomScale)
        guard size.width > 0.0, size.height > 0.0 else {
            return .zero
        }
        return CGSize(width: (8.0 / zoom) / size.width, height: (8.0 / zoom) / size.height)
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, !self.isScanning, !self.isSaving else {
            return
        }
        let point = self.normalizedPoint(recognizer.location(in: self.overlayView))
        let tolerance = self.touchTolerance()

        if let index = self.regions.lastIndex(where: { $0.effectiveRect.insetBy(dx: -tolerance.width, dy: -tolerance.height).contains(point) }) {
            var region = self.regions[index]
            if region.alternateRect != nil && !region.usesAlternate {
                region.usesAlternate = true
                self.regions[index] = region
                self.showStatus(SafegramSmartBlurStrings.cardMiddle, duration: 2.5)
            } else {
                self.regions.remove(at: index)
                self.hideStatus()
            }
            self.regionsChanged()
            return
        }
        if let words = self.scanResult?.words, let index = words.firstIndex(where: { $0.box.insetBy(dx: -tolerance.width, dy: -tolerance.height).contains(point) }) {
            self.regions.append(SafegramSmartBlurRegion(source: .word(index), rect: words[index].box, alternateRect: nil, usesAlternate: false))
            self.hideStatus()
            self.regionsChanged()
        }
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let point = self.normalizedPoint(recognizer.location(in: self.overlayView))
        switch recognizer.state {
        case .began:
            self.dragStart = point
            self.overlayView.dragRect = nil
            self.hideStatus()
        case .changed:
            if let start = self.dragStart {
                self.overlayView.dragRect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
                self.overlayView.setNeedsDisplay()
            }
        case .ended:
            if let rect = self.overlayView.dragRect {
                let size = self.overlayView.bounds.size
                if rect.width * size.width >= 6.0 && rect.height * size.height >= 6.0 {
                    self.regions.append(SafegramSmartBlurRegion(source: .manual, rect: rect, alternateRect: nil, usesAlternate: false))
                }
            }
            self.dragStart = nil
            self.overlayView.dragRect = nil
            self.regionsChanged()
        default:
            self.dragStart = nil
            self.overlayView.dragRect = nil
            self.overlayView.setNeedsDisplay()
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UIPanGestureRecognizer {
            return gestureRecognizer.numberOfTouches <= 1 && !self.isScanning && !self.isSaving
        }
        return true
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return self.contentView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        self.centerContent()
        self.overlayView.zoomScale = scrollView.zoomScale
        self.overlayView.setNeedsDisplay()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        self.overlayView.contentScaleFactor = self.traitCollection.displayScale * min(3.0, max(1.0, scale))
        self.overlayView.setNeedsDisplay()
    }

    @objc private func closePressed() {
        self.finish(.cancelled)
    }

    @objc private func clearPressed() {
        guard !self.isScanning, !self.isSaving else {
            return
        }
        self.regions.removeAll()
        self.regionsChanged()
    }

    @objc private func restorePressed() {
        guard !self.isSaving else {
            return
        }
        self.finish(.restoredOriginal)
    }

    @objc private func hidePressed() {
        guard let fullImage = self.fullImage, !self.regions.isEmpty, !self.isScanning, !self.isSaving else {
            return
        }
        self.isSaving = true
        self.updateControls()
        self.activityIndicator.startAnimating()
        let rects = self.regions.map { $0.effectiveRect }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let output = safegramSmartBlurMakeOutput(fullImage: fullImage, regions: rects)
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    if let output {
                        try? FileManager.default.removeItem(atPath: output.path)
                    }
                    return
                }
                self.isSaving = false
                self.activityIndicator.stopAnimating()
                if let output {
                    self.finish(.applied(output))
                } else {
                    self.updateControls()
                    self.showStatus(SafegramSmartBlurStrings.saveFailed, duration: 2.5)
                }
            }
        }
    }

    private func finish(_ result: SafegramSmartBlurResult) {
        guard let completion = self.completion else {
            return
        }
        self.completion = nil
        self.dismiss(animated: true, completion: {
            completion(result)
        })
    }
}
