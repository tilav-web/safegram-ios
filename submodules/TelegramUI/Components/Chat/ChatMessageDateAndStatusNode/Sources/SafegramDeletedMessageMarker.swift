import Foundation
import UIKit
import Display
import TelegramCore
import AccountContext
import SafegramCore

// Safegram: Anti-Delete's marker. A message someone else deleted and this device kept (`SafegramHistoryManager`) shows
// a trash icon before its time, as Safegram Android does (ChatMessageCell, `msg_delete` span). Every other message's
// time text is returned unchanged, so its layout does not change. Hook: the last line of
// `stringForMessageTimestampStatus` (see ios/SAFEGRAM_HOOKS.md).
//
// The time text only carries an invisible prefix (`safegramDeletedMarkerPrefix`); `ChatMessageDateAndStatusNode`
// strips it and draws a solid red icon at the time's size, before it, as it does the views eye. It used to be the
// 🗑 emoji, grey and hard to see on a green bubble or a photo.

/// Two INVISIBLE SEPARATORs: draws nothing, should the text ever be shown somewhere other than the status node.
private let safegramDeletedMarkerPrefix = "\u{2063}\u{2063}"

/// `dateText` with the marker in front when the message was kept after being deleted by someone else.
func safegramDeletedMessageMarkerDateText(context: AccountContext, message: EngineMessage, dateText: String) -> String {
    guard message.id.namespace == Namespaces.Message.Cloud else {
        return dateText
    }
    if SafegramHistoryManager.shared.isMessagePreservedAfterDelete(accountId: context.account.peerId.toInt64(), peerId: message.id.peerId.toInt64(), messageId: message.id.id) {
        return safegramDeletedMarkerPrefix + dateText
    }
    return dateText
}

/// The time text without the marker, and whether it had one.
func safegramParseDeletedMessageMarker(_ dateText: String) -> (text: String, isDeleted: Bool) {
    if dateText.hasPrefix(safegramDeletedMarkerPrefix) {
        return (String(dateText.dropFirst(safegramDeletedMarkerPrefix.count)), true)
    }
    return (dateText, false)
}

private let safegramDeletedIconLock = NSLock()
private var safegramDeletedIconCache: [String: UIImage] = [:]

/// The red every deleted marker uses, whatever the bubble: the time's own colour blended into green bubbles and photos.
let safegramDeletedMarkerColor = UIColor(rgb: 0xFF453A)

/// A solid trash can as tall as the time's digits, in `color`. Layout runs off the main queue, hence the lock.
func safegramDeletedMessageIcon(color: UIColor, fontSize: CGFloat) -> UIImage? {
    let height = max(8.0, floor(fontSize * 0.95))
    let width = floor(height * 0.86)
    let key = "\(color.argb)_\(height)"
    safegramDeletedIconLock.lock()
    if let cached = safegramDeletedIconCache[key] {
        safegramDeletedIconLock.unlock()
        return cached
    }
    safegramDeletedIconLock.unlock()

    // A solid can (as SF Symbols' "trash.fill"): at the time's size an outline is too thin to see on a coloured bubble.
    let image = generateImage(CGSize(width: width, height: height), rotatedContext: { size, context in
        context.clear(CGRect(origin: CGPoint(), size: size))
        let w = size.width
        let h = size.height
        let stroke: CGFloat = max(1.0, floor(h / 8.0 * 2.0) / 2.0)

        context.setFillColor(color.cgColor)
        context.setStrokeColor(color.cgColor)

        // Handle: a small arch above the lid.
        context.setLineWidth(stroke)
        context.setLineJoin(.round)
        let handle = CGRect(x: w * 0.34, y: stroke / 2.0, width: w * 0.32, height: h * 0.2)
        context.addPath(UIBezierPath(roundedRect: handle, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: stroke, height: stroke)).cgPath)
        context.strokePath()

        // Lid.
        let lid = CGRect(x: 0.0, y: h * 0.17, width: w, height: stroke * 1.4)
        context.addPath(UIBezierPath(roundedRect: lid, cornerRadius: stroke * 0.7).cgPath)
        context.fillPath()

        // Can: a tapering body with rounded bottom corners.
        let bodyTop = lid.maxY + stroke * 0.5
        let body = UIBezierPath()
        let radius = stroke * 1.2
        body.move(to: CGPoint(x: w * 0.08, y: bodyTop))
        body.addLine(to: CGPoint(x: w * 0.92, y: bodyTop))
        body.addLine(to: CGPoint(x: w * 0.84, y: h - radius))
        body.addQuadCurve(to: CGPoint(x: w * 0.84 - radius, y: h), controlPoint: CGPoint(x: w * 0.84, y: h))
        body.addLine(to: CGPoint(x: w * 0.16 + radius, y: h))
        body.addQuadCurve(to: CGPoint(x: w * 0.16, y: h - radius), controlPoint: CGPoint(x: w * 0.16, y: h))
        body.close()
        context.addPath(body.cgPath)
        context.fillPath()

        // Ribs, cut out of the can.
        context.setBlendMode(.clear)
        context.setLineCap(.round)
        context.setLineWidth(max(0.75, stroke * 0.75))
        let ribTop = bodyTop + (h - bodyTop) * 0.24
        let ribBottom = h - (h - bodyTop) * 0.24
        context.move(to: CGPoint(x: w * 0.38, y: ribTop))
        context.addLine(to: CGPoint(x: w * 0.4, y: ribBottom))
        context.move(to: CGPoint(x: w * 0.62, y: ribTop))
        context.addLine(to: CGPoint(x: w * 0.6, y: ribBottom))
        context.strokePath()
        context.setBlendMode(.normal)
    })

    if let image = image {
        safegramDeletedIconLock.lock()
        safegramDeletedIconCache[key] = image
        safegramDeletedIconLock.unlock()
    }
    return image
}
