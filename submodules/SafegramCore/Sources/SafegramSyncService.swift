import Foundation
import Security

public struct SafegramServiceProfile: Codable, Equatable {
    public let id: String?
    public let name: String
    public let phone: String?
    public let serviceStatusText: String?
    public let avatarUrl: String?
    public let bio: String?
    public let verified: Bool?

    public init(
        id: String? = nil,
        name: String,
        phone: String? = nil,
        serviceStatusText: String? = nil,
        avatarUrl: String? = nil,
        bio: String? = nil,
        verified: Bool? = true
    ) {
        self.id = id
        self.name = name
        self.phone = phone
        self.serviceStatusText = serviceStatusText
        self.avatarUrl = avatarUrl
        self.bio = bio
        self.verified = verified
    }
}

public struct SafegramRulesResponse: Codable, Equatable {
    public let modified: Bool
    public let version: String?
    public let rules: [SafegramThreatRule]
}

public struct SafegramBroadcastItem: Codable, Equatable {
    public let id: String
    public let title: String
    public let message: String
    public let mediaUrl: String?
    public let actionUrl: String?
    public let actionText: String?
    public let buttonsJson: String?
    public let deliveryMode: String?
    public let targetLanguage: String?
    public let targetMinVersion: String?
    public let isEmergency: Bool?
    public let sentAt: String?
}

public struct SafegramBroadcastsResponse: Codable, Equatable {
    public let items: [SafegramBroadcastItem]
    public let total: Int?
}

public struct SafegramDirectMessage: Codable, Equatable {
    public let id: String
    public let telegramId: String?
    public let title: String?
    public let message: String
    public let mediaUrl: String?
    public let buttonsJson: String?
    public let deliveryMode: String?
    public let isEmergency: Bool?
    public let createdAt: String?
}

public struct SafegramRemoteBankConfig: Codable, Equatable {
    public let id: String?
    public let name: String
    public let packageName: String?
    public let scheme: String
    public let iosScheme: String?
    public let iosUrlTemplate: String?
    public let iconUrl: String?
    public let order: Int?
    public let enabled: Bool?

    public func toIosBankApp() -> SafegramBankApp? {
        if enabled == false {
            return nil
        }
        let template = (iosUrlTemplate?.isEmpty == false ? iosUrlTemplate! : scheme)
        let checkScheme: String
        if let iosScheme = iosScheme, !iosScheme.isEmpty {
            checkScheme = iosScheme.contains("://") ? iosScheme : "\(iosScheme)://"
        } else if let schemePrefix = template.components(separatedBy: "://").first,
                  !schemePrefix.isEmpty,
                  schemePrefix != "http",
                  schemePrefix != "https" {
            checkScheme = "\(schemePrefix)://"
        } else {
            return nil
        }
        return SafegramBankApp(
            name: name,
            urlSchemeCheck: checkScheme,
            p2pUrlTemplate: template,
            order: order ?? 99
        )
    }
}

private final class SafegramDeviceAuth {
    static let shared = SafegramDeviceAuth()

    private static let keychainService = "org.safegram.device-auth"
    private static let idAccount = "deviceId"
    private static let secretAccount = "deviceSecret"

    private let lock = NSLock()
    private var cached: (id: String, secret: String)?

    func credentials() -> (id: String, secret: String) {
        lock.lock()
        defer { lock.unlock() }
        if let existing = cached {
            return existing
        }
        var deviceId = SafegramDeviceAuth.loadSecret(account: SafegramDeviceAuth.idAccount)
        var deviceSecret = SafegramDeviceAuth.loadSecret(account: SafegramDeviceAuth.secretAccount)
        if deviceId == nil || deviceSecret == nil || deviceId?.isEmpty == true || deviceSecret?.isEmpty == true {
            let newId = UUID().uuidString
            let newSecret = SafegramDeviceAuth.generateSecret()
            SafegramDeviceAuth.saveSecret(newId, account: SafegramDeviceAuth.idAccount)
            SafegramDeviceAuth.saveSecret(newSecret, account: SafegramDeviceAuth.secretAccount)
            deviceId = newId
            deviceSecret = newSecret
        }
        let result = (id: deviceId ?? "", secret: deviceSecret ?? "")
        cached = result
        return result
    }

