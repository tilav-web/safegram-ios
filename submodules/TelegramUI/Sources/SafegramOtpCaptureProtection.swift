import Foundation
import TelegramCore
import SafegramCore

/// Safegram: capture-protects the Telegram service chat (777000), which delivers login codes.
///
/// Reuses upstream's secret-chat / protected-content mechanism instead of a custom one:
/// `ChatControllerNode` hands the result to `HistoryNodeContainer.isSecret`, which calls
/// `setLayerDisableScreenshots` on the message list (and the pinned/title accessory panel).
/// iOS then renders that layer blank in screenshots, screen recordings and AirPlay mirroring,
/// while it stays visible on the device. Upstream already invalidates login codes visible in
/// 777000 when a screenshot or recording is detected (`ChatController.setupScreenCaptureDetectionIfNeeded`).
func safegramShouldCaptureProtectChat(peerId: EnginePeer.Id?) -> Bool {
    guard let peerId = peerId, peerId.isTelegramNotifications else {
        return false
    }
    return SafegramConfig.shared.isOtpProtectionEnabled
}
