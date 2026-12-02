import Foundation

public extension Notification.Name {
    static let safegramSettingsUpdated = Notification.Name("org.safegram.tilav.settingsUpdated")
    static let safegramHiddenChatsUpdated = Notification.Name("org.safegram.tilav.hiddenChatsUpdated")
    static let safegramStoriesUpdated = Notification.Name("org.safegram.tilav.storiesUpdated")
}

public enum SafegramThreatDeleteMode: Int {
    case localSanitize = 0
    case serverForMe = 1
    case serverRevoke = 2
    case none = 3
}

public final class SafegramConfig {
    public static let shared = SafegramConfig()

    public static let emeraldDayHex: UInt32 = 0x10B981
    public static let emeraldDarkHex: UInt32 = 0x34D399
    public static let emeraldDeepHex: UInt32 = 0x059669
    public static let outgoingBubbleDayHex: UInt32 = 0x0D7A56
    public static let outgoingBubbleNightHex: UInt32 = 0x1E5948
    public static let safegramServicePeerId: Int64 = 888000

    private let defaults: UserDefaults

    public init(suiteName: String? = "group.org.safegram.tilav") {
        if let suiteName = suiteName, let groupDefaults = UserDefaults(suiteName: suiteName) {
            self.defaults = groupDefaults
        } else {
            self.defaults = .standard
        }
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
            "showChatId": true,
            "antiDelete": false,
            "editHistory": false,
            "saveViewOnce": false,
            "confirmVoiceVideo": true,
            "photoScamScan": true,
            "antiFakeBanking": true,
            "magicBytesScan": true,
            "iosProfileShield": true,
            "apkForwardGuard": true,
            "threatHighDeleteMode": SafegramThreatDeleteMode.localSanitize.rawValue,
            "threatHighBlock": false,
            "threatHighAlert": true,
            "reviewSafeMode": false
        ])
    }

    private func notifyUpdated() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .safegramSettingsUpdated, object: nil)
        }
    }

    /// Remote flag synced from `api.safegram.uz` to hide stealth/anti-delete toggles during App Store review if needed.
    public var isReviewSafeMode: Bool {
        get { defaults.bool(forKey: "reviewSafeMode") }
        set {
            defaults.set(newValue, forKey: "reviewSafeMode")
            notifyUpdated()
        }
    }

    public var isGhostModeEnabled: Bool {
        get { !isReviewSafeMode && defaults.bool(forKey: "ghostModeEnabled") }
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
        get { !isReviewSafeMode && defaults.bool(forKey: "antiDelete") }
        set { defaults.set(newValue, forKey: "antiDelete"); notifyUpdated() }
    }

    public var isEditHistoryEnabled: Bool {
        get { !isReviewSafeMode && defaults.bool(forKey: "editHistory") }
        set { defaults.set(newValue, forKey: "editHistory"); notifyUpdated() }
    }

    public var isSaveViewOnceEnabled: Bool {
        get { !isReviewSafeMode && defaults.bool(forKey: "saveViewOnce") }
        set { defaults.set(newValue, forKey: "saveViewOnce"); notifyUpdated() }
    }

    public var isConfirmVoiceVideoEnabled: Bool {
        get { defaults.bool(forKey: "confirmVoiceVideo") }
        set { defaults.set(newValue, forKey: "confirmVoiceVideo"); notifyUpdated() }
    }

    public var isPhotoScamScanEnabled: Bool {
        get { defaults.bool(forKey: "photoScamScan") }
        set { defaults.set(newValue, forKey: "photoScamScan"); notifyUpdated() }
    }

    public var isIosProfileShieldEnabled: Bool {
        get { defaults.bool(forKey: "iosProfileShield") }
        set { defaults.set(newValue, forKey: "iosProfileShield"); notifyUpdated() }
    }

    public var isApkForwardGuardEnabled: Bool {
        get { defaults.bool(forKey: "apkForwardGuard") }
        set { defaults.set(newValue, forKey: "apkForwardGuard"); notifyUpdated() }
    }

    public var threatDeleteMode: SafegramThreatDeleteMode {
        get { SafegramThreatDeleteMode(rawValue: defaults.integer(forKey: "threatHighDeleteMode")) ?? .localSanitize }
        set { defaults.set(newValue.rawValue, forKey: "threatHighDeleteMode"); notifyUpdated() }
    }

    public var isThreatAutoBlockSender: Bool {
        get { defaults.bool(forKey: "threatHighBlock") }
        set { defaults.set(newValue, forKey: "threatHighBlock"); notifyUpdated() }
    }

    public var isThreatAlertEnabled: Bool {
        get { defaults.bool(forKey: "threatHighAlert") }
        set { defaults.set(newValue, forKey: "threatHighAlert"); notifyUpdated() }
    }

    public static func currentAppLanguage(preferredCode: String? = nil) -> String {
        let raw = (preferredCode ?? Locale.preferredLanguages.first ?? "uz").lowercased()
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
}
