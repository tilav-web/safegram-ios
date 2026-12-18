import Foundation

/// What the blocking "update required" screen shows.
public struct SafegramForceUpdateState: Equatable {
    public let minBuild: Int
    public let storeUrl: String
    public let message: String
}

/// Forced update. The server says (`GET /api/safegram/app-update?platform=ios&build=N`) whether this build
/// (CFBundleVersion) is below the admin-set minimum. The last answer is kept, so going offline does not lift the
/// block; only the server can. The UI lives in SafegramUI (`SafegramForceUpdateUI`).
public final class SafegramForceUpdate {
    public static let shared = SafegramForceUpdate()

    private enum Key {
        static let minBuild = "safegram_force_update_min_build"
        static let storeUrl = "safegram_force_update_store_url"
        static let message = "safegram_force_update_message"
    }

    private static let checkInterval: TimeInterval = 10 * 60

    private let baseUrl: String
    private let session: URLSession
    private let defaults: UserDefaults
    private var lastCheck: Date?
    private var checking = false

    public init(
        baseUrl: String = SafegramSyncService.defaultBaseUrl,
        session: URLSession = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.baseUrl = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
        self.session = session
        self.defaults = defaults
    }

    /// This app's build number (CFBundleVersion), 0 when it is not a plain number.
    public static var currentBuild: Int {
        let raw = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
        return Int(raw.trimmingCharacters(in: .whitespaces)) ?? 0
    }

    /// The blocking state when this build is below the last known minimum, otherwise nil.
    public func requiredState() -> SafegramForceUpdateState? {
        let minBuild = self.defaults.integer(forKey: Key.minBuild)
        let build = SafegramForceUpdate.currentBuild
        guard minBuild > 0, build > 0, build < minBuild else {
            return nil
        }
        let messages = (self.defaults.dictionary(forKey: Key.message) as? [String: String]) ?? [:]
        return SafegramForceUpdateState(
            minBuild: minBuild,
            storeUrl: self.defaults.string(forKey: Key.storeUrl) ?? "",
            message: SafegramForceUpdate.localizedMessage(messages)
        )
    }

    /// Asks the server (at most every 10 minutes) and calls back on the main queue with the new state.
    /// No call back when the server cannot be reached: the last known state stays.
    public func refresh(completion: @escaping (SafegramForceUpdateState?) -> Void) {
        assert(Thread.isMainThread)
        if self.checking {
            return
        }
        if let lastCheck = self.lastCheck, Date().timeIntervalSince(lastCheck) < SafegramForceUpdate.checkInterval {
            return
        }
        let build = SafegramForceUpdate.currentBuild
        guard build > 0, let url = URL(string: "\(self.baseUrl)/api/safegram/app-update?platform=ios&build=\(build)") else {
            return
        }
        self.checking = true
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        self.session.dataTask(with: request) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let json = ok ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } : nil
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                self.checking = false
                guard let json else {
                    return
                }
                self.lastCheck = Date()
                let required = (json["required"] as? Bool) ?? false
                let minBuild = required ? ((json["minBuild"] as? NSNumber)?.intValue ?? 0) : 0
                self.defaults.set(minBuild, forKey: Key.minBuild)
                self.defaults.set((json["storeUrl"] as? String) ?? "", forKey: Key.storeUrl)
                self.defaults.set((json["message"] as? [String: String]) ?? [:], forKey: Key.message)
                completion(self.requiredState())
            }
        }.resume()
    }

    static func language() -> String {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
        if preferred.hasPrefix("uz") {
            return "uz"
        }
        if preferred.hasPrefix("ru") {
            return "ru"
        }
        return "en"
    }

    /// Picks the admin's message in the user's language, then English, then a built-in default.
    static func localizedMessage(_ messages: [String: String]) -> String {
        let lang = language()
        for key in [lang, "en"] {
            if let text = messages[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }
        switch lang {
        case "uz":
            return "Safegram'ning yangi versiyasi chiqdi. Unda yangi imkoniyatlar va xavfsizlik yaxshilanishlari bor. Ilovadan foydalanishni davom ettirish uchun uni yangilang."
        case "ru":
            return "Вышла новая версия Safegram с новыми возможностями и улучшениями безопасности. Обновите приложение, чтобы продолжить им пользоваться."
        default:
            return "A new version of Safegram is available, with new features and security improvements. Update the app to keep using it."
        }
    }

    /// Text in the user's language.
    public static func text(uz: String, ru: String, en: String) -> String {
        switch language() {
        case "uz":
            return uz
        case "ru":
            return ru
        default:
            return en
        }
    }
}