    private static func generateSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for i in 0 ..< bytes.count {
                bytes[i] = UInt8.random(in: 0 ... 255)
            }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func saveSecret(_ value: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = Data(value.utf8)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private static func loadSecret(account: String) -> String? {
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
}

public final class SafegramSyncService {
    public static let shared = SafegramSyncService()

    public static let defaultBaseUrl = "https://api.safegram.uz"

    public static var defaultAppVersion: String {
        let info = Bundle.main.infoDictionary
        if let short = info?["CFBundleShortVersionString"] as? String, !short.isEmpty {
            if let build = info?["CFBundleVersion"] as? String, !build.isEmpty {
                return "\(short) (\(build))"
            }
            return short
        }
        return "13.5 (Safegram iOS)"
    }

    /// `stored` with `ids` appended (each at most once), keeping only the newest `limit`: the oldest ids are forgotten
    /// first, so a message seen a moment ago is never the one dropped (a Set's order was arbitrary).
    static func appendingRecentIds(_ ids: [String], to stored: [String], limit: Int = 500) -> [String] {
        var result = stored
        var present = Set(stored)
        for id in ids where !present.contains(id) {
            result.append(id)
            present.insert(id)
        }
        if result.count > limit {
            result.removeFirst(result.count - limit)
        }
        return result
    }

    private enum CacheKey {
        static let rulesVersion = "safegram_sync_rules_version"
        static let cachedRules = "safegram_sync_rules_json"
        static let cachedStories = "safegram_sync_stories_json"
        static let cachedProfile = "safegram_sync_profile_json"
        static let cachedBankApps = "safegram_sync_bank_apps_json"
        static let lastBankSync = "safegram_sync_bank_last_ts"
        static let processedMsgIds = "safegram_sync_processed_msg_ids"
        static let seenBroadcastIds = "safegram_sync_seen_broadcast_ids"
        static let webPushSubscriptionMap = "safegram_webpush_sub_map"
    }

    private let baseUrl: String
    private let session: URLSession
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var cachedStories: [SafegramStoryItem] = []
    private var cachedProfile: SafegramServiceProfile?
    private var pendingServiceMessages: [SafegramDirectMessage] = []
    private var timer: DispatchSourceTimer?

    public init(
        baseUrl: String = SafegramSyncService.defaultBaseUrl,
        session: URLSession = .shared,
        defaults: UserDefaults? = nil
    ) {
        self.baseUrl = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
        self.session = session
        if let defaults = defaults {
            self.defaults = defaults
        } else if let group = UserDefaults(suiteName: SafegramConfig.appGroupSuiteName) {
            self.defaults = group
        } else {
            self.defaults = .standard
        }
        loadCachedState()
    }

    private func applyDeviceAuth(_ request: inout URLRequest) {
        let creds = SafegramDeviceAuth.shared.credentials()
        request.setValue(creds.id, forHTTPHeaderField: "X-Safegram-Device-Id")
        request.setValue(creds.secret, forHTTPHeaderField: "X-Safegram-Device-Secret")
    }

    /// Adds the per-install device-auth headers to `request`. Exposed so other Safegram helpers in
    /// this module (e.g. the review-login flow) can authenticate without re-reading the keychain.
    public func applyDeviceAuthHeaders(to request: inout URLRequest) {
        applyDeviceAuth(&request)
    }

    /// Backoff before the 2nd and 3rd attempt of a retryable request (3 attempts in total).
    private static let retryDelays: [TimeInterval] = [2.0, 8.0]

    /// Performs `request` and calls `completion` exactly once: with the response body (empty `Data`
    /// if none) on a 2xx response, or nil on failure. A non-2xx status is a failure. With
    /// `retryable`, transport errors, 5xx and 429 are retried with backoff; other 4xx (e.g. 401)
    /// are never retried. Only pass `retryable` for requests that are safe to repeat.
    private func performRequest(
        _ request: URLRequest,
        retryable: Bool,
        attempt: Int = 0,
        completion: ((Data?) -> Void)? = nil
    ) {
        session.dataTask(with: request) { [weak self] data, response, error in
            let http = response as? HTTPURLResponse
            if error == nil, let http = http, (200...299).contains(http.statusCode) {
                completion?(data ?? Data())
                return
            }
            let isTransient: Bool
            if let http = http {
                isTransient = http.statusCode >= 500 || http.statusCode == 429
            } else {
                // No HTTP response at all: network/transport error.
                isTransient = true
            }
            if retryable, isTransient, attempt < SafegramSyncService.retryDelays.count, self != nil {
                let delay = SafegramSyncService.retryDelays[attempt]
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self = self else {
                        completion?(nil)
                        return
                    }
                    self.performRequest(request, retryable: retryable, attempt: attempt + 1, completion: completion)
                }
                return
            }
            completion?(nil)
        }.resume()
    }

    private func loadCachedState() {
        let decoder = JSONDecoder()
        if let storiesData = defaults.data(forKey: CacheKey.cachedStories),
           let stories = try? decoder.decode([SafegramStoryItem].self, from: storiesData) {
            lock.lock()
            cachedStories = stories
            lock.unlock()
        }
        if let profileData = defaults.data(forKey: CacheKey.cachedProfile),
           let profile = try? decoder.decode(SafegramServiceProfile.self, from: profileData) {
            lock.lock()
            cachedProfile = profile
            lock.unlock()
        }
        if let rulesData = defaults.data(forKey: CacheKey.cachedRules),
           let rules = try? decoder.decode([SafegramThreatRule].self, from: rulesData) {
            SafegramFileShield.shared.applyRemoteRules(rules)
        }
        if let bankData = defaults.data(forKey: CacheKey.cachedBankApps),
           let banks = try? decoder.decode([SafegramBankApp].self, from: bankData),
           !banks.isEmpty {
            SafegramBankManager.shared.applyRemoteBankApps(banks)
        }
    }

    public func getActiveStories() -> [SafegramStoryItem] {
        lock.lock()
        defer { lock.unlock() }
        return cachedStories
    }

    public func getServiceProfile() -> SafegramServiceProfile? {
        lock.lock()
        defer { lock.unlock() }
        return cachedProfile
    }

    public func drainPendingServiceMessages() -> [SafegramDirectMessage] {
        lock.lock()
        let out = pendingServiceMessages
        pendingServiceMessages.removeAll()
        lock.unlock()
        return out
    }

    /// Starts periodic foreground sync (every 30s) when an account is active.
    public func startPeriodicSync(
        telegramIdProvider: @escaping () -> String?,
        activeTelegramIdsProvider: (() -> [String])? = nil,
        userMetaProvider: @escaping () -> (username: String?, firstName: String?, lastName: String?, deviceModel: String, appVersion: String, apnsToken: String?, fcmToken: String?)?
    ) {
        stopPeriodicSync()
        let queue = DispatchQueue(label: "org.safegram.tilav.sync", qos: .utility)
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + 1.0, repeating: .seconds(30))
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.syncRules()
            self.syncStories()
            self.syncProfile()
            self.syncBankConfigsIfNeeded()
            if let tgId = telegramIdProvider(), !tgId.isEmpty {
                let meta = userMetaProvider()
                let activeIds = activeTelegramIdsProvider?()
                self.sendHeartbeat(
                    telegramId: tgId,
                    isOnline: true,
                    username: meta?.username,
                    firstName: meta?.firstName,
                    lastName: meta?.lastName,
                    deviceModel: meta?.deviceModel ?? "iPhone",
                    appVersion: meta?.appVersion ?? SafegramSyncService.defaultAppVersion,
                    fcmToken: meta?.fcmToken,
                    apnsToken: meta?.apnsToken,
                    activeTelegramIds: activeIds
                )
                self.syncPendingMessages(telegramId: tgId)
                self.syncBroadcasts()
            }
        }
        lock.lock()
        timer = source
        lock.unlock()
        source.resume()
    }

    public func stopPeriodicSync() {
        lock.lock()
        let existing = timer
        timer = nil
        lock.unlock()
        existing?.cancel()
    }

    /// One-shot sync of rules, stories, profile, and bank configs.
    public func syncAllPublicResources() {
        syncRules()
        syncStories()
        syncProfile()
        syncBankConfigsIfNeeded(force: false)
    }

    public func syncRules(completion: (([SafegramThreatRule]?) -> Void)? = nil) {
        let localVersion = defaults.string(forKey: CacheKey.rulesVersion) ?? "0"
        let encodedVersion = localVersion.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "0"
        guard let url = URL(string: "\(baseUrl)/api/safegram/rules?version=\(encodedVersion)") else {
            completion?(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data else {
                completion?(nil)
                return
            }
            let decoder = JSONDecoder()
            if let wrapped = try? decoder.decode(SafegramRulesResponse.self, from: data) {
                if wrapped.modified {
                    if let ver = wrapped.version {
                        self.defaults.set(ver, forKey: CacheKey.rulesVersion)
                    }
                    if let encoded = try? JSONEncoder().encode(wrapped.rules) {
                        self.defaults.set(encoded, forKey: CacheKey.cachedRules)
                    }
                    SafegramFileShield.shared.applyRemoteRules(wrapped.rules)
                    completion?(wrapped.rules)
                } else {
                    completion?([])
                }
            } else if let directRules = try? decoder.decode([SafegramThreatRule].self, from: data) {
                if let encoded = try? JSONEncoder().encode(directRules) {
                    self.defaults.set(encoded, forKey: CacheKey.cachedRules)
                }
                SafegramFileShield.shared.applyRemoteRules(directRules)
                completion?(directRules)
            } else {
                completion?(nil)
            }
        }.resume()
    }

    public func syncStories(completion: (([SafegramStoryItem]?) -> Void)? = nil) {
        guard let url = URL(string: "\(baseUrl)/api/safegram/stories") else {
            completion?(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let stories = try? JSONDecoder().decode([SafegramStoryItem].self, from: data) else {
                completion?(nil)
                return
            }
            self.lock.lock()
            self.cachedStories = stories
            self.lock.unlock()
            if let encoded = try? JSONEncoder().encode(stories) {
                self.defaults.set(encoded, forKey: CacheKey.cachedStories)
            }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .safegramStoriesUpdated, object: nil)
            }
            completion?(stories)
        }.resume()
    }

    public func recordStoryEvent(storyId: String, action: String, liked: Bool? = nil) {
        guard let encodedId = storyId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(baseUrl)/api/safegram/stories/\(encodedId)/\(action)") else {
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let liked = liked {
            guard let body = try? JSONSerialization.data(withJSONObject: ["liked": liked]) else { return }
            request.httpBody = body
        } else {
            request.httpBody = Data("{}".utf8)
        }
        session.dataTask(with: request).resume()
    }

    public func syncProfile(completion: ((SafegramServiceProfile?) -> Void)? = nil) {
        guard let url = URL(string: "\(baseUrl)/api/safegram/profile") else {
            completion?(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let profile = try? JSONDecoder().decode(SafegramServiceProfile.self, from: data) else {
                completion?(nil)
                return
            }
            self.lock.lock()
            self.cachedProfile = profile
            self.lock.unlock()
            if let encoded = try? JSONEncoder().encode(profile) {
                self.defaults.set(encoded, forKey: CacheKey.cachedProfile)
            }
            completion?(profile)
        }.resume()
    }

    public func syncBankConfigsIfNeeded(force: Bool = false, completion: (([SafegramBankApp]?) -> Void)? = nil) {
        let now = Date().timeIntervalSince1970
        let last = defaults.double(forKey: CacheKey.lastBankSync)
        if !force && last > 0 && (now - last) < 12 * 3600 {
            completion?(nil)
            return
        }
        guard let url = URL(string: "\(baseUrl)/api/safegram/bank-configs") else {
            completion?(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let remote = try? JSONDecoder().decode([SafegramRemoteBankConfig].self, from: data) else {
                completion?(nil)
                return
            }
            let mapped = remote.compactMap { $0.toIosBankApp() }.sorted { $0.order < $1.order }
            if !mapped.isEmpty {
                SafegramBankManager.shared.applyRemoteBankApps(mapped)
                if let encoded = try? JSONEncoder().encode(mapped) {
                    self.defaults.set(encoded, forKey: CacheKey.cachedBankApps)
                }
            }
            self.defaults.set(now, forKey: CacheKey.lastBankSync)
            completion?(mapped)
        }.resume()
    }

    public func sendHeartbeat(
        telegramId: String,
        isOnline: Bool,
        username: String? = nil,
        firstName: String? = nil,
        lastName: String? = nil,
        deviceModel: String = "iPhone",
        appVersion: String = SafegramSyncService.defaultAppVersion,
        fcmToken: String? = nil,
        apnsToken: String? = nil,
        activeTelegramIds: [String]? = nil,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard let url = URL(string: "\(baseUrl)/api/safegram/clients/heartbeat") else {
            completion?(false)
            return
        }
        // Only public identity is sent (Telegram ID, @username, profile name, device model) so the server can tell
        // users apart; never the phone number or any other private data.
        var payload: [String: Any] = [
            "telegramId": telegramId,
            "platform": "ios",
            "isOnline": isOnline,
            "appVersion": appVersion,
            "deviceModel": deviceModel
        ]
        if let username = username, !username.isEmpty { payload["username"] = username }
        if let firstName = firstName, !firstName.isEmpty { payload["firstName"] = firstName }
        if let lastName = lastName, !lastName.isEmpty { payload["lastName"] = lastName }
        if let fcmToken = fcmToken, !fcmToken.isEmpty { payload["fcmToken"] = fcmToken }
        if let apnsToken = apnsToken, !apnsToken.isEmpty { payload["apnsToken"] = apnsToken }
        if let activeIds = activeTelegramIds, !activeIds.isEmpty { payload["activeTelegramIds"] = activeIds }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyDeviceAuth(&request)
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            completion?(false)
            return
        }
        request.httpBody = body
        performRequest(request, retryable: true) { data in
            completion?(data != nil)
        }
    }

    /// Notifies Safegram server that an account logged out on this iPhone so its APNs token is cleared immediately.
    public func notifyLogout(telegramId: String, apnsToken: String? = nil) {
        let cleanId = telegramId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanId.isEmpty, let url = URL(string: "\(baseUrl)/api/safegram/clients/logout") else { return }
        var payload: [String: Any] = [
            "telegramId": cleanId,
            "platform": "ios"
        ]
        if let token = apnsToken, !token.isEmpty {
            payload["apnsToken"] = token
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyDeviceAuth(&request)
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        request.httpBody = body
        performRequest(request, retryable: true)
    }

    /// Returns true if an APNs remote notification payload came from Safegram Admin (broadcast or direct 888000 message).
    public func isSafegramRemotePush(_ userInfo: [AnyHashable: Any]) -> Bool {
        if let typeStr = userInfo["type"] as? String {
            let upper = typeStr.uppercased()
            if upper.hasPrefix("SAFEGRAM_") {
                return true
            }
        }
        if userInfo["broadcastId"] != nil || userInfo["messageId"] != nil {
            return true
        }
        return false
    }

    /// Parses a Safegram APNs push payload and immediately enqueues it for injection into the 888000 chat.
    @discardableResult
    public func enqueueRemotePushServiceMessage(userInfo: [AnyHashable: Any]) -> Bool {
        guard isSafegramRemotePush(userInfo) else { return false }

        let apsAlert = (userInfo["aps"] as? [AnyHashable: Any])?["alert"] as? [AnyHashable: Any]
        let title = (userInfo["title"] as? String) ?? (apsAlert?["title"] as? String) ?? "Safegram"
        let body = (userInfo["message"] as? String) ?? (apsAlert?["body"] as? String) ?? ""
        let mediaUrl = (userInfo["mediaUrl"] as? String) ?? (userInfo["imageUrl"] as? String)
        let buttonsJson = userInfo["buttonsJson"] as? String
        let deliveryMode = userInfo["deliveryMode"] as? String
        let isEmergency = ((userInfo["isEmergency"] as? String)?.lowercased() == "true") || ((userInfo["isEmergency"] as? Bool) == true)
        let telegramId = userInfo["telegramId"] as? String

        let isBroadcast = (userInfo["broadcastId"] as? String) != nil || ((userInfo["type"] as? String)?.uppercased() == "SAFEGRAM_BROADCAST_MESSAGE")
        let rawId: String
        if let bId = userInfo["broadcastId"] as? String, !bId.isEmpty {
            rawId = bId
        } else if let mId = userInfo["messageId"] as? String, !mId.isEmpty {
            rawId = mId
        } else {
            rawId = "push_\(Int(Date().timeIntervalSince1970))"
        }

        let itemId: String
        if isBroadcast {
            let seen = defaults.stringArray(forKey: CacheKey.seenBroadcastIds) ?? []
            if seen.contains(rawId) {
                return true
            }
            defaults.set(Self.appendingRecentIds([rawId], to: seen), forKey: CacheKey.seenBroadcastIds)
            itemId = "broadcast_\(rawId)"
            recordBroadcastView(broadcastId: rawId)
        } else {
            let processed = defaults.stringArray(forKey: CacheKey.processedMsgIds) ?? []
            if processed.contains(rawId) {
                return true
            }
            defaults.set(Self.appendingRecentIds([rawId], to: processed), forKey: CacheKey.processedMsgIds)
            itemId = rawId
            if !rawId.hasPrefix("push_") {
                ackMessages(ids: [rawId], telegramId: telegramId)
            }
        }

        let synthetic = SafegramDirectMessage(
            id: itemId,
            telegramId: telegramId,
            title: title,
            message: body,
            mediaUrl: (mediaUrl?.isEmpty == false) ? mediaUrl : nil,
            buttonsJson: (buttonsJson?.isEmpty == false) ? buttonsJson : nil,
            deliveryMode: deliveryMode,
            isEmergency: isEmergency,
            createdAt: ISO8601DateFormatter().string(from: Date())
        )
        lock.lock()
        pendingServiceMessages.append(synthetic)
        lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramServiceMessagesReceived, object: nil)
        }
        return true
    }

    public func syncPendingMessages(telegramId: String, completion: (([SafegramDirectMessage]?) -> Void)? = nil) {
        let encodedId = telegramId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? telegramId
        guard let url = URL(string: "\(baseUrl)/api/safegram/messages/pending?telegramId=\(encodedId)") else {
            completion?(nil)
            return
        }
        var pendingRequest = URLRequest(url: url)
        pendingRequest.httpMethod = "GET"
        applyDeviceAuth(&pendingRequest)
        session.dataTask(with: pendingRequest) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let messages = try? JSONDecoder().decode([SafegramDirectMessage].self, from: data) else {
                completion?(nil)
                return
            }
            let processedList = self.defaults.stringArray(forKey: CacheKey.processedMsgIds) ?? []
            let processed = Set(processedList)
            let unseen = messages.filter { !processed.contains($0.id) }
            if !unseen.isEmpty {
                self.defaults.set(Self.appendingRecentIds(unseen.map { $0.id }, to: processedList), forKey: CacheKey.processedMsgIds)
                self.lock.lock()
                self.pendingServiceMessages.append(contentsOf: unseen)
                self.lock.unlock()
                self.ackMessages(ids: unseen.map { $0.id }, telegramId: telegramId)
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .safegramServiceMessagesReceived, object: nil)
                }
            }
            completion?(unseen)
        }.resume()
    }

    public func ackMessages(ids: [String], telegramId: String? = nil) {
        guard !ids.isEmpty, let url = URL(string: "\(baseUrl)/api/safegram/messages/ack") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyDeviceAuth(&request)
        var ackPayload: [String: Any] = ["messageIds": ids]
        if let telegramId = telegramId, !telegramId.isEmpty {
            ackPayload["telegramId"] = telegramId
        }
        guard let body = try? JSONSerialization.data(withJSONObject: ackPayload) else { return }
        request.httpBody = body
        performRequest(request, retryable: true)
    }

    public func syncBroadcasts(limit: Int = 5, appLang: String? = nil, completion: (([SafegramBroadcastItem]?) -> Void)? = nil) {
        guard let url = URL(string: "\(baseUrl)/api/safegram/broadcasts?limit=\(limit)") else {
            completion?(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self = self,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let decoded = try? JSONDecoder().decode(SafegramBroadcastsResponse.self, from: data) else {
                completion?(nil)
                return
            }
            let currentLang = SafegramConfig.currentAppLanguage(preferredCode: appLang).uppercased()
            let seenList = self.defaults.stringArray(forKey: CacheKey.seenBroadcastIds) ?? []
            let seen = Set(seenList)
            let newBroadcasts = decoded.items.filter { item in
                guard !seen.contains(item.id) else { return false }
                if let targetLang = item.targetLanguage?.uppercased(), !targetLang.isEmpty, targetLang != "ALL" {
                    return targetLang == currentLang
                }
                return true
            }
            if !newBroadcasts.isEmpty {
                for item in newBroadcasts {
                    self.recordBroadcastView(broadcastId: item.id)
                    let synthetic = SafegramDirectMessage(
                        id: "broadcast_\(item.id)",
                        telegramId: nil,
                        title: item.title,
                        message: item.message,
                        mediaUrl: item.mediaUrl,
                        buttonsJson: item.buttonsJson,
                        deliveryMode: item.deliveryMode,
                        isEmergency: item.isEmergency,
                        createdAt: item.sentAt
                    )
                    self.lock.lock()
                    self.pendingServiceMessages.append(synthetic)
                    self.lock.unlock()
                }
                self.defaults.set(Self.appendingRecentIds(newBroadcasts.map { $0.id }, to: seenList), forKey: CacheKey.seenBroadcastIds)
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .safegramServiceMessagesReceived, object: nil)
                }
            }
            completion?(newBroadcasts)
        }.resume()
    }

    public func recordBroadcastView(broadcastId: String) {
        guard let encodedId = broadcastId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(baseUrl)/api/safegram/broadcasts/\(encodedId)/view") else {
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        session.dataTask(with: request).resume()
    }

    public func cachedWebPushSubscriptionJson(forApnsTokenHex tokenHex: String) -> String? {
        let map = defaults.dictionary(forKey: CacheKey.webPushSubscriptionMap) as? [String: String]
        return map?[tokenHex]
    }

    /// Registers the device's APNs token with Safegram's WebPush->APNs bridge and returns
    /// a WebPush subscription JSON string suitable for Telegram `account.registerDevice(tokenType: 10)`.
    public func registerWebPushBridge(
        apnsTokenHex: String,
        telegramId: String? = nil,
        sandbox: Bool = false,
        completion: @escaping (String?) -> Void
    ) {
        let cleanHex = apnsTokenHex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHex.isEmpty, let url = URL(string: "\(baseUrl)/api/safegram/webpush/register") else {
            completion(nil)
            return
        }

        struct RequestBody: Encodable {
            let apnsToken: String
            let telegramId: String?
            let sandbox: Bool
        }
        struct ResponseBody: Decodable {
            let subscriptionJson: String
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyDeviceAuth(&request)
        guard let body = try? JSONEncoder().encode(RequestBody(apnsToken: cleanHex, telegramId: telegramId, sandbox: sandbox)) else {
            completion(cachedWebPushSubscriptionJson(forApnsTokenHex: cleanHex))
            return
        }
        request.httpBody = body

        performRequest(request, retryable: true) { [weak self] data in
            guard let self = self,
                  let data = data,
                  let decoded = try? JSONDecoder().decode(ResponseBody.self, from: data),
                  !decoded.subscriptionJson.isEmpty else {
                completion(self?.cachedWebPushSubscriptionJson(forApnsTokenHex: cleanHex))
                return
            }
            var map = (self.defaults.dictionary(forKey: CacheKey.webPushSubscriptionMap) as? [String: String]) ?? [:]
            map[cleanHex] = decoded.subscriptionJson
            self.defaults.set(map, forKey: CacheKey.webPushSubscriptionMap)
            completion(decoded.subscriptionJson)
        }
    }
}

