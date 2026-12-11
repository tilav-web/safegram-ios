import Foundation
import CryptoKit

/// Why a `SafegramTranslator` request failed.
public enum SafegramTranslatorError: Error {
    /// The service answered 429/503, or the translator is inside its backoff window after such an answer.
    case rateLimited
    /// No answer: offline, timed out, or an unexpected HTTP status.
    case network
    /// An answer that is not the expected JSON, or an empty translation of a non-empty text.
    case invalidResponse
    /// The service refused the request (HTTP 400: an unknown language code).
    case unsupported
}

/// Free text translation for every user (no Premium), as Safegram Android does it (`TranslateAlert2.alternativeTranslate`):
/// Google's public `translate_a/single?client=gtx` endpoint, called from the device.
///
/// - Results are cached in memory and in a small LRU file in Caches, keyed by source language, target language and the
///   text's SHA-256.
/// - A text longer than one request is split on newlines (else spaces) into requests of at most 5000 encoded
///   characters, as Android does, and joined back.
/// - A batch is sent as lines joined with "\n" and split back; when the line count of the answer does not match, each
///   item is translated alone (as Android does).
/// - After HTTP 429/503 every call fails fast with `.rateLimited` for a backoff window (60 s, doubling up to 30 min,
///   reset by the next success).
///
/// Every completion is called exactly once, on the main queue.
public final class SafegramTranslator {
    public static let shared = SafegramTranslator()

    static let maxEncodedQueryLength = 5000
    static let maxBatchGroupItemCount = 50
    static let diskCacheCapacity = 2000
    static let maxDiskCachedTextLength = 4000
    static let initialBackoffInterval: TimeInterval = 60.0
    static let maxBackoffInterval: TimeInterval = 30.0 * 60.0
    static let requestTimeout: TimeInterval = 20.0

    struct ParsedResponse: Equatable {
        let text: String
        let detectedSourceLanguage: String?
    }

    struct WhitespaceParts: Equatable {
        let leading: String
        let core: String
        let trailing: String
    }

    private struct DiskEntry: Codable {
        var v: String
        var t: TimeInterval
    }

    private final class BatchState {
        var results: [String?]

        init(results: [String?]) {
            self.results = results
        }
    }

    private struct PendingItem {
        let index: Int
        let parts: WhitespaceParts
        let key: String
    }

    private static let queryAllowedCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private let queue = DispatchQueue(label: "org.safegram.translator", qos: .userInitiated)
    private let session: URLSession
    private let memoryCache = NSCache<NSString, NSString>()
    private let cacheFileURL: URL?

    // Confined to `queue`.
    private var diskEntries: [String: DiskEntry] = [:]
    private var isDiskCacheLoaded = false
    private var isDiskSaveScheduled = false
    private var backoffUntil: Date?
    private var nextBackoffInterval: TimeInterval = SafegramTranslator.initialBackoffInterval

