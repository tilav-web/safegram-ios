import Foundation

/// Shows a text in the Uzbek Cyrillic or Latin alphabet, letter by letter. The language is not detected: every text is
/// converted, whatever it is written in (the user asked for that; the original stays one tap away).
/// One pass over the text, no regular expressions. Links, @names, #tags, /commands, e-mails and codes such as "AB12"
/// are left as they are. The rules are those of Android's `org.telegram.safegram.core.Alphabet`: change both together.
/// All offsets are UTF-16, as those of message entities and `NSRange`.
public enum SafegramAlphabet: Int {
    case original = 0
    case cyrillic = 1
    case latin = 2

    /// A converted text, with where each character of the original went.
    public struct Drawn {
        public let original: String
        public let text: String
        public let alphabet: SafegramAlphabet
        // starts[i]: the offset in `text` of what original character i became; the last one is the length of `text`.
        private let starts: [Int]

        fileprivate init(original: String, text: String, alphabet: SafegramAlphabet, starts: [Int]) {
            self.original = original
            self.text = text
            self.alphabet = alphabet
            self.starts = starts
        }

        /// An offset in the original text, in the drawn one.
        public func drawnOffset(_ originalOffset: Int) -> Int {
            return self.starts[max(0, min(originalOffset, self.starts.count - 1))]
        }

        /// The original range of a selection in the drawn text. A letter selected in part counts whole.
        public func originalRange(_ range: Range<Int>) -> Range<Int> {
            // The last original character that starts at or before the selection's start.
            let lower = max(0, self.firstIndex(startingAfter: range.lowerBound) - 1)
            // The first one that starts at or after its end; characters that left nothing behind ("ь") belong to the
            // selection before them.
            let after = self.firstIndex(startingAfter: range.upperBound)
            let upper: Int
            if after > 0 && self.starts[after - 1] == range.upperBound {
                upper = after - 1
            } else {
                upper = min(self.starts.count - 1, after)
            }
            return lower ..< max(lower, upper)
        }

        private func firstIndex(startingAfter offset: Int) -> Int {
            var low = 0
            var high = self.starts.count
            while low < high {
                let middle = (low + high) / 2
                if self.starts[middle] <= offset {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }
    }

    /// `keep`: ranges to leave alone (links, code). Nil when there is nothing to change.
    public func convert(_ text: String, keep: [Range<Int>] = []) -> Drawn? {
        guard self != .original else {
            return nil
        }
        let source = Array(text.utf16)
        let isCyrillicTarget = self == .cyrillic
        guard source.contains(where: { isCyrillicTarget ? isLatin($0) : ($0 >= 0x0400 && $0 <= 0x04FF) }) else {
            return nil
        }
        var kept: [Bool] = []
        if !keep.isEmpty {
            kept = Array(repeating: false, count: source.count)
            for range in keep {
                let lower = max(0, min(range.lowerBound, source.count))
                let upper = max(lower, min(range.upperBound, source.count))
                for i in lower ..< upper {
                    kept[i] = true
                }
            }
        }

        var converter = SafegramAlphabetConverter(source: source)
        var changed = false
        var i = 0
        while i < source.count {
            if isWhitespace(source[i]) {
                converter.copy(i)
                i += 1
                continue
            }
            var end = i
            while end < source.count && !isWhitespace(source[end]) {
                end += 1
            }
            if isToken(source, from: i, to: end) {
                while i < end {
                    converter.copy(i)
                    i += 1
                }
                continue
            }
            while i < end {
                if !kept.isEmpty && kept[i] {
                    converter.copy(i)
                    i += 1
                    continue
                }
                var limit = end
                if !kept.isEmpty {
                    limit = i
                    while limit < end && !kept[limit] {
                        limit += 1
                    }
                }
                let used = isCyrillicTarget ? converter.cyrillic(i, limit) : converter.latin(i, limit)
                if used > 0 {
                    changed = true
                    i += used
                } else {
                    converter.copy(i)
                    i += 1
                }
            }
        }
        guard changed else {
            return nil
        }
        return Drawn(original: text, text: String(decoding: converter.out, as: UTF16.self), alphabet: self, starts: converter.starts + [converter.out.count])
    }
}

/// Messages the user asked to see in their own alphabet ("Show Original"). Kept until the app is closed.
/// Read while messages are laid out, on any thread.
public final class SafegramAlphabetOriginals {
    public struct Id: Hashable {
        let peerId: Int64
        let namespace: Int32
        let id: Int32

