import Foundation
import SwiftSignalKit
import Postbox
internal import TelegramApi
import SafegramCore


public enum NotificationTokenType {
    case aps(encrypt: Bool)
    case voip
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
        let primaryRegister = account.network.request(Api.functions.account.registerDevice(flags: flags, tokenType: mappedType, token: tokenHex, appSandbox: sandbox ? .boolTrue : .boolFalse, secret: Buffer(data: keyData), otherUids: otherIds))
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

        if case .aps = type {
            let tgUid = String(account.peerId.id._internalGetInt64Value())
            let bridgeRegister = Signal<String?, NoError> { subscriber in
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
                    return .single(true)
                }
                return account.network.request(Api.functions.account.registerDevice(
                    flags: flags,
                    tokenType: 10,
                    token: subJson,
                    appSandbox: .boolFalse,
                    secret: Buffer(data: masterKey.data),
                    otherUids: otherIds
                ))
                |> map { _ -> Bool in
                    return true
                }
                |> `catch` { _ -> Signal<Bool, NoError> in
                    return .single(true)
                }
            }

            return combineLatest(primaryRegister, bridgeRegister)
            |> map { primaryOk, _ -> Bool in
                return primaryOk
            }
        }

        return primaryRegister
    }
}
