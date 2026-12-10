import Foundation
import SwiftSignalKit
import Postbox
internal import TelegramApi
import SafegramCore


public enum NotificationTokenType {
    case aps(encrypt: Bool)
    case voip
}

private func safegramExtractWebPushEndpoint(from subscriptionJson: String) -> String? {
    guard let data = subscriptionJson.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
          let endpoint = obj["endpoint"] as? String,
          !endpoint.isEmpty else {
        return nil
    }
    return endpoint
}

func _internal_unregisterNotificationToken(account: Account, token: Data, type: NotificationTokenType, otherAccountUserIds: [PeerId.Id]) -> Signal<Never, NoError> {
    let mappedType: Int32
    let tokenHex = hexString(token)
    let otherIds = otherAccountUserIds.map({ $0._internalGetInt64Value() })
    switch type {
        case .aps:
            mappedType = 1
        case .voip:
            mappedType = 9
    }
    let primaryUnregister = account.network.request(Api.functions.account.unregisterDevice(tokenType: mappedType, token: tokenHex, otherUids: otherIds))
    |> retryRequest
    |> ignoreValues

    if case .aps = type,
       let webPushJson = SafegramSyncService.shared.cachedWebPushSubscriptionJson(forApnsTokenHex: tokenHex) {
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
    return primaryUnregister
}

func _internal_registerNotificationToken(account: Account, token: Data, type: NotificationTokenType, sandbox: Bool, otherAccountUserIds: [PeerId.Id], excludeMutedChats: Bool) -> Signal<Bool, NoError> {
    return masterNotificationsKey(account: account, ignoreDisabled: false)
    |> mapToSignal { masterKey -> Signal<Bool, NoError> in
        let mappedType: Int32
        var keyData = Data()
        let tokenHex = hexString(token)
        let otherIds = otherAccountUserIds.map({ $0._internalGetInt64Value() })
        switch type {
            case let .aps(encrypt):
                mappedType = 1
                if encrypt {
                    keyData = masterKey.data
                }
            case .voip:
                mappedType = 9
                keyData = masterKey.data
        }
        var flags: Int32 = 0
        if excludeMutedChats {
            flags |= 1 << 0
        }
        let primaryRegister = {
            return account.network.request(Api.functions.account.registerDevice(flags: flags, tokenType: mappedType, token: tokenHex, appSandbox: sandbox ? .boolTrue : .boolFalse, secret: Buffer(data: keyData), otherUids: otherIds))
            |> map { _ -> Bool in
                return true
            }
            |> `catch` { error -> Signal<Bool, NoError> in
                if error.errorDescription == "TOKEN_WAS_INVALIDATED" {
                    return .single(false)
                } else {
                    return .single(true)
                }
            }
        }

        if case .aps = type {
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

        return primaryRegister()
    }
}
