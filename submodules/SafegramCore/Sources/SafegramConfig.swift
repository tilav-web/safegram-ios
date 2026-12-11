import Foundation

public extension Notification.Name {
    static let safegramSettingsUpdated = Notification.Name("org.safegram.tilav.settingsUpdated")
    static let safegramHiddenChatsUpdated = Notification.Name("org.safegram.tilav.hiddenChatsUpdated")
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

    /// Ghost mode, anti-delete, edit history and save view-once are available in every build, App Store included
    /// (owner decision, 2026-12-11). Set this to `!isAppStoreSafeBuild` to hide them again in App Store builds.
    public static var stealthFeaturesAvailable: Bool {
        return true
    }

    /// Compile-time flag set for App Store / TestFlight builds (-DSAFEGRAM_APPSTORE_SAFE). It no longer gates features.
    public static var isAppStoreSafeBuild: Bool {
        #if SAFEGRAM_APPSTORE_SAFE
        return true
        #else
        return false
        #endif
    }

    private let defaults: UserDefaults
    private let forceReadLock = NSLock()
    private var forceReadPeerIds: Set<Int64> = []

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
            "ghostModeEnabled": false,
            "ghostModeActive": false,
            "hideRead": true,
            "hideVoiceRead": true,
            "hideStories": true,
            "hideTyping": true,
            "autoMarkReadOnReply": true,
            "showChatId": true,
            "antiDelete": false,
            "editHistory": false,
            "saveViewOnce": false,
            "confirmVoiceVideo": true,
            "photoScamScan": false,
            "antiFakeBanking": true,
            "magicBytesScan": true,
            "iosProfileShield": true,
            "voiceToTextEnabled": true,
            "shareProfileWithServer": false,
            "otpProtection": true
        ])
    }

    private func notifyUpdated() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramSettingsUpdated, object: nil)
        }
    }

    /// User consent to send profile data (name, username, device model, account list) to the Safegram server.
    public var isShareProfileEnabled: Bool {
        get { defaults.bool(forKey: "shareProfileWithServer") }
        set { defaults.set(newValue, forKey: "shareProfileWithServer"); notifyUpdated() }
    }

    public var isGhostModeEnabled: Bool {
        get { Self.stealthFeaturesAvailable && defaults.bool(forKey: "ghostModeEnabled") }
        set {
            defaults.set(newValue, forKey: "ghostModeEnabled")
            if newValue {
                defaults.set(true, forKey: "ghostModeActive")
            }
            notifyUpdated()
        }
    }

    public var isGhostModeActive: Bool {
        get { isGhostModeEnabled && defaults.bool(forKey: "ghostModeActive") }
        set {
            defaults.set(newValue, forKey: "ghostModeActive")
            notifyUpdated()
        }
    }

    public var hideReadSetting: Bool {
        get { defaults.bool(forKey: "hideRead") }
        set { defaults.set(newValue, forKey: "hideRead"); notifyUpdated() }
    }

    public var isHideRead: Bool {
        return isGhostModeActive && hideReadSetting
    }

    public var hideVoiceReadSetting: Bool {
        get { defaults.bool(forKey: "hideVoiceRead") }
        set { defaults.set(newValue, forKey: "hideVoiceRead"); notifyUpdated() }
    }

    public var isHideVoiceRead: Bool {
        return isGhostModeActive && hideVoiceReadSetting
    }

    public var hideStoriesSetting: Bool {
        get { defaults.bool(forKey: "hideStories") }
        set { defaults.set(newValue, forKey: "hideStories"); notifyUpdated() }
    }

    public var isHideStories: Bool {
        return isGhostModeActive && hideStoriesSetting
    }

    public var hideTypingSetting: Bool {
        get { defaults.bool(forKey: "hideTyping") }
        set { defaults.set(newValue, forKey: "hideTyping"); notifyUpdated() }
    }

    public var isHideTyping: Bool {
        return isGhostModeActive && hideTypingSetting
    }

    public var isShowChatId: Bool {
        get { defaults.bool(forKey: "showChatId") }
        set { defaults.set(newValue, forKey: "showChatId"); notifyUpdated() }
    }

    public var isAntiDeleteEnabled: Bool {
        get { Self.stealthFeaturesAvailable && defaults.bool(forKey: "antiDelete") }
        set { defaults.set(newValue, forKey: "antiDelete"); notifyUpdated() }
    }

    public var isEditHistoryEnabled: Bool {
        get { Self.stealthFeaturesAvailable && defaults.bool(forKey: "editHistory") }
        set { defaults.set(newValue, forKey: "editHistory"); notifyUpdated() }
    }

    public var isSaveViewOnceEnabled: Bool {
        get { Self.stealthFeaturesAvailable && defaults.bool(forKey: "saveViewOnce") }
        set { defaults.set(newValue, forKey: "saveViewOnce"); notifyUpdated() }
    }

    public var isAutoMarkReadOnReplyEnabled: Bool {
        get { defaults.bool(forKey: "autoMarkReadOnReply") }
        set { defaults.set(newValue, forKey: "autoMarkReadOnReply"); notifyUpdated() }
    }

    public func markPeerForceReadOnce(_ peerId: Int64) {
        forceReadLock.lock()
        forceReadPeerIds.insert(peerId)
        forceReadLock.unlock()
    }

    public func consumeForceReadPeer(_ peerId: Int64) -> Bool {
        forceReadLock.lock()
        let removed = forceReadPeerIds.remove(peerId) != nil
        forceReadLock.unlock()
        return removed
    }

    public var isAntiFakeBankingEnabled: Bool {
        get { defaults.bool(forKey: "antiFakeBanking") }
        set { defaults.set(newValue, forKey: "antiFakeBanking"); notifyUpdated() }
    }

    public var isMagicBytesScanEnabled: Bool {
        get { defaults.bool(forKey: "magicBytesScan") }
        set { defaults.set(newValue, forKey: "magicBytesScan"); notifyUpdated() }
    }

    public var isVoiceToTextEnabled: Bool {
        get { defaults.bool(forKey: "voiceToTextEnabled") }
        set { defaults.set(newValue, forKey: "voiceToTextEnabled"); notifyUpdated() }
    }

    public var isConfirmVoiceVideoEnabled: Bool {
        get { defaults.bool(forKey: "confirmVoiceVideo") }
        set { defaults.set(newValue, forKey: "confirmVoiceVideo"); notifyUpdated() }
    }

    public var isPhotoScamScanEnabled: Bool {
        get { defaults.bool(forKey: "photoScamScan") }
        set { defaults.set(newValue, forKey: "photoScamScan"); notifyUpdated() }
    }

    /// Hides the Telegram service chat (777000, login codes) from screenshots, screen recordings and mirroring.
    public var isOtpProtectionEnabled: Bool {
        get { defaults.bool(forKey: "otpProtection") }
        set { defaults.set(newValue, forKey: "otpProtection"); notifyUpdated() }
    }

    public var isIosProfileShieldEnabled: Bool {
        get { defaults.bool(forKey: "iosProfileShield") }
        set { defaults.set(newValue, forKey: "iosProfileShield"); notifyUpdated() }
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
