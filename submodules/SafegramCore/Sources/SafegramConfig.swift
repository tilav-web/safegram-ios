import Foundation

public extension Notification.Name {
    static let safegramSettingsUpdated = Notification.Name("org.safegram.tilav.settingsUpdated")
    static let safegramHiddenChatsUpdated = Notification.Name("org.safegram.tilav.hiddenChatsUpdated")
    /// `SafegramConfig.messageAlphabet` changed; the open chats lay their messages out again. Posted on the main queue.
    static let safegramMessageAlphabetUpdated = Notification.Name("org.safegram.tilav.messageAlphabetUpdated")
    static let safegramStoriesUpdated = Notification.Name("org.safegram.tilav.storiesUpdated")
    static let safegramServiceMessagesReceived = Notification.Name("org.safegram.tilav.serviceMessagesReceived")
    static let safegramThreatAlertTriggered = Notification.Name("org.safegram.tilav.threatAlertTriggered")
    /// A chat translation could not be done (userInfo: `SafegramTranslationNotice.reasonKey`, and for a rate limit
    /// `SafegramTranslationNotice.retryMinutesKey`). Posted on the main queue; the open chat shows it once.
    static let safegramTranslationNotice = Notification.Name("org.safegram.tilav.translationNotice")
}

/// Keys and reasons of `Notification.Name.safegramTranslationNotice`.
public enum SafegramTranslationNotice {
    public static let reasonKey = "reason"
    public static let retryMinutesKey = "retryMinutes"
    /// The free translator is rate limited and no on-device translation was available.
    public static let reasonRateLimited = "rateLimited"
    /// "On-device translation only" is on and the language pair is not available on this device.
    public static let reasonOnDeviceUnavailable = "onDeviceUnavailable"
}

public final class SafegramConfig {
    public static let shared = SafegramConfig()
    public static let appGroupSuiteName = "group.org.safegram.tilav"

    public static let emeraldDayHex: UInt32 = 0x10B981
    public static let emeraldDarkHex: UInt32 = 0x34D399
    public static let emeraldDeepHex: UInt32 = 0x059669
    public static let outgoingBubbleDayHex: UInt32 = 0x0D7A56
    public static let outgoingBubbleNightHex: UInt32 = 0x1E5948
    public static let safegramServicePeerId: Int64 = 888000

    private let defaults: UserDefaults

    public init(suiteName: String? = SafegramConfig.appGroupSuiteName) {
        if let suiteName = suiteName, let groupDefaults = UserDefaults(suiteName: suiteName) {
            self.defaults = groupDefaults
        } else {
            self.defaults = .standard
        }
        registerDefaults()
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        registerDefaults()
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            "showChatId": true,
            "antiDelete": false,
            "editHistory": false,
            "confirmVoiceVideo": true,
            "antiFakeBanking": true,
            "magicBytesScan": true,
        ])
    }

    private func notifyUpdated() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramSettingsUpdated, object: nil)
        }
    }

    public var isShowChatId: Bool {
        get { defaults.bool(forKey: "showChatId") }
        set { defaults.set(newValue, forKey: "showChatId"); notifyUpdated() }
    }

    public var isAntiDeleteEnabled: Bool {
        get { defaults.bool(forKey: "antiDelete") }
        set { defaults.set(newValue, forKey: "antiDelete"); notifyUpdated() }
    }

    public var isEditHistoryEnabled: Bool {
        get { defaults.bool(forKey: "editHistory") }
        set { defaults.set(newValue, forKey: "editHistory"); notifyUpdated() }
    }

    /// The alphabet chat messages are shown in, whatever language they are written in.
    public var messageAlphabet: SafegramAlphabet {
        get { SafegramAlphabet(rawValue: defaults.integer(forKey: "messageAlphabet")) ?? .original }
        set {
            guard newValue != self.messageAlphabet else {
                return
            }
            defaults.set(newValue.rawValue, forKey: "messageAlphabet")
            notifyUpdated()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .safegramMessageAlphabetUpdated, object: nil)
            }
        }
    }

    public var isAntiFakeBankingEnabled: Bool {
        get { defaults.bool(forKey: "antiFakeBanking") }
        set { defaults.set(newValue, forKey: "antiFakeBanking"); notifyUpdated() }
    }

    public var isMagicBytesScanEnabled: Bool {
        get { defaults.bool(forKey: "magicBytesScan") }
        set { defaults.set(newValue, forKey: "magicBytesScan"); notifyUpdated() }
    }

    public var isConfirmVoiceVideoEnabled: Bool {
        get { defaults.bool(forKey: "confirmVoiceVideo") }
        set { defaults.set(newValue, forKey: "confirmVoiceVideo"); notifyUpdated() }
    }

    /// Hides the Telegram service chat (777000, login codes) from screenshots, screen recordings and mirroring.
    /// Always on, not a setting: anti-phishing protection cannot be switched off.
    public var isOtpProtectionEnabled: Bool {
        return true
    }

    /// Always on, not a setting: anti-phishing protection cannot be switched off.
    public var isIosProfileShieldEnabled: Bool {
        return true
    }

    public func hasProvisionedDefaultFolders(userId: Int64) -> Bool {
        guard userId != 0 else { return false }
        return defaults.bool(forKey: "defaultFoldersProvisioned_\(userId)")
    }

    public func setProvisionedDefaultFolders(userId: Int64, provisioned: Bool) {
        guard userId != 0 else { return }
        defaults.set(provisioned, forKey: "defaultFoldersProvisioned_\(userId)")
    }

    public func isStoryViewed(id: String) -> Bool {
        let viewed = defaults.stringArray(forKey: "safegramViewedStoryIds") ?? []
        return viewed.contains(id)
    }

    public func markStoryViewed(id: String) {
        var viewed = defaults.stringArray(forKey: "safegramViewedStoryIds") ?? []
        if !viewed.contains(id) {
            viewed.append(id)
            if viewed.count > 200 {
                viewed = Array(viewed.suffix(200))
            }
            defaults.set(viewed, forKey: "safegramViewedStoryIds")
        }
    }

    public func hasUnseenStories(_ stories: [SafegramStoryItem]) -> Bool {
        let viewed = Set(defaults.stringArray(forKey: "safegramViewedStoryIds") ?? [])
        return stories.contains { !viewed.contains($0.id) }
    }

    public var appLanguageCode: String? {
        get { defaults.string(forKey: "appLanguageCode") }
        set {
            if let value = newValue, !value.isEmpty {
                defaults.set(value, forKey: "appLanguageCode")
            }
        }
    }

    public static func currentAppLanguage(preferredCode: String? = nil) -> String {
        let candidate = preferredCode ?? SafegramConfig.shared.appLanguageCode ?? Locale.preferredLanguages.first ?? "uz"
        let raw = candidate.lowercased()
        if raw.hasPrefix("ru") { return "ru" }
        if raw.hasPrefix("en") { return "en" }
        return "uz"
    }

    public static func tr(uz: String, ru: String, en: String, lang: String? = nil) -> String {
        let code = currentAppLanguage(preferredCode: lang)
        if code == "ru" { return ru }
        if code == "en" { return en }
        return uz
    }

    /// Translation only with Apple's on-device models: Safegram never sends text to the online translator (Google).
    /// A language pair that is not available on the device is not translated.
    public var isOnDeviceTranslationOnly: Bool {
        get { defaults.bool(forKey: "onDeviceTranslationOnly") }
        set { defaults.set(newValue, forKey: "onDeviceTranslationOnly"); notifyUpdated() }
    }
}
