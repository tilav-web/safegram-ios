import Foundation
import SwiftSignalKit
import Postbox
internal import TelegramApi
import SafegramCore

// Safegram logic called from upstream TelegramCore files outside the state replay. Moved out of those files verbatim
// so an upstream rebase only has to keep the short calls (see ios/SAFEGRAM_HOOKS.md).

// MARK: - State/ManagedSynchronizeConsumeMessageContentsOperations.swift

/// The ids `synchronizeConsumeMessageContents` reports as read, or nil when nothing is sent: Hide Voice Read is on,
/// or Save View-Once keeps every one of them (each holds secret media).
func safegramConsumeMessageIdsToSynchronize(transaction: Transaction, messageIds: [MessageId]) -> [MessageId]? {
    if SafegramConfig.shared.isHideVoiceRead {
        return nil
    }
    let filteredMessageIds: [MessageId]
    if SafegramConfig.shared.isSaveViewOnceEnabled {
        filteredMessageIds = messageIds.filter { msgId in
            guard let msg = transaction.getMessage(msgId) else {
                return true
            }
            return !msg.containsSecretMedia
        }
        if filteredMessageIds.isEmpty {
            return nil
        }
    } else {
        filteredMessageIds = messageIds
    }
    return filteredMessageIds
}

// MARK: - TelegramEngine/AccountData/RegisterNotificationToken.swift

private func safegramExtractWebPushEndpoint(from subscriptionJson: String) -> String? {
    guard let data = subscriptionJson.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
          let endpoint = obj["endpoint"] as? String,
          !endpoint.isEmpty else {
        return nil
    }
    return endpoint
}

/// For an APNs token: also unregisters the Safegram WebPush (token type 10) and SimplePush (type 4) tokens cached for
/// it. nil when no WebPush subscription is cached (the caller then returns `primaryUnregister` alone).
func safegramUnregisterWebPushTokens(account: Account, tokenHex: String, otherIds: [Int64], primaryUnregister: Signal<Never, NoError>) -> Signal<Never, NoError>? {
    guard let webPushJson = SafegramSyncService.shared.cachedWebPushSubscriptionJson(forApnsTokenHex: tokenHex) else {
        return nil
    }
    let webPushUnregister = account.network.request(Api.functions.account.unregisterDevice(tokenType: 10, token: webPushJson, otherUids: otherIds))
    |> `catch` { _ -> Signal<Api.Bool, NoError> in
        return .single(.boolFalse)
    }
    |> ignoreValues
    if let endpoint = safegramExtractWebPushEndpoint(from: webPushJson) {
        let simplePushUnregister = account.network.request(Api.functions.account.unregisterDevice(tokenType: 4, token: endpoint, otherUids: otherIds))
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        |> ignoreValues
        return combineLatest(primaryUnregister, webPushUnregister, simplePushUnregister)
        |> ignoreValues
    }
    return combineLatest(primaryUnregister, webPushUnregister)
    |> ignoreValues
}

/// For an APNs token: registers Safegram's WebPush (token type 10) -> APNs bridge, falling back to SimplePush (type 4),
/// and to `primaryRegister` (Telegram's own APNs registration) when the bridge returns no subscription.
func safegramRegisterApsTokenViaWebPushBridge(account: Account, flags: Int32, tokenHex: String, sandbox: Bool, otherIds: [Int64], primaryRegister: @escaping () -> Signal<Bool, NoError>) -> Signal<Bool, NoError> {
    let tgUid = String(account.peerId.id._internalGetInt64Value())
    // Register Safegram's WebPush (token_type=10) -> APNs bridge WITHOUT racing against
    // token_type=1 (Telegram only keeps one push token per auth_key_id, and third-party
    // my.telegram.org apps cannot upload APNs certs for token_type=1).
    return Signal<String?, NoError> { subscriber in
        SafegramSyncService.shared.registerWebPushBridge(
            apnsTokenHex: tokenHex,
            telegramId: tgUid,
            sandbox: sandbox
        ) { subJson in
            subscriber.putNext(subJson)
            subscriber.putCompletion()
        }
        return EmptyDisposable
    }
    |> mapToSignal { subJson -> Signal<Bool, NoError> in
        guard let subJson = subJson, !subJson.isEmpty else {
            return primaryRegister()
        }
        // WebPush (token_type=10) uses RFC 8291 p256dh/auth keys inside token JSON,
        // so MTProto `secret` MUST be empty (non-empty secret causes rejection on WebPush).
        return account.network.request(Api.functions.account.registerDevice(
            flags: flags,
            tokenType: 10,
            token: subJson,
            appSandbox: .boolFalse,
            secret: Buffer(data: Data()),
            otherUids: otherIds
        ))
        |> map { _ -> Bool in
            Logger.shared.log("SafegramPush", "Registered Telegram WebPush (tokenType=10) successfully")
            return true
        }
        |> `catch` { error -> Signal<Bool, NoError> in
            Logger.shared.log("SafegramPush", "WebPush tokenType=10 failed (\(error.errorDescription ?? "unknown")), falling back to SimplePush (tokenType=4)")
            if let endpoint = safegramExtractWebPushEndpoint(from: subJson) {
                return account.network.request(Api.functions.account.registerDevice(
                    flags: flags,
                    tokenType: 4,
                    token: endpoint,
                    appSandbox: .boolFalse,
                    secret: Buffer(data: Data()),
                    otherUids: otherIds
                ))
                |> map { _ -> Bool in
                    Logger.shared.log("SafegramPush", "Registered Telegram SimplePush (tokenType=4) fallback successfully")
                    return true
                }
                |> `catch` { fallbackErr -> Signal<Bool, NoError> in
                    Logger.shared.log("SafegramPush", "SimplePush tokenType=4 also failed (\(fallbackErr.errorDescription ?? "unknown"))")
                    return .single(true)
                }
            }
            return .single(true)
        }
    }
}

// MARK: - State/ManagedAccountPresence.swift

/// Ghost Mode's Hide Online, as a signal that follows the setting: while it is true the account reports itself
/// offline even in the foreground.
private func safegramHideOnlineSignal() -> Signal<Bool, NoError> {
    return Signal { subscriber in
        subscriber.putNext(SafegramConfig.shared.isHideOnline)
        let observer = NotificationCenter.default.addObserver(forName: .safegramSettingsUpdated, object: nil, queue: nil, using: { _ in
            subscriber.putNext(SafegramConfig.shared.isHideOnline)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    |> distinctUntilChanged
}

/// The presence the account reports: `shouldKeepOnlinePresence`, forced offline while Ghost Mode hides online.
func safegramFilteredOnlinePresence(_ shouldKeepOnlinePresence: Signal<Bool, NoError>) -> Signal<Bool, NoError> {
    return combineLatest(shouldKeepOnlinePresence, safegramHideOnlineSignal())
    |> map { keepOnline, hideOnline -> Bool in
        return keepOnline && !hideOnline
    }
}