// MARK: - Service chat (888000) stories: ring state and history

extension SafegramSyncService {
    /// Parses a server timestamp (`Date.toISOString()`, with milliseconds) or a plain ISO 8601 one.
    public static func parseServerDate(_ value: String?) -> Date? {
        guard let value = value, !value.isEmpty else {
            return nil
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }
        return ISO8601DateFormatter().date(from: value)
    }

    /// The cached active stories without the ones that expired since the last sync (the cache survives restarts).
    public func getUnexpiredActiveStories(now: Date = Date()) -> [SafegramStoryItem] {
        return getActiveStories().filter { story in
            guard let expiresAt = SafegramSyncService.parseServerDate(story.expiresAt) else {
                return true
            }
            return expiresAt > now
        }
    }

    /// Index of the first story not viewed yet (0 when all were viewed), as Android's `getFirstUnreadIndex`.
    public func firstUnseenStoryIndex(in stories: [SafegramStoryItem]) -> Int {
        return stories.firstIndex(where: { !SafegramConfig.shared.isStoryViewed(id: $0.id) }) ?? 0
    }

    /// `GET /api/safegram/stories/history`: the service chat's stories of the last 30 days, newest first, expired
    /// ones included. `completion` gets nil on failure; it is called on an arbitrary queue.
    public func fetchStoryHistory(offset: Int, limit: Int, completion: @escaping ([SafegramStoryItem]?) -> Void) {
        guard let url = URL(string: "\(baseUrl)/api/safegram/stories/history?offset=\(max(0, offset))&limit=\(max(1, limit))") else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        performRequest(request, retryable: true) { data in
            guard let data = data, let stories = try? JSONDecoder().decode([SafegramStoryItem].self, from: data) else {
                completion(nil)
                return
            }
            completion(stories)
        }
    }
}
