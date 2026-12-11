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

    if case .aps = type, let safegramUnregister = safegramUnregisterWebPushTokens(account: account, tokenHex: tokenHex, otherIds: otherIds, primaryUnregister: primaryUnregister) {
        return safegramUnregister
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
            return safegramRegisterApsTokenViaWebPushBridge(account: account, flags: flags, tokenHex: tokenHex, sandbox: sandbox, otherIds: otherIds, primaryRegister: primaryRegister)
        }

        return primaryRegister()
    }
}
