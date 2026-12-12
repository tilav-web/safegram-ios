import Foundation
import Security
import CommonCrypto
import LocalAuthentication

public struct SafegramEditedVersion: Codable, Equatable {
    public let text: String
    public let editedAtUnix: Int32

    public init(text: String, editedAtUnix: Int32) {
        self.text = text
        self.editedAtUnix = editedAtUnix
    }
}

public enum SafegramVaultState: Int, Equatable {
    case locked = 0
    case unlockedReal = 1
    case unlockedDecoy = 2
}

public enum SafegramHiddenNotificationMode: Int, Equatable {
    case silent = 0
    case disguised = 1
    case hiddenPreview = 2
}

public final class SafegramHiddenChatsManager {
    public static let shared = SafegramHiddenChatsManager()

    private static let pbkdf2Iterations: UInt32 = 65_536
    private static let maxFailedAttempts = 5
    private static let lockoutSeconds: TimeInterval = 30.0

    /// Where one passcode's salt/hash live: Keychain accounts plus the legacy UserDefaults keys
    /// that older builds also wrote to. Legacy keys are only read (for one-time migration) and removed.
    private struct CredentialSlot {
        let saltAccount: String
        let hashAccount: String
        let legacySaltKey: String
        let legacyHashKey: String
    }

    private static let realSlot = CredentialSlot(
        saltAccount: "real_salt",
        hashAccount: "real_hash",
        legacySaltKey: "safegram_vault_salt",
        legacyHashKey: "safegram_vault_hash"
    )
    private static let decoySlot = CredentialSlot(
        saltAccount: "decoy_salt",
        hashAccount: "decoy_hash",
        legacySaltKey: "safegram_decoy_salt",
        legacyHashKey: "safegram_decoy_hash"
    )

    private let defaults: UserDefaults
    private let keychainService: String
    private let useKeychain: Bool
    private let lock = NSLock()
    /// Secret store used only when Keychain is disabled (host unit tests / non-iOS). Never persisted.
    private let memorySecretsLock = NSLock()
    private var memorySecrets: [String: String] = [:]
    private var currentState: SafegramVaultState = .locked
    private var failedAttempts: Int = 0
    private var lockoutUntil: Date?

    #if os(iOS)
    private static let defaultUseKeychain = true
    #else
    private static let defaultUseKeychain = false
    #endif

    public init(
        defaults: UserDefaults? = nil,
        keychainService: String = "org.safegram.tilav.vault",
        useKeychain: Bool? = nil
    ) {
        if let defaults = defaults {
            self.defaults = defaults
        } else if let group = UserDefaults(suiteName: SafegramConfig.appGroupSuiteName) {
            self.defaults = group
        } else {
            self.defaults = .standard
        }
        self.keychainService = keychainService
        self.useKeychain = useKeychain ?? Self.defaultUseKeychain
    }

    public var vaultState: SafegramVaultState {
        lock.lock()
        defer { lock.unlock() }
        return currentState
    }

    public var isUnlocked: Bool {
        return vaultState != .locked
    }

    public var isDecoyModeActive: Bool {
        return vaultState == .unlockedDecoy
    }

    public var isPasscodeConfigured: Bool {
        return loadCredentials(Self.realSlot) != nil
    }

    public var isDecoyPasscodeConfigured: Bool {
        return loadCredentials(Self.decoySlot) != nil
    }

    public var notificationMode: SafegramHiddenNotificationMode {
        get { SafegramHiddenNotificationMode(rawValue: defaults.integer(forKey: "safegram_vault_notify_mode")) ?? .silent }
        set { defaults.set(newValue.rawValue, forKey: "safegram_vault_notify_mode") }
    }

    public var disguisedNotificationTitle: String {
        get { defaults.string(forKey: "safegram_vault_disguised_title") ?? "Safegram" }
        set { defaults.set(newValue, forKey: "safegram_vault_disguised_title") }
    }

    public var disguisedNotificationBody: String {
        get { defaults.string(forKey: "safegram_vault_disguised_body") ?? "Sinxronizatsiya yakunlandi" }
        set { defaults.set(newValue, forKey: "safegram_vault_disguised_body") }
    }