        public init(peerId: Int64, namespace: Int32, id: Int32) {
            self.peerId = peerId
            self.namespace = namespace
            self.id = id
        }
    }

    public static let shared = SafegramAlphabetOriginals()

    private let lock = NSLock()
    private var ids = Set<Id>()

    public init() {
    }

    public func contains(_ id: Id) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.ids.contains(id)
    }

    public func set(_ id: Id, original: Bool) {
        self.lock.lock()
        defer { self.lock.unlock() }
        if original {
            self.ids.insert(id)
        } else {
            self.ids.remove(id)
        }
    }
}

// MARK: - Letters

private struct SafegramAlphabetWord {
    let from: [UInt16]
    let to: [UInt16]
    /// When the word ends right after the stem.
    let whole: [UInt16]

    init(_ from: String, _ to: String, whole: String? = nil) {
        self.from = Array(from.utf16)
        self.to = Array(to.utf16)
        self.whole = Array((whole ?? to).utf16)
    }
}

// Only words that the letter rules get wrong.
private let wordsToCyrillic: [SafegramAlphabetWord] = [
    SafegramAlphabetWord("obyekt", "объект"), SafegramAlphabetWord("subyekt", "субъект"),
    SafegramAlphabetWord("kompyuter", "компьютер"), SafegramAlphabetWord("albom", "альбом"),
    SafegramAlphabetWord("bulyon", "бульон"), SafegramAlphabetWord("sement", "цемент"),
    SafegramAlphabetWord("konsert", "концерт"), SafegramAlphabetWord("ofitser", "офицер"),
    SafegramAlphabetWord("protsent", "процент"), SafegramAlphabetWord("protsess", "процесс"),
    SafegramAlphabetWord("litsenziya", "лицензия"),
    SafegramAlphabetWord("yanvar", "январ", whole: "январь"), SafegramAlphabetWord("fevral", "феврал", whole: "февраль"),
    SafegramAlphabetWord("aprel", "апрел", whole: "апрель"), SafegramAlphabetWord("iyun", "июн", whole: "июнь"),
    SafegramAlphabetWord("iyul", "июл", whole: "июль"), SafegramAlphabetWord("sentabr", "сентябр", whole: "сентябрь"),
    SafegramAlphabetWord("oktabr", "октябр", whole: "октябрь"), SafegramAlphabetWord("noyabr", "ноябр", whole: "ноябрь"),
    SafegramAlphabetWord("dekabr", "декабр", whole: "декабрь")
]

private let wordsToLatin: [SafegramAlphabetWord] = [
    SafegramAlphabetWord("сентябр", "sentabr"), SafegramAlphabetWord("октябр", "oktabr")
]

/// a..z
private let cyrillicLetters: [UInt16] = Array("абкдефгҳижклмнопқрстуввхйз".utf16)

/// The domains Telegram users meet most; a full stop without a space ("keldim.Keyin") must not look like a link.
private let topDomains: [[UInt16]] = [
    "uz", "com", "ru", "net", "org", "me", "io", "info", "app", "dev", "kz", "kg", "tj", "tm", "tr", "biz",
    "pro", "xyz", "online", "site", "shop", "store", "club", "tv", "co", "uk", "de", "us", "ai", "link", "gov", "edu"
].map { Array($0.utf16) }

private func code(_ scalar: Unicode.Scalar) -> UInt16 {
    return UInt16(truncatingIfNeeded: scalar.value)
}

private let pensionStem: [UInt16] = Array("pen".utf16)

private struct SafegramAlphabetConverter {
    let source: [UInt16]
    var out: [UInt16] = []
    var starts: [Int] = []

    init(source: [UInt16]) {
        self.source = source
        self.out.reserveCapacity(source.count + source.count / 8 + 8)
        self.starts.reserveCapacity(source.count + 1)
    }

