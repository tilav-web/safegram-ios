import Foundation
import UIKit
import TelegramCore
import MediaEditor

/// A photo whose sensitive data Smart Blur hid before sending: the redacted copy (a JPEG without metadata, same pixel
/// size as the original when the original is at most 4096 px) replaces the original in the send pipeline.
public struct SafegramSmartBlurRedaction {
    public let path: String
    public let dimensions: PixelDimensions
    public let thumbnail: UIImage
    /// Normalized, origin top-left: reopening Smart Blur starts from them.
    public let regions: [CGRect]

    public init(path: String, dimensions: PixelDimensions, thumbnail: UIImage, regions: [CGRect]) {
        self.path = path
        self.dimensions = dimensions
        self.thumbnail = thumbnail
        self.regions = regions
    }
}

private final class SafegramSmartBlurRedactionsBox {
    var redactions: [String: SafegramSmartBlurRedaction] = [:]
}

// Keyed weakly by the editor's item store, so a redaction lives exactly as long as the selection it belongs to.
private let safegramSmartBlurRedactionsLock = NSLock()
private let safegramSmartBlurRedactionsTable = NSMapTable<ChatMediaEditorItemStore, SafegramSmartBlurRedactionsBox>(keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

public func safegramSmartBlurRedaction(store: ChatMediaEditorItemStore, uniqueId: String) -> SafegramSmartBlurRedaction? {
    safegramSmartBlurRedactionsLock.lock()
    defer {
        safegramSmartBlurRedactionsLock.unlock()
    }
    return safegramSmartBlurRedactionsTable.object(forKey: store)?.redactions[uniqueId]
}

/// Stores (or with `nil` removes) the redaction of an item; the replaced redaction's file is deleted.
public func safegramSetSmartBlurRedaction(_ redaction: SafegramSmartBlurRedaction?, store: ChatMediaEditorItemStore, uniqueId: String) {
    safegramSmartBlurRedactionsLock.lock()
    let box: SafegramSmartBlurRedactionsBox
    if let current = safegramSmartBlurRedactionsTable.object(forKey: store) {
        box = current
    } else {
        box = SafegramSmartBlurRedactionsBox()
        safegramSmartBlurRedactionsTable.setObject(box, forKey: store)
    }
    let previous = box.redactions[uniqueId]
    box.redactions[uniqueId] = redaction
    safegramSmartBlurRedactionsLock.unlock()

    if let previous, previous.path != redaction?.path {
        try? FileManager.default.removeItem(atPath: previous.path)
    }
}

/// Send-pipeline hook: a photo with a Smart Blur redaction is sent from the redacted file. Editor values are kept when
/// they were made for the same pixel size; the thumbnail is never the original's.
public func safegramSmartBlurApplyRedaction(_ item: ChatMediaSendItem, store: ChatMediaEditorItemStore) -> ChatMediaSendItem {
    guard let redaction = safegramSmartBlurRedaction(store: store, uniqueId: item.uniqueId) else {
        return item
    }
    switch item.source {
    case .libraryAsset(_, _, false, _), .livePhoto, .image, .imageFile:
        break
    default:
        return item
    }
    var result = item
    result.source = .imageFile(path: redaction.path, dimensions: redaction.dimensions)
    result.renderedImage = nil
    result.options.isLivePhoto = false
    result.options.livePhotoLoopOrBounce = false
    if let values = result.values, values.originalDimensions != redaction.dimensions {
        result.values = nil
        result.stickers = []
        result.options.hasAnimatedPainting = false
    }
    if result.values == nil || store.entry(for: item.uniqueId)?.thumbnail == nil {
        result.thumbnail = redaction.thumbnail
    }
    return result
}

public func safegramSmartBlurApplyRedactions(_ items: [ChatMediaSendItem], store: ChatMediaEditorItemStore) -> [ChatMediaSendItem] {
    return items.map { safegramSmartBlurApplyRedaction($0, store: store) }
}