    init(session: URLSession? = nil, cacheFileURL: URL? = SafegramTranslator.defaultCacheFileURL()) {
        if let session = session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = SafegramTranslator.requestTimeout
            configuration.timeoutIntervalForResource = SafegramTranslator.requestTimeout * 2.0
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: configuration)
        }
        self.cacheFileURL = cacheFileURL
        self.memoryCache.countLimit = 500
    }

    // MARK: - Public API

    /// Translates `text` into `targetLanguage` (`sourceLanguage` nil, empty or "und": detected by the service).
    /// Leading and trailing whitespace is kept as is. `completion` is called exactly once, on the main queue.
    public func translate(_ text: String, from sourceLanguage: String?, to targetLanguage: String, completion: @escaping (Result<String, SafegramTranslatorError>) -> Void) {
        let sl = SafegramTranslator.normalizedSourceLanguage(sourceLanguage)
        let tl = SafegramTranslator.normalizedTargetLanguage(targetLanguage)
        self.queue.async {
            self.translateOnQueue(text, sl: sl, tl: tl, completion: { result in
                DispatchQueue.main.async {
                    completion(result)
                }
            })
        }
    }

    /// Translates `texts`, keeping their order and count. Fails as a whole on the first failed request.
    /// `completion` is called exactly once, on the main queue.
    public func translateBatch(_ texts: [String], from sourceLanguage: String?, to targetLanguage: String, completion: @escaping (Result<[String], SafegramTranslatorError>) -> Void) {
        let sl = SafegramTranslator.normalizedSourceLanguage(sourceLanguage)
        let tl = SafegramTranslator.normalizedTargetLanguage(targetLanguage)
        self.queue.async {
            self.translateBatchOnQueue(texts, sl: sl, tl: tl, completion: { result in
                DispatchQueue.main.async {
                    completion(result)
                }
            })
        }
    }

    // MARK: - Translation (on `queue`)

    private func translateOnQueue(_ text: String, sl: String, tl: String, completion: @escaping (Result<String, SafegramTranslatorError>) -> Void) {
        let parts = SafegramTranslator.splitWhitespace(text)
        if parts.core.isEmpty {
            completion(.success(text))
            return
        }
        let key = SafegramTranslator.cacheKey(sourceLanguage: sl, targetLanguage: tl, text: parts.core)
        if let cached = self.cachedTranslation(forKey: key) {
            completion(.success(parts.leading + cached + parts.trailing))
            return
        }
        if let error = self.backoffErrorIfActive() {
            completion(.failure(error))
            return
        }
        self.translateCore(parts.core, key: key, sl: sl, tl: tl, completion: { result in
            switch result {
            case let .success(translated):
                completion(.success(parts.leading + translated + parts.trailing))
            case let .failure(error):
                completion(.failure(error))
            }
        })
    }

    private func translateBatchOnQueue(_ texts: [String], sl: String, tl: String, completion: @escaping (Result<[String], SafegramTranslatorError>) -> Void) {
        let state = BatchState(results: Array(repeating: nil, count: texts.count))
        var pending: [PendingItem] = []
        for (index, text) in texts.enumerated() {
            let parts = SafegramTranslator.splitWhitespace(text)
            if parts.core.isEmpty {
                state.results[index] = text
                continue
            }
            let key = SafegramTranslator.cacheKey(sourceLanguage: sl, targetLanguage: tl, text: parts.core)
            if let cached = self.cachedTranslation(forKey: key) {
                state.results[index] = parts.leading + cached + parts.trailing
            } else {
                pending.append(PendingItem(index: index, parts: parts, key: key))
            }
        }
        if pending.isEmpty {
            completion(.success(state.results.map { $0 ?? "" }))
            return
        }
        if let error = self.backoffErrorIfActive() {
            completion(.failure(error))
            return
        }
        let groups = SafegramTranslator.batchGroups(pending.map { $0.parts.core }, maxEncodedLength: SafegramTranslator.maxEncodedQueryLength, maxItemCount: SafegramTranslator.maxBatchGroupItemCount)
        let groupItems = groups.map { group in group.map { pending[$0] } }
        self.processBatchGroups(groupItems, groupIndex: 0, state: state, sl: sl, tl: tl, completion: { error in
            if let error = error {
                completion(.failure(error))
            } else {
                completion(.success(state.results.map { $0 ?? "" }))
            }
        })
    }

    private func processBatchGroups(_ groups: [[PendingItem]], groupIndex: Int, state: BatchState, sl: String, tl: String, completion: @escaping (SafegramTranslatorError?) -> Void) {
        if groupIndex >= groups.count {
            completion(nil)
            return
        }
        let next: (SafegramTranslatorError?) -> Void = { error in
            if let error = error {
                completion(error)
            } else {
                self.processBatchGroups(groups, groupIndex: groupIndex + 1, state: state, sl: sl, tl: tl, completion: completion)
            }
        }
        let group = groups[groupIndex]
        if group.count == 1 {
            self.translatePendingItems(group, itemIndex: 0, state: state, sl: sl, tl: tl, completion: next)
            return
        }
        let joined = group.map { $0.parts.core }.joined(separator: "\n")
        self.fetchChunk(joined, sl: sl, tl: tl, completion: { result in
            switch result {
            case let .success(translated):
                if let lines = SafegramTranslator.splitBatchResult(translated, expectedCount: group.count) {
                    for (item, line) in zip(group, lines) {
                        self.storeTranslation(line, forKey: item.key)
                        state.results[item.index] = item.parts.leading + line + item.parts.trailing
                    }
                    next(nil)
                } else {
                    // The service merged or split lines: translate each item alone.
                    self.translatePendingItems(group, itemIndex: 0, state: state, sl: sl, tl: tl, completion: next)
                }
            case let .failure(error):
                next(error)
            }
        })
    }

    private func translatePendingItems(_ items: [PendingItem], itemIndex: Int, state: BatchState, sl: String, tl: String, completion: @escaping (SafegramTranslatorError?) -> Void) {
        if itemIndex >= items.count {
            completion(nil)
            return
        }
        let item = items[itemIndex]
        self.translateCore(item.parts.core, key: item.key, sl: sl, tl: tl, completion: { result in
            switch result {
            case let .success(translated):
                state.results[item.index] = item.parts.leading + translated + item.parts.trailing
                self.translatePendingItems(items, itemIndex: itemIndex + 1, state: state, sl: sl, tl: tl, completion: completion)
            case let .failure(error):
                completion(error)
            }
        })
    }

    /// Translates a text without leading/trailing whitespace, in as many requests as it needs, and caches the result.
    private func translateCore(_ core: String, key: String, sl: String, tl: String, completion: @escaping (Result<String, SafegramTranslatorError>) -> Void) {
        let chunks = SafegramTranslator.splitIntoChunks(core, maxEncodedLength: SafegramTranslator.maxEncodedQueryLength)
        self.fetchChunks(chunks, index: 0, sl: sl, tl: tl, accumulated: "", completion: { result in
            if case let .success(translated) = result {
                self.storeTranslation(translated, forKey: key)
            }
            completion(result)
        })
    }

    private func fetchChunks(_ chunks: [String], index: Int, sl: String, tl: String, accumulated: String, completion: @escaping (Result<String, SafegramTranslatorError>) -> Void) {
        if index >= chunks.count {
            completion(.success(accumulated))
            return
        }
        self.fetchChunk(chunks[index], sl: sl, tl: tl, completion: { result in
            switch result {
            case let .success(translated):
                self.fetchChunks(chunks, index: index + 1, sl: sl, tl: tl, accumulated: accumulated + translated, completion: completion)
            case let .failure(error):
                completion(.failure(error))
            }
        })
    }

    /// One request. The chunk's leading and trailing whitespace (the newline or space it was split after) is kept
    /// around the translation, since the service drops it.
    private func fetchChunk(_ chunk: String, sl: String, tl: String, completion: @escaping (Result<String, SafegramTranslatorError>) -> Void) {
        let parts = SafegramTranslator.splitWhitespace(chunk)
        if parts.core.isEmpty {
            completion(.success(chunk))
            return
        }
        if let error = self.backoffErrorIfActive() {
            completion(.failure(error))
            return
        }
        guard let url = SafegramTranslator.requestURL(text: parts.core, sourceLanguage: sl, targetLanguage: tl) else {
            completion(.failure(.invalidResponse))
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: SafegramTranslator.requestTimeout)
        request.httpMethod = "GET"
        request.setValue(SafegramTranslator.userAgent, forHTTPHeaderField: "User-Agent")
        let task = self.session.dataTask(with: request, completionHandler: { data, response, error in
            self.queue.async {
                if error != nil {
                    completion(.failure(.network))
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    completion(.failure(.network))
                    return
                }
                switch httpResponse.statusCode {
                case 200:
                    guard let data = data, let parsed = SafegramTranslator.parseResponse(data), !parsed.text.isEmpty else {
                        completion(.failure(.invalidResponse))
                        return
                    }
                    self.resetBackoff()
                    completion(.success(parts.leading + parsed.text + parts.trailing))
                case 429, 503:
                    self.enterBackoff()
                    completion(.failure(.rateLimited))
                case 400:
                    completion(.failure(.unsupported))
                default:
                    completion(.failure(.network))
                }
            }
        })
        task.resume()
    }

    /// Seconds left in the current rate-limit backoff window (0 when requests are allowed). Must not be called on the
    /// translator's own queue (completions run on the main queue, so calling it from them is fine).
    public func rateLimitRemainingSeconds() -> TimeInterval {
        return self.queue.sync {
            guard let backoffUntil = self.backoffUntil else {
                return 0
            }
            return max(0, backoffUntil.timeIntervalSinceNow)
        }
    }

    // MARK: - Backoff (on `queue`)

    private func backoffErrorIfActive() -> SafegramTranslatorError? {
        if let backoffUntil = self.backoffUntil {
            if Date() < backoffUntil {
                return .rateLimited
            }
            self.backoffUntil = nil
        }
        return nil
    }

    private func enterBackoff() {
        let now = Date()
        if let backoffUntil = self.backoffUntil, backoffUntil > now {
            // Requests already in flight when the window opened do not lengthen it.
            return
        }
        self.backoffUntil = now.addingTimeInterval(self.nextBackoffInterval)
        self.nextBackoffInterval = SafegramTranslator.nextBackoffInterval(after: self.nextBackoffInterval)
    }

    private func resetBackoff() {
        self.backoffUntil = nil
        self.nextBackoffInterval = SafegramTranslator.initialBackoffInterval
    }

    // MARK: - Cache (on `queue`)

    private func cachedTranslation(forKey key: String) -> String? {
        if let value = self.memoryCache.object(forKey: key as NSString) {
            return value as String
        }
        self.loadDiskCacheIfNeeded()
        if var entry = self.diskEntries[key] {
            entry.t = Date().timeIntervalSince1970
            self.diskEntries[key] = entry
            self.memoryCache.setObject(entry.v as NSString, forKey: key as NSString)
            self.scheduleDiskSave()
            return entry.v
        }
        return nil
    }

    private func storeTranslation(_ value: String, forKey key: String) {
        self.memoryCache.setObject(value as NSString, forKey: key as NSString)
        guard value.count <= SafegramTranslator.maxDiskCachedTextLength else {
            return
        }
        self.loadDiskCacheIfNeeded()
        self.diskEntries[key] = DiskEntry(v: value, t: Date().timeIntervalSince1970)
        if self.diskEntries.count > SafegramTranslator.diskCacheCapacity {
            let timestamps = self.diskEntries.mapValues { $0.t }
            for evictedKey in SafegramTranslator.keysToEvict(timestamps: timestamps, capacity: SafegramTranslator.diskCacheCapacity) {
                self.diskEntries.removeValue(forKey: evictedKey)
            }
        }
        self.scheduleDiskSave()
    }

    private func loadDiskCacheIfNeeded() {
        if self.isDiskCacheLoaded {
            return
        }
        self.isDiskCacheLoaded = true
        guard let cacheFileURL = self.cacheFileURL, let data = try? Data(contentsOf: cacheFileURL) else {
            return
        }
        if let entries = try? JSONDecoder().decode([String: DiskEntry].self, from: data) {
            self.diskEntries = entries
        }
    }

    private func scheduleDiskSave() {
        guard self.cacheFileURL != nil, !self.isDiskSaveScheduled else {
            return
        }
        self.isDiskSaveScheduled = true
        self.queue.asyncAfter(deadline: .now() + 3.0, execute: {
            self.isDiskSaveScheduled = false
            guard let cacheFileURL = self.cacheFileURL, let data = try? JSONEncoder().encode(self.diskEntries) else {
                return
            }
            try? data.write(to: cacheFileURL, options: [.atomic])
        })
    }

    static func defaultCacheFileURL() -> URL? {
        guard let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return directory.appendingPathComponent("SafegramTranslatorCache.json")
    }

    // MARK: - Pure helpers (internal for tests)

    static var userAgent: String {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
        return "Safegram/\(version) (iOS)"
    }

    static func percentEncode(_ string: String) -> String {
        return string.addingPercentEncoding(withAllowedCharacters: SafegramTranslator.queryAllowedCharacters) ?? ""
    }

    static func requestURL(text: String, sourceLanguage: String, targetLanguage: String) -> URL? {
        let string = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=\(percentEncode(sourceLanguage))&tl=\(percentEncode(targetLanguage))&dt=t&q=\(percentEncode(text))"
        return URL(string: string)
    }

    static func cacheKey(sourceLanguage: String, targetLanguage: String, text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(sourceLanguage)|\(targetLanguage)|\(hex)"
    }

    /// A language code as the service takes it: lowercased, without region or script ("pt-BR" → "pt"), without
    /// Telegram's "-raw" suffix, "nb" → "no". Nil for an empty, "und" or "auto" code.
    static func normalizedLanguageCode(_ code: String) -> String? {
        var code = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if code.hasSuffix("-raw") {
            code = String(code.dropLast(4))
        }
        if let separator = code.firstIndex(where: { $0 == "-" || $0 == "_" }) {
            code = String(code[..<separator])
        }
        if code.isEmpty || code == "und" || code == "auto" {
            return nil
        }
        if code == "nb" {
            code = "no"
        }
        return code
    }

    static func normalizedSourceLanguage(_ code: String?) -> String {
        guard let code = code, let normalized = normalizedLanguageCode(code) else {
            return "auto"
        }
        return normalized
    }

    /// The target language; an empty or unknown one is the app's language, else Uzbek (as on Android).
    static func normalizedTargetLanguage(_ code: String) -> String {
        if let normalized = normalizedLanguageCode(code) {
            return normalized
        }
        return normalizedLanguageCode(SafegramConfig.currentAppLanguage()) ?? "uz"
    }

    /// The service's answer: `[[["translated","original",...],...],null,"detectedSource",...]`. The translation is
    /// element [0][i][0] of every segment, concatenated.
    static func parseResponse(_ data: Data) -> ParsedResponse? {
        guard let root = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [Any], let segments = root.first as? [Any] else {
            return nil
        }
        var text = ""
        for segment in segments {
            if let segmentParts = segment as? [Any], let piece = segmentParts.first as? String {
                text += piece
            }
        }
        var detectedSourceLanguage: String?
        if root.count > 2, let language = root[2] as? String, !language.isEmpty {
            detectedSourceLanguage = language
        }
        return ParsedResponse(text: text, detectedSourceLanguage: detectedSourceLanguage)
    }

    static func splitWhitespace(_ text: String) -> WhitespaceParts {
        guard let first = text.firstIndex(where: { !$0.isWhitespace }), let last = text.lastIndex(where: { !$0.isWhitespace }) else {
            return WhitespaceParts(leading: text, core: "", trailing: "")
        }
        return WhitespaceParts(
            leading: String(text[..<first]),
            core: String(text[first ... last]),
            trailing: String(text[text.index(after: last)...])
        )
    }

    static func encodedLength(of character: Character) -> Int {
        return percentEncode(String(character)).count
    }

    /// Splits `text` into pieces whose percent-encoded length is at most `maxEncodedLength`, each ending after the last
    /// newline that fits (else the last space, else wherever the limit falls), as Android's `TranslateAlert2.cut`.
    /// The pieces joined give `text` back.
    static func splitIntoChunks(_ text: String, maxEncodedLength: Int) -> [String] {
        var result: [String] = []
        var remaining = Substring(text)
        while !remaining.isEmpty {
            var length = 0
            var end = remaining.startIndex
            var index = remaining.startIndex
            while index < remaining.endIndex {
                let characterLength = encodedLength(of: remaining[index])
                if length + characterLength > maxEncodedLength {
                    break
                }
                length += characterLength
                index = remaining.index(after: index)
                end = index
            }
            if end == remaining.endIndex {
                result.append(String(remaining))
                break
            }
            if end == remaining.startIndex {
                // A single character longer than the limit: send it alone.
                end = remaining.index(after: remaining.startIndex)
            }
            let window = remaining[remaining.startIndex ..< end]
            var splitEnd = end
            if let newline = window.lastIndex(of: "\n") {
                splitEnd = window.index(after: newline)
            } else if let space = window.lastIndex(of: " ") {
                splitEnd = window.index(after: space)
            }
            result.append(String(remaining[remaining.startIndex ..< splitEnd]))
            remaining = remaining[splitEnd...]
        }
        return result
    }

    /// Groups of indices into `texts` that go out as one request each, joined with "\n": consecutive texts without a
    /// newline of their own, while the joined text stays within `maxEncodedLength`. A text with a newline, or too
    /// long to share a request, is a group of its own.
    static func batchGroups(_ texts: [String], maxEncodedLength: Int, maxItemCount: Int) -> [[Int]] {
        let separatorLength = percentEncode("\n").count
        var groups: [[Int]] = []
        var current: [Int] = []
        var currentLength = 0
        for (index, text) in texts.enumerated() {
            let length = percentEncode(text).count
            if text.contains("\n") || length > maxEncodedLength {
                if !current.isEmpty {
                    groups.append(current)
                    current = []
                    currentLength = 0
                }
                groups.append([index])
                continue
            }
            let addedLength = current.isEmpty ? length : separatorLength + length
            if !current.isEmpty && (currentLength + addedLength > maxEncodedLength || current.count >= maxItemCount) {
                groups.append(current)
                current = [index]
                currentLength = length
            } else {
                current.append(index)
                currentLength += addedLength
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }
        return groups
    }

    /// The lines of a joined batch's translation, or nil when they do not match the batch item for item.
    static func splitBatchResult(_ translated: String, expectedCount: Int) -> [String]? {
        let lines = translated.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if lines.count != expectedCount || lines.contains(where: { $0.isEmpty }) {
            return nil
        }
        return lines
    }

    static func nextBackoffInterval(after interval: TimeInterval) -> TimeInterval {
        return min(interval * 2.0, maxBackoffInterval)
    }

    /// The least recently used keys to drop so that `capacity` entries remain.
    static func keysToEvict(timestamps: [String: TimeInterval], capacity: Int) -> [String] {
        let excess = timestamps.count - capacity
        if excess <= 0 {
            return []
        }
        let sorted = timestamps.sorted(by: { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value < rhs.value
            }
            return lhs.key < rhs.key
        })
        return sorted.prefix(excess).map { $0.key }
    }
}
