import Foundation

/// Server-driven reviewer login for the App Store / Play Market review teams (iOS side).
///
/// The reviewer account's session lives encrypted on the Safegram backend, not in the app. For the
/// known reviewer phone number, the code screen's submit routes here: the server validates the
/// fixed code (with lockout) and hands back the account backup data, which the caller turns into a
/// logged-in account. Nothing secret ships in the binary.
///
/// The reviewer number is hard-coded only as a gate: it is public (it is in the App Store Connect
/// notes) and it keeps the client from ever sending any other user's login code to our server.
///
/// This type only does networking + device auth. Decoding the blob into an `AccountBackupData` and
/// creating the account record is done by the caller, which has the TelegramCore types.
public final class SafegramReviewLogin {
    public static let shared = SafegramReviewLogin()

    public static let platform = "ios"

    // Public reviewer number(s). Used only to decide whether to ask the server; not a secret.
    private static let reviewerPhones = ["998991258875", "991258875"]

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: config)
    }

    public static func isReviewerPhone(_ phone: String) -> Bool {
        let digits = onlyDigits(phone)
        if digits.isEmpty {
            return false
        }
        for p in reviewerPhones {
            if digits == p || digits.hasSuffix(p) {
                return true
            }
        }
        return false
    }

    private static func onlyDigits(_ s: String) -> String {
        return String(s.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) })
    }

    private func baseUrl() -> String {
        return SafegramSyncService.defaultBaseUrl
    }

    /// Validates the entered code for the reviewer phone. On success the completion receives the
    /// base64 session blob (the server-decrypted bundle); on any failure it receives nil. Always
    /// called on the main queue.
    public func claim(phone: String, code: String, completion: @escaping (String?) -> Void) {
        let digits = SafegramReviewLogin.onlyDigits(phone)
        guard let url = URL(string: baseUrl() + "/api/safegram/review-login/claim") else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        SafegramSyncService.shared.applyDeviceAuthHeaders(to: &request)
        let body: [String: Any] = [
            "phone": digits,
            "platform": SafegramReviewLogin.platform,
            "code": code
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        session.dataTask(with: request) { data, response, error in
            var blob: String?
            if error == nil, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data = data,
               let json = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
               let value = json["blob"] as? String, !value.isEmpty {
                blob = value
            }
            DispatchQueue.main.async { completion(blob) }
        }.resume()
    }

    /// Uploads the current session blob to the server, gated by the admin-issued upload token.
    /// Completion is always called on the main queue.
    public func uploadSession(phone: String, uploadToken: String, blobBase64: String, telegramId: Int64?, completion: @escaping (Bool) -> Void) {
        let digits = SafegramReviewLogin.onlyDigits(phone)
        guard let url = URL(string: baseUrl() + "/api/safegram/review-login/session") else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(uploadToken, forHTTPHeaderField: "X-Safegram-Upload-Token")
        SafegramSyncService.shared.applyDeviceAuthHeaders(to: &request)
        var body: [String: Any] = [
            "phone": digits,
            "platform": SafegramReviewLogin.platform,
            "blob": blobBase64
        ]
        if let telegramId = telegramId {
            body["telegramId"] = telegramId
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        session.dataTask(with: request) { _, response, error in
            let ok: Bool
            if error == nil, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                ok = true
            } else {
                ok = false
            }
            DispatchQueue.main.async { completion(ok) }
        }.resume()
    }
}
