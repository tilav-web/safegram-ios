import Foundation
import UIKit
import Photos
import Display
import SwiftSignalKit
import TelegramCore
import MediaEditor
import ChatMediaSend
import SafegramCore
import SafegramUI

// Smart Blur in the chat media editor (photo picker gallery, camera captures, single photos): a shield button below
// the selection check opens SafegramUI's Smart Blur; its result replaces the photo in this editor (the page is
// reloaded on the redacted file) and in the send pipeline (`safegramSmartBlurApplyRedaction`, ChatMediaSend). Hooks:
// SAFEGRAM_HOOKS.md, "Chat media editor".

private let safegramSmartBlurButtonTag = 0x5AFE_B1
private let safegramSmartBlurButtonSize: CGFloat = 40.0
/// Larger photos are redacted at this size; their earlier editor values (made for the original size) are dropped.
private let safegramSmartBlurMaxSide: CGFloat = 4096.0

private let safegramSmartBlurButtonBackground: UIImage? = generateImage(CGSize(width: safegramSmartBlurButtonSize, height: safegramSmartBlurButtonSize), rotatedContext: { size, context in
    context.clear(CGRect(origin: .zero, size: size))
    context.setFillColor(UIColor(white: 0.0, alpha: 0.5).cgColor)
    context.fillEllipse(in: CGRect(origin: .zero, size: size))
})

/// The item the editor shows: the redacted copy when Smart Blur was applied to it.
func safegramSmartBlurEditorItem(_ item: ChatMediaEditorItem, store: ChatMediaEditorItemStore) -> ChatMediaEditorItem {
    guard let redaction = safegramSmartBlurRedaction(store: store, uniqueId: item.uniqueId) else {
        return item
    }
    return ChatMediaEditorItem(uniqueId: item.uniqueId, source: .imageFile(path: redaction.path, dimensions: redaction.dimensions), thumbnail: redaction.thumbnail)
}

private func safegramSmartBlurTargetSize(_ size: CGSize) -> CGSize {
    guard size.width > 0.0, size.height > 0.0 else {
        return size
    }
    let ratio = min(1.0, safegramSmartBlurMaxSide / max(size.width, size.height))
    if ratio >= 1.0 {
        return CGSize(width: size.width.rounded(), height: size.height.rounded())
    }
    return CGSize(width: max(1.0, (size.width * ratio).rounded()), height: max(1.0, (size.height * ratio).rounded()))
}

/// Draws `image` upright at exactly `pixelSize` (8 bits per channel, sRGB, opaque).
private func safegramSmartBlurNormalizedImage(_ image: UIImage, pixelSize: CGSize) -> UIImage? {
    guard pixelSize.width >= 1.0, pixelSize.height >= 1.0 else {
        return nil
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = true
    format.preferredRange = .standard
    return UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: pixelSize))
    }
}

/// Loads the original of an editor item, upright, at the size the redacted copy will have. Calls back on any queue.
private func safegramSmartBlurLoadOriginal(_ item: ChatMediaEditorItem, completion: @escaping (UIImage?) -> Void) {
    switch item.source {
    case let .asset(asset):
        let targetSize = safegramSmartBlurTargetSize(CGSize(width: CGFloat(asset.pixelWidth), height: CGFloat(asset.pixelHeight)))
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false
        let _ = PHImageManager.default().requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit, options: options, resultHandler: { image, info in
            if let isDegraded = info?[PHImageResultIsDegradedKey] as? Bool, isDegraded {
                return
            }
            guard let image else {
                completion(nil)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                completion(safegramSmartBlurNormalizedImage(image, pixelSize: targetSize))
            }
        })
    case let .image(image):
        DispatchQueue.global(qos: .userInitiated).async {
            let targetSize = safegramSmartBlurTargetSize(CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale))
            completion(safegramSmartBlurNormalizedImage(image, pixelSize: targetSize))
        }
    case let .imageFile(path, dimensions):
        DispatchQueue.global(qos: .userInitiated).async {
            guard let image = UIImage(contentsOfFile: path) else {
                completion(nil)
                return
            }
            var size = dimensions.cgSize
            if size.width <= 0.0 || size.height <= 0.0 {
                size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
            }
            completion(safegramSmartBlurNormalizedImage(image, pixelSize: safegramSmartBlurTargetSize(size)))
        }
    case .video:
        completion(nil)
    }
}

extension ChatMediaEditorScreen.Node {
    private var safegramSmartBlurIsAvailable: Bool {
        if self.subject.isVideo || self.isFilePreview {
            return false
        }
        let item = self.pageModel.currentItem
        if item.isAnimation {
            return false
        }
        switch item.source {
        case let .asset(asset):
            return asset.mediaType == .image
        case .image, .imageFile:
            return true
        case .video:
            return false
        }
    }