    mutating func copy(_ i: Int) {
        self.starts.append(self.out.count)
        self.out.append(self.source[i])
    }

    private func lower(_ i: Int, _ end: Int) -> UInt16 {
        return i >= 0 && i < end ? lowercase(self.source[i]) : 0
    }

    /// Latin -> Cyrillic: appends what the letters at `i` become, returns how many original characters it used.
    mutating func cyrillic(_ i: Int, _ end: Int) -> Int {
        let c = self.source[i]
        guard isLatin(c) else {
            if isApostrophe(c) && i > 0 && i + 1 < end && isLatin(self.source[i - 1]) && isLatin(self.source[i + 1]) {
                self.starts.append(self.out.count)
                // Is'hoq: the mark only keeps s and h apart.
                if self.lower(i - 1, end) != code("s") || self.lower(i + 1, end) != code("h") {
                    self.out.append(self.isUpperWord(i, end) ? code("Ъ") : code("ъ"))
                }
                return 1
            }
            return 0
        }
        let wordStart = i == 0 || !isWordCharacter(self.source[i - 1])
        if wordStart, let used = self.putKnownWord(wordsToCyrillic, i, end) {
            return used
        }
        let l = lowercase(c)
        let next = self.lower(i + 1, end)
        let next2 = self.lower(i + 2, end)
        let next3 = self.lower(i + 3, end)
        let upper = isUppercase(c)
        switch l {
        case code("o"):
            return isApostrophe(next) ? self.put(2, code("ў"), upper) : self.put(1, code("о"), upper)
        case code("g"):
            return isApostrophe(next) ? self.put(2, code("ғ"), upper) : self.put(1, code("г"), upper)
        case code("s"):
            if next == code("h") {
                return self.put(2, code("ш"), upper)
            }
            // aksiya, korrupsiya, konferensiya; but pensiya
            if next == code("i") && next2 == code("y") && next3 == code("a") && i > 1 {
                let previous = self.lower(i - 1, end)
                if previous == code("k") || previous == code("p") || (previous == code("n") && !self.matches(pensionStem, at: i - 3, end: end)) {
                    return self.put(1, code("ц"), upper)
                }
            }
            return self.put(1, code("с"), upper)
        case code("t"):
            // konstitutsiya, natsional; but ketsa, aytsin
            if next == code("s") && next2 == code("i") && (next3 == code("y") || next3 == code("o")) {
                return self.put(2, code("ц"), upper)
            }
            return self.put(1, code("т"), upper)
        case code("c"):
            if next == code("h") {
                return self.put(2, code("ч"), upper)
            }
            let isSoft = next == code("e") || next == code("i") || next == code("y")
            return self.put(1, isSoft ? code("с") : code("к"), upper)
        case code("y"):
            if next == code("o") && !isApostrophe(next2) {
                return self.put(2, code("ё"), upper)
            } else if next == code("u") {
                return self.put(2, code("ю"), upper)
            } else if next == code("a") {
                return self.put(2, code("я"), upper)
            } else if next == code("e") {
                return self.put(2, code("е"), upper)
            }
            return self.put(1, code("й"), upper)
        case code("e"):
            let isOpen = wordStart || isLatinVowel(self.lower(i - 1, end))
            return self.put(1, isOpen ? code("э") : code("е"), upper)
        default:
            return self.put(1, cyrillicLetters[Int(l - code("a"))], upper)
        }
    }

