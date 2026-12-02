import Foundation
import Security
import CryptoKit
import LocalAuthentication

public struct SafegramEditedVersion: Codable, Equatable {
    public let text: String
    public let editedAtUnix: Int32
}

public final class SafegramHiddenChatsManager {
    public static let shared = SafegramHiddenChatsManager()

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var unlockedInMemory = false

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isPasscodeConfigured: Bool {
        guard let hash = defaults.string(forKey: "safegram_vault_hash"), !hash.isEmpty else {
            return false
        }
        return true
    }

    public func setupPasscode(_ passcode: String) {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes)
        let saltHex = saltBytes.map { String(format: "%02x", $0) }.joined()
        let digest = Self.computeSaltedHash(passcode: passcode, saltHex: saltHex)
        defaults.set(saltHex, forKey: "safegram_vault_salt")
        defaults.set(digest, forKey: "safegram_vault_hash")
        lock.lock()
        unlockedInMemory = true
        lock.unlock()
    }

    public func verifyPasscode(_ passcode: String) -> Bool {
        guard let saltHex = defaults.string(forKey: "safegram_vault_salt"),
              let expected = defaults.string(forKey: "safegram_vault_hash") else {
            return false
        }
        let actual = Self.computeSaltedHash(passcode: passcode, saltHex: saltHex)
        let ok = (actual == expected)
        if ok {
            lock.lock()
            unlockedInMemory = true
            lock.unlock()
        }
        return ok
    }

    public func authenticateWithBiometrics(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { [weak self] success, _ in
            if success {
                self?.lock.lock()
                self?.unlockedInMemory = true
                self?.lock.unlock()
            }
            DispatchQueue.main.async {
                completion(success)
            }
        }
    }

    public func lockVault() {
        lock.lock()
        unlockedInMemory = false
        lock.unlock()
    }

    public func setPeerHidden(_ peerId: Int64, hidden: Bool) {
        var set = hiddenPeerIds()
        if hidden {
            set.insert(peerId)
        } else {
            set.remove(peerId)
        }
        defaults.set(Array(set), forKey: "safegram_hidden_peers")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramHiddenChatsUpdated, object: nil)
        }
    }

    public func isPeerHidden(_ peerId: Int64) -> Bool {
        return hiddenPeerIds().contains(peerId)
    }

    public func hiddenPeerIds() -> Set<Int64> {
        let arr = (defaults.array(forKey: "safegram_hidden_peers") as? [NSNumber])?.map { $0.int64Value } ?? []
        return Set(arr)
    }

    private static func computeSaltedHash(passcode: String, saltHex: String) -> String {
        let input = Data("safegram_ios_vault:\(saltHex):\(passcode)".utf8)
        return SHA256.hash(data: input).map { String(format: "%02x", $0) }.joined()
    }
}

public final class SafegramHistoryManager {
    public static let shared = SafegramHistoryManager()

    private let lock = NSLock()
    private var deletedKeys: Set<String> = []
    private var editHistoryMap: [String: [SafegramEditedVersion]] = [:]

    public init() {}

    private static func key(peerId: Int64, messageId: Int32) -> String {
        return "\(peerId)_\(messageId)"
    }

    public func markMessageDeletedLocally(peerId: Int64, messageId: Int32) {
        guard SafegramConfig.shared.isAntiDeleteEnabled else { return }
        lock.lock()
        deletedKeys.insert(Self.key(peerId: peerId, messageId: messageId))
        lock.unlock()
    }

    public func isMessagePreservedAfterDelete(peerId: Int64, messageId: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return deletedKeys.contains(Self.key(peerId: peerId, messageId: messageId))
    }

    public func recordOriginalBeforeEdit(peerId: Int64, messageId: Int32, previousText: String, timestamp: Int32) {
        guard SafegramConfig.shared.isEditHistoryEnabled, !previousText.isEmpty else { return }
        let k = Self.key(peerId: peerId, messageId: messageId)
        lock.lock()
        var list = editHistoryMap[k] ?? []
        if list.last?.text != previousText {
            list.append(SafegramEditedVersion(text: previousText, editedAtUnix: timestamp))
            editHistoryMap[k] = list
        }
        lock.unlock()
    }

    public func getEditHistory(peerId: Int64, messageId: Int32) -> [SafegramEditedVersion] {
        lock.lock()
        defer { lock.unlock() }
        return editHistoryMap[Self.key(peerId: peerId, messageId: messageId)] ?? []
    }
}
