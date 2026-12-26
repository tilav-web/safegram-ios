import XCTest
@testable import SafegramCore

/// The same cases as Android's `AlphabetTest`.
final class SafegramAlphabetTests: XCTestCase {
    private func cyrillic(_ expected: String, _ text: String, line: UInt = #line) {
        XCTAssertEqual(SafegramAlphabet.cyrillic.convert(text)?.text ?? text, expected, line: line)
    }

    private func latin(_ expected: String, _ text: String, line: UInt = #line) {
        XCTAssertEqual(SafegramAlphabet.latin.convert(text)?.text ?? text, expected, line: line)
    }

    func testLatinToCyrillic() {
        cyrillic("Эртага соат 9 да келаман", "Ertaga soat 9 da kelaman")
        cyrillic("Ўзбекистон, Ғафур, йўқ, йўл", "O'zbekiston, G‘afur, yoʻq, yo`l")
        cyrillic("чой ичдим, шаҳар, Чорсу", "choy ichdim, shahar, Chorsu")
        cyrillic("ёмғир, юлдуз, яхши, ер, дунёга", "yomg'ir, yulduz, yaxshi, yer, dunyoga")
        cyrillic("маъно, санъат, яъни, Исҳоқ", "ma'no, san’at, ya'ni, Is'hoq")
        cyrillic("поэма, аэропорт, эшик, мен", "poema, aeroport, eshik, men")
        cyrillic("ШАҲАР Шаҳар ЎЗБЕК ЯНГИ", "SHAHAR Shahar O'ZBEK YANGI")
        cyrillic("конституция, акция, конференция, пенсия", "konstitutsiya, aksiya, konferensiya, pensiya")
        cyrillic("кетса, айтсин", "ketsa, aytsin")
        cyrillic("объектда, Компьютерим, сентябрь, 5-сентябрда", "obyektda, Kompyuterim, sentabr, 5-sentabrda")
    }

    func testEveryLanguageIsConverted() {
        cyrillic("Ҳелло", "Hello")
        latin("Privet, kak dela?", "Привет, как дела?")
    }

    func testCyrillicToLatin() {
        latin("Ertaga soat 9 da kelaman", "Эртага соат 9 да келаман")
        latin("O‘zbekiston, G‘afur, yo‘q", "Ўзбекистон, Ғафур, йўқ")
        latin("ma’no, Is’hoq, obyekt, kompyuter", "маъно, Исҳоқ, объект, компьютер")
        latin("konstitutsiya, aksiya, sirk", "конституция, акция, цирк")
        latin("Yer, yer, dunyoga, bulyon, sentabrda", "Ер, ер, дунёга, бульон, сентябрда")
        latin("SHAHAR Shahar", "ШАҲАР Шаҳар")
    }

    func testLinksNamesAndCodesStay() {
        cyrillic("Пулни @ali_uz га юбор, click.uz орқали", "Pulni @ali_uz ga yubor, click.uz orqali")
        cyrillic("https://t.me/abc (www.kun.uz) #yangilik /start a.b@mail.ru", "https://t.me/abc (www.kun.uz) #yangilik /start a.b@mail.ru")
        cyrillic("код AB12, A4 қоғоз, 5та", "kod AB12, A4 qog'oz, 5ta")
        cyrillic("келдим.Кейин кетдим", "keldim.Keyin ketdim")
    }

    func testKeptCharactersStay() {
        XCTAssertEqual(SafegramAlphabet.cyrillic.convert("salom code salom", keep: [6 ..< 10])?.text, "салом code салом")
        // A range outside the text is cut, not a crash.
        XCTAssertEqual(SafegramAlphabet.cyrillic.convert("salom", keep: [3 ..< 100])?.text, "салom")
    }

    func testNothingToChange() {
        XCTAssertNil(SafegramAlphabet.cyrillic.convert("Салом, 123 😀"))
        XCTAssertNil(SafegramAlphabet.latin.convert("Salom, 123 😀"))
        XCTAssertNil(SafegramAlphabet.original.convert("Salom"))
        XCTAssertNil(SafegramAlphabet.cyrillic.convert(""))
        XCTAssertNil(SafegramAlphabet.cyrillic.convert("https://t.me/abc"))
    }

    func testOffsets() throws {
        let source = "😀 choy, shahar o'zi"
        let drawn = try XCTUnwrap(SafegramAlphabet.cyrillic.convert(source))
        XCTAssertEqual(drawn.text, "😀 чой, шаҳар ўзи")
        let original = (source as NSString).range(of: "shahar")
        let converted = (drawn.text as NSString).range(of: "шаҳар")
        XCTAssertEqual(drawn.drawnOffset(original.location), converted.location)
        XCTAssertEqual(drawn.drawnOffset(NSMaxRange(original)), NSMaxRange(converted))
        XCTAssertEqual(drawn.originalRange(converted.location ..< NSMaxRange(converted)), original.location ..< NSMaxRange(original))
        XCTAssertEqual(drawn.originalRange(0 ..< drawn.text.utf16.count), 0 ..< source.utf16.count)
    }

    func testOffsetsOfExpandedAndDroppedLetters() throws {
        let drawn = try XCTUnwrap(SafegramAlphabet.latin.convert("июль шаҳар"))
        XCTAssertEqual(drawn.text, "iyul shahar")
        XCTAssertEqual(drawn.originalRange(0 ..< 4), 0 ..< 4)
        // Half of "sh" selected: the whole letter.
        XCTAssertEqual(drawn.originalRange(5 ..< 6), 5 ..< 6)
    }

    func testOffsetsNeverGoBackOrOutside() {
        let texts = ["obyekt sentabr 'salom' o' g'", "Ъ ь Щукин объект Исҳоқ", "'", "o'", "s'h", "y", "@", ".uz", "ts", "a'"]
        for text in texts {
            for alphabet in [SafegramAlphabet.cyrillic, .latin] {
                guard let drawn = alphabet.convert(text) else {
                    continue
                }
                let count = text.utf16.count
                let drawnCount = drawn.text.utf16.count
                var last = 0
                for i in 0 ... count {
                    XCTAssertGreaterThanOrEqual(drawn.drawnOffset(i), last, text)
                    XCTAssertLessThanOrEqual(drawn.drawnOffset(i), drawnCount, text)
                    last = drawn.drawnOffset(i)
                }
                for from in 0 ... drawnCount {
                    for to in from ... drawnCount {
                        let range = drawn.originalRange(from ..< to)
                        XCTAssertTrue(range.lowerBound >= 0 && range.upperBound <= count, text)
                    }
                }
            }
        }
    }

    func testOriginals() {
        let originals = SafegramAlphabetOriginals()
        let id = SafegramAlphabetOriginals.Id(peerId: 1, namespace: 0, id: 2)
        XCTAssertFalse(originals.contains(id))
        originals.set(id, original: true)
        XCTAssertTrue(originals.contains(id))
        originals.set(id, original: false)
        XCTAssertFalse(originals.contains(id))
    }
}