    /// Cyrillic -> Latin.
    mutating func latin(_ i: Int, _ end: Int) -> Int {
        let c = self.source[i]
        let l = lowercase(c)
        guard isUzbekCyrillic(l) else {
            return 0
        }
        let previous: UInt16 = i > 0 ? lowercase(self.source[i - 1]) : 0
        let next = self.lower(i + 1, end)
        let wordStart = !isUzbekCyrillic(previous)
        if wordStart, let used = self.putKnownWord(wordsToLatin, i, end) {
            return used
        }
        let hard = code("ъ")
        let soft = code("ь")
        let to: String
        switch l {
        case code("а"): to = "a"
        case code("б"): to = "b"
        case code("в"): to = "v"
        case code("г"): to = "g"
        case code("д"): to = "d"
        case code("е"): to = wordStart || isCyrillicVowel(previous) || previous == hard || previous == soft ? "ye" : "e"
        case code("ё"): to = "yo"
        case code("ж"): to = "j"
        case code("з"): to = "z"
        case code("и"): to = "i"
        case code("й"): to = "y"
        case code("к"): to = "k"
        case code("л"): to = "l"
        case code("м"): to = "m"
        case code("н"): to = "n"
        case code("о"): to = previous == soft ? "yo" : "o"
        case code("п"): to = "p"
        case code("р"): to = "r"
        case code("с"): to = next == code("ҳ") ? "s\u{2019}" : "s"
        case code("т"): to = "t"
        case code("у"): to = "u"
        case code("ф"): to = "f"
        case code("х"): to = "x"
        case code("ц"): to = isCyrillicVowel(previous) ? "ts" : "s"
        case code("ч"): to = "ch"
        case code("ш"), code("щ"): to = "sh"
        case hard: to = next == code("е") || next == code("ё") || next == code("ю") || next == code("я") ? "" : "\u{2019}"
        case code("ы"): to = "i"
        case soft: to = ""
        case code("э"): to = "e"
        case code("ю"): to = "yu"
        case code("я"): to = "ya"
        case code("ў"): to = "o\u{2018}"
        case code("қ"): to = "q"
        case code("ғ"): to = "g\u{2018}"
        case code("ҳ"): to = "h"
        default: return 0
        }
        self.starts.append(self.out.count)
        let letters = Array(to.utf16)
        let upper = isUppercase(c)
        let all = upper && letters.count > 1 && self.isUpperWord(i, end)
        for (index, letter) in letters.enumerated() {
            self.out.append(all || (upper && index == 0) ? uppercase(letter) : letter)
        }
        return 1
    }

    private mutating func put(_ used: Int, _ to: UInt16, _ upper: Bool) -> Int {
        self.starts.append(self.out.count)
        self.out.append(upper ? uppercase(to) : to)
        for _ in 1 ..< max(1, used) {
            self.starts.append(self.out.count)
        }
        return used
    }

    private func matches(_ word: [UInt16], at i: Int, end: Int) -> Bool {
        guard i >= 0, i + word.count <= end else {
            return false
        }
        for index in 0 ..< word.count where lowercase(self.source[i + index]) != word[index] {
            return false
        }
        return true
    }

    private mutating func putKnownWord(_ words: [SafegramAlphabetWord], _ i: Int, _ end: Int) -> Int? {
        for word in words where self.matches(word.from, at: i, end: end) {
            let length = word.from.count
            let isWhole = i + length == end || !isWordCharacter(self.source[i + length])
            let to = isWhole ? word.whole : word.to
            let first = isUppercase(self.source[i])
            let all = first && isUppercase(self.source[i + 1])
            let start = self.out.count
            for index in 0 ..< length {
                self.starts.append(start + index * to.count / length)
            }
            for (index, letter) in to.enumerated() {
                self.out.append(all || (first && index == 0) ? uppercase(letter) : letter)
            }
            return length
        }
        return nil
    }