    func safegramUpdateSmartBlurButton(layout: ContainerViewLayout, safeInsets: UIEdgeInsets, transition: ContainedViewLayoutTransition) {
        let existing = self.view.viewWithTag(safegramSmartBlurButtonTag) as? UIButton
        guard self.safegramSmartBlurIsAvailable else {
            existing?.removeFromSuperview()
            return
        }
        let toolbarSide = self.toolbarSide(layout: layout)
        let checkFrame = chatMediaEditorCheckButtonFrame(size: layout.size, safeInsets: safeInsets, statusIsland: chatMediaEditorStatusIslandRow(layout: layout), toolbarSide: toolbarSide)
        let buttonFrame = CGRect(x: floor(checkFrame.midX - safegramSmartBlurButtonSize / 2.0), y: checkFrame.maxY + 14.0, width: safegramSmartBlurButtonSize, height: safegramSmartBlurButtonSize)

        let button: UIButton
        if let existing {
            button = existing
            transition.updateFrame(view: button, frame: buttonFrame)
        } else {
            button = UIButton(type: .custom)
            button.tag = safegramSmartBlurButtonTag
            button.setBackgroundImage(safegramSmartBlurButtonBackground, for: .normal)
            button.accessibilityLabel = SafegramSmartBlurStrings.title
            button.addTarget(self, action: #selector(self.safegramSmartBlurButtonPressed), for: .touchUpInside)
            self.view.insertSubview(button, aboveSubview: self.pagerView)
            button.frame = buttonFrame
        }
        let isApplied = safegramSmartBlurRedaction(store: self.pageModel.store, uniqueId: self.pageModel.currentItem.uniqueId) != nil
        let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .semibold)
        button.setImage(UIImage(systemName: isApplied ? "checkmark.shield.fill" : "eye.slash", withConfiguration: symbolConfiguration), for: .normal)
        button.tintColor = isApplied ? UIColor(red: 0x34 / 255.0, green: 0xD3 / 255.0, blue: 0x99 / 255.0, alpha: 1.0) : .white
        button.accessibilityValue = isApplied ? SafegramSmartBlurStrings.applied : nil

        let isHidden = self.activeTool != nil || self.isInterfaceHiddenBySwipe || self.isEditingCaption || (layout.inputHeight ?? 0.0) > 0.0 || self.isSending || (self.controller?.isDismissing ?? true)
        transition.updateAlpha(layer: button.layer, alpha: isHidden ? 0.0 : 1.0)
        button.isUserInteractionEnabled = !isHidden
    }

    @objc func safegramSmartBlurButtonPressed() {
        guard self.safegramSmartBlurIsAvailable, self.activeTool == nil, !self.isSending, !self.isInvalidated, let controller = self.controller, !controller.isDismissing else {
            return
        }
        let item = self.pageModel.currentItem
        let uniqueId = item.uniqueId
        let existing = safegramSmartBlurRedaction(store: self.pageModel.store, uniqueId: uniqueId)
        safegramPresentSmartBlur(from: self.view, loadImage: { completion in
            safegramSmartBlurLoadOriginal(item, completion: completion)
        }, initialRegions: existing?.regions ?? [], hasAppliedRedaction: existing != nil, completion: { [weak self] result in
            self?.safegramSmartBlurFinished(result, uniqueId: uniqueId)
        })
    }

    private func safegramSmartBlurFinished(_ result: SafegramSmartBlurResult, uniqueId: String) {
        let store = self.pageModel.store
        guard !self.isInvalidated, self.pageModel.currentItem.uniqueId == uniqueId, self.activeTool == nil, !self.isSending else {
            if case let .applied(output) = result {
                try? FileManager.default.removeItem(atPath: output.path)
            }
            return
        }
        switch result {
        case .cancelled:
            return
        case let .applied(output):
            safegramSetSmartBlurRedaction(SafegramSmartBlurRedaction(path: output.path, dimensions: PixelDimensions(width: Int32(output.pixelWidth), height: Int32(output.pixelHeight)), thumbnail: output.thumbnail, regions: output.regions), store: store, uniqueId: uniqueId)
            self.safegramReloadCurrentItem()
            self.controller?.captions?.setEditedThumbnail(output.thumbnail, for: uniqueId)
            safegramShowSmartBlurToast(in: self.view, text: SafegramSmartBlurStrings.applied)
        case .restoredOriginal:
            guard safegramSmartBlurRedaction(store: store, uniqueId: uniqueId) != nil else {
                return
            }
            safegramSetSmartBlurRedaction(nil, store: store, uniqueId: uniqueId)
            self.safegramReloadCurrentItem()
            if !chatMediaEditorValuesHaveVisualEdits(self.mediaEditor.values) {
                self.controller?.captions?.setEditedThumbnail(nil, for: uniqueId)
            }
            safegramShowSmartBlurToast(in: self.view, text: SafegramSmartBlurStrings.restored)
        }
    }

    /// Rebuilds the current page on its current source (redacted or original), keeping the edits when they fit.
    private func safegramReloadCurrentItem() {
        let store = self.pageModel.store
        let item = self.pageModel.currentItem
        let uniqueId = item.uniqueId
        let displayedItem = safegramSmartBlurEditorItem(item, store: store)
        let values = self.captureCurrentValues()
        let lockedAspectRatio = self.cropLockedAspectRatio

        let keepsValues = values.originalDimensions == displayedItem.source.dimensions
        if keepsValues {
            if self.isGallery {
                self.pageModel.save(values: values, lockedAspectRatio: lockedAspectRatio)
            }
        } else if store.entry(for: uniqueId) != nil {
            store.update(uniqueId) { entry in
                entry.values = nil
                entry.lockedAspectRatio = nil
            }
        }
        // The stored edited thumbnail shows the photo before this change; it is composed again on the next save.
        if store.entry(for: uniqueId)?.thumbnail != nil {
            store.update(uniqueId) { entry in
                entry.thumbnail = nil
            }
        }
        let restoredValues: MediaEditorValues? = keepsValues ? values : nil

        self.teardownCurrentItem()
        self.applyItemComponents(ChatMediaEditorItemComponents(context: self.context, item: displayedItem, values: restoredValues), uniqueId: uniqueId)
        self.cropLockedAspectRatio = keepsValues ? lockedAspectRatio : nil
        self.installCurrentItem(values: restoredValues)
        self.requestLayout(transition: .immediate)
    }
}