    public var isAutoLockOnBackgroundEnabled: Bool {
        get { defaults.object(forKey: "safegram_vault_autolock") == nil ? true : defaults.bool(forKey: "safegram_vault_autolock") }
        set { defaults.set(newValue, forKey: "safegram_vault_autolock") }
    }

    public func remainingLockoutSeconds(now: Date = Date()) -> TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        guard let until = lockoutUntil, until > now else { return 0 }
        return until.timeIntervalSince(now)
    }

    /// Stores a new real passcode in the Keychain only. Returns false (and keeps the previous
    /// passcode untouched) if secure storage fails; secrets are never written to UserDefaults.
    @discardableResult
    public func setupPasscode(_ passcode: String) -> Bool {
        let saltHex = Self.generateSaltHex()
        let digest = Self.computePbkdf2Hash(passcode: passcode, saltHex: saltHex)
        guard !digest.isEmpty, storeCredentials(salt: saltHex, hash: digest, slot: Self.realSlot) else {
            return false
        }
        removeLegacyCredentials(Self.realSlot)
        lock.lock()
        currentState = .unlockedReal
        failedAttempts = 0
        lockoutUntil = nil
        lock.unlock()
        return true
    }

    public func setupDecoyPasscode(_ passcode: String) -> Bool {
        // Decoy passcode must not equal the real passcode
        if verifyPasscodeInternal(passcode, slot: Self.realSlot) {
            return false
        }
        let saltHex = Self.generateSaltHex()
        let digest = Self.computePbkdf2Hash(passcode: passcode, saltHex: saltHex)
        guard !digest.isEmpty, storeCredentials(salt: saltHex, hash: digest, slot: Self.decoySlot) else {
            return false
        }
        removeLegacyCredentials(Self.decoySlot)
        return true
    }

    public func clearDecoyPasscode() {
        deleteSecret(account: Self.decoySlot.saltAccount)
        deleteSecret(account: Self.decoySlot.hashAccount)
        removeLegacyCredentials(Self.decoySlot)
    }

    @discardableResult
    public func verifyPasscode(_ passcode: String, now: Date = Date()) -> Bool {
        return evaluatePasscode(passcode, now: now) != .locked
    }

    public func evaluatePasscode(_ passcode: String, now: Date = Date()) -> SafegramVaultState {
        lock.lock()
        if let until = lockoutUntil, until > now {
            lock.unlock()
            return .locked
        }
        lock.unlock()

        if verifyPasscodeInternal(passcode, slot: Self.realSlot) {
            lock.lock()
            currentState = .unlockedReal
            failedAttempts = 0
            lockoutUntil = nil
            lock.unlock()
            return .unlockedReal
        }

        if verifyPasscodeInternal(passcode, slot: Self.decoySlot) {
            lock.lock()
            currentState = .unlockedDecoy
            failedAttempts = 0
            lockoutUntil = nil
            lock.unlock()
            return .unlockedDecoy
        }

        lock.lock()
        failedAttempts += 1
        if failedAttempts >= Self.maxFailedAttempts {
            lockoutUntil = now.addingTimeInterval(Self.lockoutSeconds)
            failedAttempts = 0
        }
        lock.unlock()
        return .locked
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
                self?.currentState = .unlockedReal
                self?.failedAttempts = 0
                self?.lockoutUntil = nil
                self?.lock.unlock()
            }
            DispatchQueue.main.async {
                completion(success)
            }
        }
    }

    public func lockVault() {
        lock.lock()
        currentState = .locked
        lock.unlock()
    }

    public func canHidePeer(peerRawId: Int64, selfRawId: Int64?) -> Bool {
        if peerRawId == SafegramConfig.safegramServicePeerId || peerRawId == SafegramLinkSecurity.telegramServicePeerId {
            return false
        }
        if let selfRawId = selfRawId, peerRawId == selfRawId {
            return false
        }
        return true
    }

    public func setPeerHidden(_ peerIdInt64: Int64, hidden: Bool) {
        var set = hiddenPeerIds()
        if hidden {
            set.insert(peerIdInt64)
        } else {
            set.remove(peerIdInt64)
        }
        defaults.set(Array(set), forKey: "safegram_hidden_peers")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramHiddenChatsUpdated, object: nil)
        }
    }

    public func unhideAllPeers() {
        defaults.set([Int64](), forKey: "safegram_hidden_peers")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramHiddenChatsUpdated, object: nil)
        }
    }

    public func isPeerHidden(_ peerIdInt64: Int64) -> Bool {
        return hiddenPeerIds().contains(peerIdInt64)
    }

    public func hiddenPeerIds() -> Set<Int64> {
        let arr = (defaults.array(forKey: "safegram_hidden_peers") as? [NSNumber])?.map { $0.int64Value } ?? []
        return Set(arr)
    }

    private func verifyPasscodeInternal(_ passcode: String, slot: CredentialSlot) -> Bool {
        guard let credentials = loadCredentials(slot) else {
            return false
        }
        let actual = Self.computePbkdf2Hash(passcode: passcode, saltHex: credentials.salt)
        return Self.constantTimeEquals(actual, credentials.hash)
    }

    /// Reads a passcode's salt/hash from secure storage. Older builds also mirrored them into
    /// UserDefaults; those copies are migrated once into the Keychain and then deleted. If the
    /// Keychain write fails, the legacy copy keeps being read (so the user is not locked out) but
    /// is never rewritten.
    private func loadCredentials(_ slot: CredentialSlot) -> (salt: String, hash: String)? {
        if let salt = loadSecret(account: slot.saltAccount), let hash = loadSecret(account: slot.hashAccount), !salt.isEmpty, !hash.isEmpty {
            // Secure storage is authoritative; drop stale plaintext-store copies left by older builds.
            removeLegacyCredentials(slot)
            return (salt, hash)
        }
        guard let legacySalt = defaults.string(forKey: slot.legacySaltKey),
              let legacyHash = defaults.string(forKey: slot.legacyHashKey),
              !legacySalt.isEmpty, !legacyHash.isEmpty else {
            return nil
        }
        if storeCredentials(salt: legacySalt, hash: legacyHash, slot: slot) {
            removeLegacyCredentials(slot)
        }
        return (legacySalt, legacyHash)
    }

    /// Writes salt and hash to secure storage. A failed write leaves its item untouched (see
    /// `saveSecret`), so only a salt that was written before a failed hash write is rolled back:
    /// the slot never ends up with a salt/hash pair from different passcodes.
    private func storeCredentials(salt: String, hash: String, slot: CredentialSlot) -> Bool {
        let previousSalt = loadSecret(account: slot.saltAccount)
        guard saveSecret(salt, account: slot.saltAccount) else {
            return false
        }
        if saveSecret(hash, account: slot.hashAccount) {
            return true
        }
        restoreSecret(previousSalt, account: slot.saltAccount)
        return false
    }

    private func restoreSecret(_ value: String?, account: String) {
        if let value = value {
            _ = saveSecret(value, account: account)
        } else {
            deleteSecret(account: account)
        }
    }

    private func removeLegacyCredentials(_ slot: CredentialSlot) {
        if defaults.object(forKey: slot.legacySaltKey) != nil {
            defaults.removeObject(forKey: slot.legacySaltKey)
        }
        if defaults.object(forKey: slot.legacyHashKey) != nil {
            defaults.removeObject(forKey: slot.legacyHashKey)
        }
    }

    private static func generateSaltHex() -> String {
        let saltCount = 16
        var saltBytes = [UInt8](repeating: 0, count: saltCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, saltCount, &saltBytes)
        return saltBytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func computePbkdf2Hash(passcode: String, saltHex: String) -> String {
        let passwordData = Data("safegram_ios_vault:\(passcode)".utf8)
        let saltData = Data(saltHex.utf8)
        let derivedCount = 32
        var derived = [UInt8](repeating: 0, count: derivedCount)
        let status = derived.withUnsafeMutableBytes { derivedPtr in
            saltData.withUnsafeBytes { saltPtr in
                passwordData.withUnsafeBytes { passPtr in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passPtr.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltPtr.bindMemory(to: UInt8.self).baseAddress,
                        saltData.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        pbkdf2Iterations,
                        derivedPtr.bindMemory(to: UInt8.self).baseAddress,
                        derivedCount
                    )
                }
            }
        }
        if status != kCCSuccess {
            return ""
        }
        return derived.map { String(format: "%02x", $0) }.joined()
    }

    private static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let aBytes = Array(a.utf8)
        let bBytes = Array(b.utf8)
        guard aBytes.count == bBytes.count, !aBytes.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0 ..< aBytes.count {
            diff |= aBytes[i] ^ bBytes[i]
        }
        return diff == 0
    }

    /// Returns true only if the value is durably stored. Updates in place (never delete-then-add),
    /// so a failed write cannot destroy the existing secret.
    private func saveSecret(_ value: String, account: String) -> Bool {
        guard useKeychain else {
            memorySecretsLock.lock()
            memorySecrets[account] = value
            memorySecretsLock.unlock()
            return true
        }
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        guard updateStatus == errSecItemNotFound else {
            return false
        }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    private func loadSecret(account: String) -> String? {
        guard useKeychain else {
            memorySecretsLock.lock()
            defer { memorySecretsLock.unlock() }
            return memorySecrets[account]
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteSecret(account: String) {
        guard useKeychain else {
            memorySecretsLock.lock()
            memorySecrets[account] = nil
            memorySecretsLock.unlock()
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// A message kept by Anti-Delete, as recorded for one account.
public struct SafegramPreservedMessageRef: Equatable, Hashable {
    public let peerId: Int64
    public let messageId: Int32

    public init(peerId: Int64, messageId: Int32) {
        self.peerId = peerId
        self.messageId = messageId
    }
}

/// Local bookkeeping of Anti-Delete and Edit History. Nothing here leaves the device.
///
/// Keys carry the account (`a<accountPeerId>_<peerId>_<messageId>`): a private chat's message ids are per account, so
/// two accounts on one device can have the same peer/message pair. Builds before 2026-12-11 wrote keys without the
/// account (`<peerId>_<messageId>`); those are still read (a preserved marker or an edit history under a legacy key
/// keeps showing) but never written.
public final class SafegramHistoryManager {
    public static let shared = SafegramHistoryManager()

    /// Preserved-after-delete keys, oldest first. Older builds wrote the same key from a `Set` (no order); such a list
    /// is read as it is.
    private static let deletedKeysDefaultsKey = "safegram_history_deleted_keys"
    /// Messages the user deleted on this device: key -> expiry (seconds since 1970).
    private static let userDeletedDefaultsKey = "safegram_history_user_deleted_v2"
    private static let editHistoryDefaultsKey = "safegram_history_edits_json"
    /// Edit history keys, least recently edited first (the eviction order).
    private static let editHistoryOrderDefaultsKey = "safegram_history_edits_order"
    /// Moved by every write. The notification service extension replays updates (and applies `MESSAGE_DELETED`
    /// pushes) in its own process with its own copy of this manager: a process that sees the number moved reads the
    /// store again, so it neither misses the other's markers nor writes its stale copy over them.
    private static let generationDefaultsKey = "safegram_history_generation"

    static let maxRevisionsPerMessage = 15
    static let maxPreservedDeletedMessages = 5000
    static let maxEditedMessages = 2000
    static let maxUserDeletedEntries = 5000
    /// How long a deletion made by the user on this device is remembered: long enough for the server's echo of the
    /// deletion to arrive (also after a restart), short enough that a message id is never kept as "user deleted".
    static let userDeletedTtl: TimeInterval = 10.0 * 60.0

    private let defaults: UserDefaults
    private let currentTime: () -> TimeInterval
    private let lock = NSLock()
    private var deletedKeyOrder: [String] = []
    private var deletedKeys: Set<String> = []
    private var userDeletedExpiry: [String: TimeInterval] = [:]
    private var editHistoryMap: [String: [SafegramEditedVersion]] = [:]
    private var editKeyOrder: [String] = []
    private var loadedGeneration: Int = 0

    public init(defaults: UserDefaults? = nil, currentTime: (() -> TimeInterval)? = nil) {
        if let defaults = defaults {
            self.defaults = defaults
        } else if let group = UserDefaults(suiteName: SafegramConfig.appGroupSuiteName) {
            self.defaults = group
        } else {
            self.defaults = .standard
        }
        self.currentTime = currentTime ?? { Date().timeIntervalSince1970 }
        loadedGeneration = self.defaults.integer(forKey: Self.generationDefaultsKey)
        loadPersisted()
    }

    /// Reads the store again when another process wrote since this one last read or wrote it. Every write here is
    /// persisted at once, so the copy in memory holds nothing the store lacks. Called with `lock` held.
    private func syncFromStoreLocked() {
        let generation = defaults.integer(forKey: Self.generationDefaultsKey)
        if generation == loadedGeneration {
            return
        }
        loadedGeneration = generation
        deletedKeyOrder = []
        deletedKeys = []
        userDeletedExpiry = [:]
        editHistoryMap = [:]
        editKeyOrder = []
        loadPersisted()
    }

    /// Called with `lock` held, after a write (which was preceded by `syncFromStoreLocked`).
    private func bumpGenerationLocked() {
        loadedGeneration = loadedGeneration &+ 1
        defaults.set(loadedGeneration, forKey: Self.generationDefaultsKey)
    }

    private func loadPersisted() {
        if let arr = defaults.stringArray(forKey: Self.deletedKeysDefaultsKey) {
            var seen = Set<String>()
            var ordered: [String] = []
            for key in arr where !seen.contains(key) {
                seen.insert(key)
                ordered.append(key)
            }
            if ordered.count > Self.maxPreservedDeletedMessages {
                ordered = Array(ordered.suffix(Self.maxPreservedDeletedMessages))
                seen = Set(ordered)
            }
            deletedKeyOrder = ordered
            deletedKeys = seen
        }
        if let stored = defaults.dictionary(forKey: Self.userDeletedDefaultsKey) {
            let now = currentTime()
            for (key, value) in stored {
                if let number = value as? NSNumber, number.doubleValue > now {
                    userDeletedExpiry[key] = number.doubleValue
                }
            }
        }
        if let data = defaults.data(forKey: Self.editHistoryDefaultsKey),
           let decoded = try? JSONDecoder().decode([String: [SafegramEditedVersion]].self, from: data) {
            editHistoryMap = decoded
        }
        // The stored order lists only keys that have a history; keys without a place (written by older builds, which
        // kept no order) go first, oldest revision first.
        var order: [String] = []
        var ordered = Set<String>()
        for key in defaults.stringArray(forKey: Self.editHistoryOrderDefaultsKey) ?? [] where editHistoryMap[key] != nil && !ordered.contains(key) {
            ordered.insert(key)
            order.append(key)
        }
        let unordered = editHistoryMap.keys.filter { !ordered.contains($0) }.sorted { lhs, rhs in
            let lhsTime = editHistoryMap[lhs]?.last?.editedAtUnix ?? 0
            let rhsTime = editHistoryMap[rhs]?.last?.editedAtUnix ?? 0
            if lhsTime != rhsTime {
                return lhsTime < rhsTime
            }
            return lhs < rhs
        }
        editKeyOrder = unordered + order
        if editKeyOrder.count > Self.maxEditedMessages {
            let overflow = editKeyOrder.count - Self.maxEditedMessages
            for key in editKeyOrder.prefix(overflow) {
                editHistoryMap[key] = nil
            }
            editKeyOrder.removeFirst(overflow)
        }
    }

    static func legacyKey(peerId: Int64, messageId: Int32) -> String {
        return "\(peerId)_\(messageId)"
    }

    static func key(accountId: Int64?, peerId: Int64, messageId: Int32) -> String {
        guard let accountId = accountId else {
            return legacyKey(peerId: peerId, messageId: messageId)
        }
        return "a\(accountId)_\(peerId)_\(messageId)"
    }

    private static func accountKeyPrefix(_ accountId: Int64) -> String {
        return "a\(accountId)_"
    }

    // MARK: - Deletions made by the user on this device

    private func pruneExpiredUserDeletedLocked(now: TimeInterval) -> Bool {
        let before = userDeletedExpiry.count
        userDeletedExpiry = userDeletedExpiry.filter { $0.value > now }
        return userDeletedExpiry.count != before
    }

    private func persistUserDeletedLocked() {
        defaults.set(userDeletedExpiry.mapValues { NSNumber(value: $0) }, forKey: Self.userDeletedDefaultsKey)
        bumpGenerationLocked()
    }

    public func markUserDeleted(accountId: Int64? = nil, peerId: Int64, messageId: Int32) {
        let now = currentTime()
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        _ = pruneExpiredUserDeletedLocked(now: now)
        userDeletedExpiry[Self.key(accountId: accountId, peerId: peerId, messageId: messageId)] = now + Self.userDeletedTtl
        if userDeletedExpiry.count > Self.maxUserDeletedEntries {
            let overflow = userDeletedExpiry.count - Self.maxUserDeletedEntries
            for (key, _) in userDeletedExpiry.sorted(by: { $0.value < $1.value }).prefix(overflow) {
                userDeletedExpiry[key] = nil
            }
        }
        persistUserDeletedLocked()
    }

    public func isUserDeleted(accountId: Int64? = nil, peerId: Int64, messageId: Int32) -> Bool {
        let now = currentTime()
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        guard let expiry = userDeletedExpiry[Self.key(accountId: accountId, peerId: peerId, messageId: messageId)] else {
            return false
        }
        return expiry > now
    }

    public func removeUserDeleted(accountId: Int64? = nil, peerId: Int64, messageId: Int32) {
        let now = currentTime()
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        let removed = userDeletedExpiry.removeValue(forKey: Self.key(accountId: accountId, peerId: peerId, messageId: messageId)) != nil
        let pruned = pruneExpiredUserDeletedLocked(now: now)
        if removed || pruned {
            persistUserDeletedLocked()
        }
    }

    // MARK: - Anti-Delete markers

    public func markMessageDeletedLocally(accountId: Int64? = nil, peerId: Int64, messageId: Int32) {
        guard SafegramConfig.shared.isAntiDeleteEnabled else { return }
        let key = Self.key(accountId: accountId, peerId: peerId, messageId: messageId)
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        if deletedKeys.contains(key) {
            return
        }
        deletedKeys.insert(key)
        deletedKeyOrder.append(key)
        if deletedKeyOrder.count > Self.maxPreservedDeletedMessages {
            let overflow = deletedKeyOrder.count - Self.maxPreservedDeletedMessages
            for evicted in deletedKeyOrder.prefix(overflow) {
                deletedKeys.remove(evicted)
            }
            deletedKeyOrder.removeFirst(overflow)
        }
        defaults.set(deletedKeyOrder, forKey: Self.deletedKeysDefaultsKey)
        bumpGenerationLocked()
    }

    /// Whether the message was deleted by someone else and kept by Anti-Delete (also under a legacy key without the
    /// account). Cheap: called for every message bubble's time label.
    public func isMessagePreservedAfterDelete(accountId: Int64? = nil, peerId: Int64, messageId: Int32) -> Bool {
        let key = Self.key(accountId: accountId, peerId: peerId, messageId: messageId)
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        if deletedKeys.isEmpty {
            return false
        }
        if deletedKeys.contains(key) {
            return true
        }
        return accountId != nil && deletedKeys.contains(Self.legacyKey(peerId: peerId, messageId: messageId))
    }

    /// The number of kept messages recorded (all accounts, legacy keys included).
    public var preservedDeletedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        return deletedKeyOrder.count
    }

    /// The kept messages recorded for one account. Legacy keys (no account) are not listed: they cannot be attributed
    /// to an account safely.
    public func preservedDeletedMessages(accountId: Int64) -> [SafegramPreservedMessageRef] {
        let prefix = Self.accountKeyPrefix(accountId)
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        var result: [SafegramPreservedMessageRef] = []
        for key in deletedKeyOrder where key.hasPrefix(prefix) {
            let parts = key.dropFirst(prefix.count).split(separator: "_")
            if parts.count == 2, let peerId = Int64(parts[0]), let messageId = Int32(parts[1]) {
                result.append(SafegramPreservedMessageRef(peerId: peerId, messageId: messageId))
            }
        }
        return result
    }

    /// Forgets the given kept messages of one account (their markers go away; the messages stay unless deleted
    /// separately).
    public func removePreservedDeletedMarkers(accountId: Int64, messages: [SafegramPreservedMessageRef]) {
        if messages.isEmpty {
            return
        }
        let keys = Set(messages.map { Self.key(accountId: accountId, peerId: $0.peerId, messageId: $0.messageId) })
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        deletedKeyOrder.removeAll { keys.contains($0) }
        deletedKeys.subtract(keys)
        defaults.set(deletedKeyOrder, forKey: Self.deletedKeysDefaultsKey)
        bumpGenerationLocked()
    }

    /// Forgets every kept message (all accounts, legacy keys included). The messages themselves stay in the chats,
    /// without the marker.
    public func clearPreservedDeletedMarkers() {
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        deletedKeyOrder.removeAll()
        deletedKeys.removeAll()
        defaults.set(deletedKeyOrder, forKey: Self.deletedKeysDefaultsKey)
        bumpGenerationLocked()
    }

    // MARK: - Edit history

    private func persistEditHistoryLocked() {
        if let encoded = try? JSONEncoder().encode(editHistoryMap) {
            defaults.set(encoded, forKey: Self.editHistoryDefaultsKey)
        }
        defaults.set(editKeyOrder, forKey: Self.editHistoryOrderDefaultsKey)
        bumpGenerationLocked()
    }

    public func recordOriginalBeforeEdit(accountId: Int64? = nil, peerId: Int64, messageId: Int32, previousText: String, timestamp: Int32) {
        guard SafegramConfig.shared.isEditHistoryEnabled, !previousText.isEmpty else { return }
        let key = Self.key(accountId: accountId, peerId: peerId, messageId: messageId)
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        var list = editHistoryMap[key] ?? []
        if list.last?.text == previousText {
            return
        }
        list.append(SafegramEditedVersion(text: previousText, editedAtUnix: timestamp))
        if list.count > Self.maxRevisionsPerMessage {
            list = Array(list.suffix(Self.maxRevisionsPerMessage))
        }
        editHistoryMap[key] = list
        if let index = editKeyOrder.firstIndex(of: key) {
            editKeyOrder.remove(at: index)
        }
        editKeyOrder.append(key)
        if editKeyOrder.count > Self.maxEditedMessages {
            let overflow = editKeyOrder.count - Self.maxEditedMessages
            for evicted in editKeyOrder.prefix(overflow) {
                editHistoryMap[evicted] = nil
            }
            editKeyOrder.removeFirst(overflow)
        }
        persistEditHistoryLocked()
    }

    /// The message's earlier texts, oldest first: a history kept under a legacy key (no account) comes before the
    /// account's own.
    public func getEditHistory(accountId: Int64? = nil, peerId: Int64, messageId: Int32) -> [SafegramEditedVersion] {
        let key = Self.key(accountId: accountId, peerId: peerId, messageId: messageId)
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        let current = editHistoryMap[key] ?? []
        guard accountId != nil, let legacy = editHistoryMap[Self.legacyKey(peerId: peerId, messageId: messageId)], !legacy.isEmpty else {
            return current
        }
        var merged = legacy
        for version in current where merged.last != version {
            merged.append(version)
        }
        if merged.count > Self.maxRevisionsPerMessage {
            merged = Array(merged.suffix(Self.maxRevisionsPerMessage))
        }
        return merged
    }

    /// The number of messages with an edit history (all accounts).
    public var editedMessagesCount: Int {
        lock.lock()
        defer { lock.unlock() }
        syncFromStoreLocked()
        return editHistoryMap.count
    }
}