    /// Whether the capital at `i` stands in a word written in capitals: "ШАҲАР", not "Шаҳар".
    private func isUpperWord(_ i: Int, _ end: Int) -> Bool {
        if i + 1 < end && isLetter(self.source[i + 1]) {
            return isUppercase(self.source[i + 1])
        }
        return i > 0 && isUppercase(self.source[i - 1])
    }
}

/// Links, @names, #tags, /commands, e-mails and codes.
private func isToken(_ s: [UInt16], from: Int, to: Int) -> Bool {
    var from = from
    while from < to && isOpening(s[from]) {
        from += 1
    }
    if from == to {
        return false
    }
    let first = s[from]
    if (first == code("@") || first == code("#") || first == code("/") || first == code("$")) && from + 1 < to {
        return true
    }
    var digit = false
    var latinUpper = false
    var otherLetter = false
    for i in from ..< to {
        let c = s[i]
        if c == code("@") && i > from && i + 1 < to {
            return true
        }
        if c == code(":") && i + 2 < to && s[i + 1] == code("/") && s[i + 2] == code("/") {
            return true
        }
        if c == code(".") && i > from && isLatinOrDigit(s[i - 1]) && isTopDomain(s, from: i + 1, to: to) {
            return true
        }
        if isDigit(c) {
            digit = true
        } else if c >= code("A") && c <= code("Z") {
            latinUpper = true
        } else if isLetter(c) || c == code("-") {
            otherLetter = true
        }
    }
    return digit && latinUpper && !otherLetter
}

private func isTopDomain(_ s: [UInt16], from: Int, to: Int) -> Bool {
    var end = from
    while end < to && isLatin(s[end]) {
        end += 1
    }
    if end < to && (isLatinOrDigit(s[end]) || isApostrophe(s[end]) || s[end] == code("-")) {
        return false
    }
    let domain = s[from ..< end].map(lowercase)
    return topDomains.contains(domain)
}

private func isWhitespace(_ c: UInt16) -> Bool {
    return c == 0x20 || (c >= 0x09 && c <= 0x0D) || (c >= 0x2000 && c <= 0x200A && c != 0x2007) || c == 0x2028 || c == 0x2029 || c == 0x205F || c == 0x3000
}

private func isOpening(_ c: UInt16) -> Bool {
    return c == code("(") || c == code("[") || c == code("\"") || c == 0x00AB || c == 0x201C || isApostrophe(c)
}

private func isApostrophe(_ c: UInt16) -> Bool {
    return c == code("'") || c == code("`") || c == 0x00B4 || c == 0x2018 || c == 0x2019 || c == 0x02BB || c == 0x02BC || c == 0x02B9
}

private func isDigit(_ c: UInt16) -> Bool {
    return c >= 0x30 && c <= 0x39
}

private func isLatin(_ c: UInt16) -> Bool {
    return (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A)
}

private func isLatinOrDigit(_ c: UInt16) -> Bool {
    return isLatin(c) || isDigit(c)
}

private func isLetter(_ c: UInt16) -> Bool {
    if isLatin(c) {
        return true
    }
    if c < 0x80 {
        return false
    }
    // Nil for half of a surrogate pair.
    return Unicode.Scalar(c)?.properties.isAlphabetic ?? false
}

private func isWordCharacter(_ c: UInt16) -> Bool {
    return isLetter(c) || isApostrophe(c)
}

private func isLatinVowel(_ c: UInt16) -> Bool {
    return c == 0x61 || c == 0x65 || c == 0x69 || c == 0x6F || c == 0x75
}

/// а...я, ё, ў, қ, ғ, ҳ
private func isUzbekCyrillic(_ lower: UInt16) -> Bool {
    return (lower >= 0x0430 && lower <= 0x044F) || lower == 0x0451 || lower == 0x045E || lower == 0x049B || lower == 0x0493 || lower == 0x04B3
}

private let cyrillicVowels: Set<UInt16> = Set("аоуиэеёюяўы".utf16)

private func isCyrillicVowel(_ c: UInt16) -> Bool {
    return cyrillicVowels.contains(c)
}

private func isUppercase(_ c: UInt16) -> Bool {
    return lowercase(c) != c
}

/// Latin and Uzbek Cyrillic letters; anything else is returned unchanged.
private func lowercase(_ c: UInt16) -> UInt16 {
    switch c {
    case 0x41 ... 0x5A, 0x0410 ... 0x042F:
        return c + 0x20
    case 0x0401, 0x040E:
        return c + 0x50
    case 0x049A, 0x0492, 0x04B2:
        return c + 1
    default:
        return c
    }
}

private func uppercase(_ c: UInt16) -> UInt16 {
    switch c {
    case 0x61 ... 0x7A, 0x0430 ... 0x044F:
        return c - 0x20
    case 0x0451, 0x045E:
        return c - 0x50
    case 0x049B, 0x0493, 0x04B3:
        return c - 1
    default:
        return c
    }
}
