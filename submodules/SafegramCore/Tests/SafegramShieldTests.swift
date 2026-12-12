import XCTest
import CoreGraphics
@testable import SafegramCore

/// Bank cards: Luhn, supported prefixes, card systems, BIN table and finding cards in text.
final class SafegramBankManagerTests: XCTestCase {
    // Luhn-valid numbers per card system (Visa/Mastercard ones are the networks' public test numbers).
    private let uzcardAgrobank = "8600021234567892"
    private let uzcardAsakabank = "8600031234567891"
    private let uzcardUnknownBin = "8600991111222235"
    private let humoNbu = "9860019876543216"
    private let humoTuronbank = "9860241234567899"
    private let uzcardVirtual = "5614000011112221"
    private let uzcardUnionPay = "6262001234567897"
    private let visa = "4111111111111111"
    private let mastercard = "5555555555554444"
    private let mastercard2Series = "2221000012345673"
    private let mastercard2SeriesTop = "2720123456789010"
    private let unionPay = "6200123456789010"

    func testLuhnAcceptsValidNumbersAndRejectsTypos() {
        for card in [uzcardAgrobank, humoNbu, uzcardVirtual, uzcardUnionPay, visa, mastercard, mastercard2Series, unionPay] {
            XCTAssertTrue(SafegramBankManager.isValidLuhn(card), card)
            let last = card.last!.wholeNumberValue!
            let typo = String(card.dropLast()) + String((last + 1) % 10)
            XCTAssertFalse(SafegramBankManager.isValidLuhn(typo), typo)
        }
        XCTAssertFalse(SafegramBankManager.isValidLuhn("411111111111111"))
        XCTAssertFalse(SafegramBankManager.isValidLuhn("41111111111111111"))
        XCTAssertFalse(SafegramBankManager.isValidLuhn("411111111111111a"))
        XCTAssertFalse(SafegramBankManager.isValidLuhn(""))
    }

    func testSupportedPrefixBoundaries() {
        XCTAssertTrue(SafegramBankManager.hasSupportedPrefix(mastercard2Series))
        XCTAssertTrue(SafegramBankManager.hasSupportedPrefix(mastercard2SeriesTop))
        XCTAssertFalse(SafegramBankManager.hasSupportedPrefix("2220123456789015"))
        XCTAssertFalse(SafegramBankManager.hasSupportedPrefix("2721123456789019"))
        XCTAssertTrue(SafegramBankManager.hasSupportedPrefix("5100000000000000"))
        XCTAssertTrue(SafegramBankManager.hasSupportedPrefix("5500000000000000"))
        XCTAssertFalse(SafegramBankManager.hasSupportedPrefix("5018123456789014"))
        XCTAssertFalse(SafegramBankManager.hasSupportedPrefix("5600123456789018"))
        XCTAssertFalse(SafegramBankManager.hasSupportedPrefix("860002123456789"))
    }

    func testPlaceholderCardsWithTenTailZerosAreRejected() {
        // Both are Luhn-valid; only the number of zeros after the first four digits differs.
        XCTAssertTrue(SafegramBankManager.isValidBankCard("8600100000000203"))   // 9 zeros
        XCTAssertFalse(SafegramBankManager.isValidBankCard("8600100000000005"))  // 10 zeros
        XCTAssertFalse(SafegramBankManager.isValidBankCard("9860010000000009"))  // 10 zeros
    }

    func testCardSystems() {
        XCTAssertEqual(SafegramBankManager.cardSystem(for: humoNbu), "HUMO")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: uzcardAgrobank), "UZCARD")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: uzcardVirtual), "UZCARD")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: uzcardUnionPay), "UZCARD / UNIONPAY")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: visa), "VISA")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: mastercard), "MASTERCARD")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: mastercard2Series), "MASTERCARD")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: unionPay), "UNIONPAY")
        XCTAssertEqual(SafegramBankManager.cardSystem(for: "3530111333300000"), "CARD")
    }

    func testBankNamesFromTheBinTable() {
        XCTAssertEqual(SafegramBankManager.bankName(for: uzcardAgrobank), "Agrobank")
        XCTAssertEqual(SafegramBankManager.bankName(for: uzcardAsakabank), "Asakabank")
        XCTAssertEqual(SafegramBankManager.bankName(for: humoNbu), "NBU (O'zmilliybank)")
        XCTAssertEqual(SafegramBankManager.bankName(for: humoTuronbank), "Turonbank")
        XCTAssertEqual(SafegramBankManager.bankName(for: uzcardVirtual), "Uzcard")
        XCTAssertEqual(SafegramBankManager.bankName(for: uzcardUnionPay), "Uzcard UnionPay")
    }

    func testUnknownBinFallsBackToTheCardSystemInEachLanguage() {
        XCTAssertEqual(SafegramBankManager.bankName(for: uzcardUnknownBin, lang: "uz"), "UZCARD Banki")
        XCTAssertEqual(SafegramBankManager.bankName(for: uzcardUnknownBin, lang: "ru"), "Банк UZCARD")
        XCTAssertEqual(SafegramBankManager.bankName(for: visa, lang: "en"), "VISA Bank")
        XCTAssertEqual(SafegramBankManager.bankName(for: "8600", lang: "uz"), "O'zbekiston Banki")
        XCTAssertEqual(SafegramBankManager.bankName(for: "8600", lang: "en"), "Bank")
    }

    func testFormatting() {
        XCTAssertEqual(SafegramBankManager.formatCardNumber(uzcardAgrobank), "8600 0212 3456 7892")
        XCTAssertEqual(SafegramBankManager.formatCardNumber("8600-0212-3456-7892"), "8600 0212 3456 7892")
        XCTAssertEqual(SafegramBankManager.formatCardNumber("12345"), "12345")
        XCTAssertEqual(SafegramBankManager.cleanDigits("8600 02-12"), "86000212")
    }

    func testFindsCardsWithEverySeparator() {
        for text in [
            "8600 0212 3456 7892",
            "8600-0212-3456-7892",
            "8600.0212.3456.7892",
            "8600–0212–3456–7892",
            "8600—0212—3456—7892",
            "8600021234567892",
            "8600 0212-3456.7892"
        ] {
            let matches = SafegramBankManager.findCardMatches(in: "Karta: \(text) ga")
            XCTAssertEqual(matches.map(\.cleanCard), [uzcardAgrobank], text)
        }
    }

    func testFindsSeveralCardsAndReportsUtf16Ranges() {
        let text = "💳 8600 0212 3456 7892 yoki \(visa)"
        let matches = SafegramBankManager.findCardMatches(in: text)
        XCTAssertEqual(matches.count, 2)
        // The emoji is two UTF-16 units: the range is an NSRange into the UTF-16 view.
        XCTAssertEqual(matches[0].range, NSRange(location: 3, length: 19))
        XCTAssertEqual((text as NSString).substring(with: matches[0].range), "8600 0212 3456 7892")
        XCTAssertEqual(matches[0].cardSystem, "UZCARD")
        XCTAssertEqual(matches[0].bankName, "Agrobank")
        XCTAssertEqual(matches[1].cleanCard, visa)
    }

    func testIgnoresLongerNumbersTyposAndEmptyText() {
        XCTAssertTrue(SafegramBankManager.findCardMatches(in: "1\(uzcardAgrobank)").isEmpty)
        XCTAssertTrue(SafegramBankManager.findCardMatches(in: "\(uzcardAgrobank)0").isEmpty)
        XCTAssertTrue(SafegramBankManager.findCardMatches(in: "8600 0212 3456 7893").isEmpty)
        XCTAssertTrue(SafegramBankManager.findCardMatches(in: "").isEmpty)
    }

    func testCoercionWordsInEveryLanguage() {
        XCTAssertTrue(SafegramBankManager.isPaymentRequestSuspicious(in: "SROCHNO emas, lekin срочно kerak"))
        XCTAssertTrue(SafegramBankManager.isPaymentRequestSuspicious(in: "URGENT transfer please"))
        XCTAssertTrue(SafegramBankManager.isPaymentRequestSuspicious(in: "Hech kimga aytma, ertaga qaytaraman"))
        XCTAssertFalse(SafegramBankManager.isPaymentRequestSuspicious(in: "Tushlik uchun pul o'tkazdim"))
    }

    func testRemoteBankAppsAreSortedAndFallBackToDefaults() {
        let manager = SafegramBankManager()
        XCTAssertEqual(manager.currentBankApps(), SafegramBankManager.defaultIosBankApps)
        let b = SafegramBankApp(name: "B", urlSchemeCheck: "b://", p2pUrlTemplate: "b://{card}", order: 2)
        let a = SafegramBankApp(name: "A", urlSchemeCheck: "a://", p2pUrlTemplate: "a://{card}", order: 1)
        manager.applyRemoteBankApps([b, a])
        XCTAssertEqual(manager.currentBankApps().map(\.name), ["A", "B"])
        manager.applyRemoteBankApps([])
        XCTAssertEqual(manager.currentBankApps(), SafegramBankManager.defaultIosBankApps)
    }
}

/// Files: names, certificates, packages, PDFs, archives, HTML/SVG/Office and the hash blacklist.
final class SafegramFileShieldTests: XCTestCase {
    private let shield = SafegramFileShield()

    /// A zip local file header for one entry named `name`, followed by an "UT" (extended timestamp) extra field
    /// as Info-ZIP and macOS write it, then a few bytes of content.
    private func zipData(_ name: String) -> Data {
        let nameBytes = [UInt8](name.utf8)
        let extra: [UInt8] = [0x55, 0x54, 0x05, 0x00, 0x03, 0x10, 0x20, 0x30, 0x40]
        var header: [UInt8] = [0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00, 0x08, 0x00]
        header += [UInt8](repeating: 0, count: 16) // time, date, crc, sizes
        header += [UInt8(nameBytes.count & 0xFF), UInt8(nameBytes.count >> 8), UInt8(extra.count), 0x00]
        return Data(header + nameBytes + extra + [UInt8]("content".utf8))
    }

    func testSha256KnownVectors() {
        XCTAssertEqual(SafegramFileShield.sha256Hex(of: Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(SafegramFileShield.sha256Hex(of: Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testEmptyFileIsNotATrojan() {
        let verdict = shield.inspectFile(fileName: "empty.txt", fileDataPrefix: Data(), fullFileHashHex: SafegramFileShield.sha256Hex(of: Data()))
        XCTAssertEqual(verdict, .clean)
    }

    func testBlacklistedHashMatchesInAnyCase() {
        let hash = "B5A7A8D5690B2BF4F3A743B1772CD0C8C08EC22E0E4B8DF81AD501712A2A02B1"
        let verdict = shield.inspectFile(fileName: "invoice.pdf", fullFileHashHex: hash)
        XCTAssertEqual(verdict.kind, .blacklistedHash)
        XCTAssertEqual(verdict.threatTitle, "Anubis Banking Trojan")
    }

    func testDisabledRemoteRuleRemovesASeededHash() {
        let hash = "b5a7a8d5690b2bf4f3a743b1772cd0c8c08ec22e0e4b8df81ad501712a2a02b1"
        shield.applyRemoteRules([SafegramThreatRule(id: "x", sha256Hash: " \(hash.uppercased()) ", threatName: "Anubis", severity: "HIGH", action: "BLOCK", enabled: false)])
        XCTAssertEqual(shield.inspectFile(fileName: "invoice.pdf", fullFileHashHex: hash).kind, .none)
    }

    func testRemoteRuleAddsAHash() {
        let hash = String(repeating: "ab", count: 32)
        shield.applyRemoteRules([SafegramThreatRule(id: "r1", sha256Hash: hash, threatName: "New Stealer", severity: "MEDIUM", action: "BLOCK")])
        let verdict = shield.inspectFile(fileName: "a.bin", fullFileHashHex: hash)
        XCTAssertEqual(verdict.kind, .blacklistedHash)
        XCTAssertEqual(verdict.severity, "MEDIUM")
        XCTAssertEqual(verdict.threatTitle, "New Stealer")
    }

    func testRuleDecodingFillsDefaults() throws {
        let rule = try JSONDecoder().decode(SafegramThreatRule.self, from: Data("{}".utf8))
        XCTAssertEqual(rule.threatName, "Malicious File")
        XCTAssertEqual(rule.severity, "HIGH")
        XCTAssertEqual(rule.action, "BLOCK_AND_DELETE")
        XCTAssertTrue(rule.enabled)
        XCTAssertNil(rule.sha256Hash)
    }

    func testBidiIsolatesAreSpoofing() {
        for scalar in ["\u{202E}", "\u{202D}", "\u{202A}", "\u{202B}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}"] {
            XCTAssertTrue(SafegramFileShield.hasUnicodeRtlSpoofing("photo\(scalar)gpj.ipa"), scalar)
        }
        XCTAssertFalse(SafegramFileShield.hasUnicodeRtlSpoofing("فاتورة.pdf"))
    }

    func testDoubleExtensionsTowardIosThreats() {
        XCTAssertTrue(SafegramFileShield.hasDeceptiveDoubleExtension("photo.jpg.mobileconfig"))
        XCTAssertTrue(SafegramFileShield.hasDeceptiveDoubleExtension("passport.pdf.ipa"))
        XCTAssertTrue(SafegramFileShield.hasDeceptiveDoubleExtension("cert.png.p12"))
        XCTAssertFalse(SafegramFileShield.hasDeceptiveDoubleExtension("vpn.mobileconfig"))
        XCTAssertFalse(SafegramFileShield.hasDeceptiveDoubleExtension("photo.jpg"))
        XCTAssertEqual(shield.inspectFile(fileName: "Photo.JPG.mobileconfig").kind, .maliciousDocument)
    }

    func testCertificatesByExtensionAndMime() {
        for name in ["root.cer", "server.crt", "ca.der", "id.p12", "id.pfx", "server.pem"] {
            XCTAssertEqual(shield.inspectFile(fileName: name).kind, .iosCertificate, name)
        }
        XCTAssertEqual(shield.inspectFile(fileName: "file", mimeType: "application/x-pkcs12").kind, .iosCertificate)
        XCTAssertEqual(shield.inspectFile(fileName: "file", mimeType: "application/x-x509-ca-cert").kind, .iosCertificate)
    }

    func testSideloadPackages() {
        for name in ["app.ipa", "app.tipa", "tweak.deb", "inject.dylib"] {
            XCTAssertEqual(shield.inspectFile(fileName: name).kind, .iosSideloadPackage, name)
        }
        let ipa = zipData("Payload/Bank.app/Info.plist padding padding padding")
        XCTAssertEqual(shield.inspectFile(fileName: "archive.bin", fileDataPrefix: ipa).kind, .iosSideloadPackage)
    }

    func testPdfMarkers() {
        for marker in ["/JavaScript", "/JS (app.alert(1))", "/JS(app.alert(1))", "/Launch", "/RichMedia", "/EmbeddedFiles"] {
            let pdf = Data("%PDF-1.7\n1 0 obj << \(marker) >> endobj".utf8)
            let verdict = shield.inspectFile(fileName: "doc.pdf", fileDataPrefix: pdf)
            XCTAssertEqual(verdict.kind, .maliciousDocument, marker)
        }
        let pdfByMagic = Data("%PDF-1.4 << /Launch >>".utf8)
        XCTAssertEqual(shield.inspectFile(fileName: "scan", fileDataPrefix: pdfByMagic).kind, .maliciousDocument)
    }

    func testPdfWithDangerousLinkIsCaughtAndCleanPdfIsNot() {
        let phishing = Data("%PDF-1.7 << /URI (http://192.168.10.5/login) >>".utf8)
        XCTAssertEqual(shield.inspectFile(fileName: "doc.pdf", fileDataPrefix: phishing).threatTitle, "Suspicious PDF (Phishing /URI)")
        let clean = Data("%PDF-1.7 << /URI (https://my.gov.uz) /Type /Page >>".utf8)
        XCTAssertEqual(shield.inspectFile(fileName: "doc.pdf", fileDataPrefix: clean), .clean)
    }

    func testArchives() {
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("../../etc/passwd")).threatTitle, "Hazardous Archive (ZipSlip)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("..\\..\\Windows\\x")).threatTitle, "Hazardous Archive (ZipSlip)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("vpn.mobileconfig")).threatTitle, "Hazardous Archive (.mobileconfig)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("photos/1.jpg photos/2.jpg")), .clean)
    }

    func testOfficeHtmlAndSvg() {
        XCTAssertEqual(shield.inspectFile(fileName: "report.docm").threatTitle, "Phishing / Script Document (Office Macro)")
        XCTAssertEqual(shield.inspectFile(fileName: "report.docx", fileDataPrefix: Data("word/vbaProject.bin".utf8)).threatTitle, "Phishing / Script Document (VBA Macro)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.svg", fileDataPrefix: Data("<svg onload=\"alert(1)\">".utf8)).threatTitle, "Phishing / Script Document (SVG Script)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.html", fileDataPrefix: Data("<form><input type=\"password\"></form>".utf8)).threatTitle, "Phishing / Script Document (Phishing Form)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.html", fileDataPrefix: Data("<a href=\"x.apk\">download</a>".utf8)).threatTitle, "Phishing / Script Document (Hidden APK Downloader)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.html", fileDataPrefix: Data("<p>Salom</p>".utf8)), .clean)
        XCTAssertEqual(shield.inspectFile(fileName: "a.svg", fileDataPrefix: Data("<svg><circle r=\"4\"/></svg>".utf8)), .clean)
    }

    func testCalendarInvites() {
        let phishing = Data("BEGIN:VCALENDAR\nDESCRIPTION:Yutuq! http://10.0.0.7/claim\nEND:VCALENDAR".utf8)
        XCTAssertEqual(shield.inspectFile(fileName: "invite.ics", fileDataPrefix: phishing).kind, .iosCalendarPhishing)
        let clean = Data("BEGIN:VCALENDAR\nDESCRIPTION:Meeting https://my.gov.uz\nEND:VCALENDAR".utf8)
        XCTAssertEqual(shield.inspectFile(fileName: "invite.ics", fileDataPrefix: clean), .clean)
    }

    func testIncomingShieldRemovesOnlyFilesThatAreDangerousByName() {
        for name in ["vpn.mobileconfig", "app.ipa", "tweak.deb", "photo.jpg.ipa", "photo\u{202E}gpj.ipa"] {
            XCTAssertTrue(SafegramFileShield.removesIncomingFile(shield.inspectFile(fileName: name)), name)
        }
        // Everyday files: kept in the chat, but still locked against opening and forwarding
        for name in ["server.pem", "root.cer", "budget.docm"] {
            let verdict = shield.inspectFile(fileName: name)
            XCTAssertTrue(verdict.isHazardous && verdict.blockOpenOnIos, name)
            XCTAssertFalse(SafegramFileShield.removesIncomingFile(verdict), name)
        }
        XCTAssertFalse(SafegramFileShield.removesIncomingFile(.clean))
    }

    func testOrdinaryFilesAreClean() {
        XCTAssertEqual(shield.inspectFile(fileName: "photo.jpg", mimeType: "image/jpeg", fileDataPrefix: Data([0xFF, 0xD8, 0xFF, 0xE0])), .clean)
        XCTAssertEqual(shield.inspectFile(fileName: nil), .clean)
    }

    func testIpaInsideZipIsReadFromTheEntryName() {
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("home.ipad.png")), .clean)
        // The extra field right after the name ("UT...") must not hide the extension
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("Bank.ipa")).threatTitle, "Hazardous Archive (.ipa)")
        XCTAssertEqual(shield.inspectFile(fileName: "a.zip", fileDataPrefix: zipData("dir/VPN.MobileConfig")).threatTitle, "Hazardous Archive (.mobileconfig)")
    }

    func testZipEntryNamesFromLocalAndCentralHeaders() {
        XCTAssertEqual(SafegramFileShield.zipEntryNames(zipData("a/b.txt")), ["a/b.txt"])
        var central: [UInt8] = [0x50, 0x4B, 0x01, 0x02] + [UInt8](repeating: 0, count: 24)
        central += [0x05, 0x00] + [UInt8](repeating: 0, count: 16) + [UInt8]("x.ipa".utf8)
        XCTAssertEqual(SafegramFileShield.zipEntryNames(Data(central)), ["x.ipa"])
        XCTAssertEqual(SafegramFileShield.zipEntryNames(Data([0x50, 0x4B, 0x03, 0x04, 0xFF])), [])
        XCTAssertEqual(SafegramFileShield.zipEntryNames(Data()), [])
    }

    func testPlaceholderHashesAreNotRules() {
        for hash in ["a1b2c3d4e5f67890123456789abcdef0123456789abcdef0123456789abcdef0",
                     "c8f7d6e5a4b3c2d1e0f9a8b7c6d5e4f3a2b1c0d9e8f7a6b5c4d3e2f1a0b9c8d7"] {
            XCTAssertEqual(shield.inspectFile(fileName: "a.bin", fileDataPrefix: Data([1, 2, 3]), fullFileHashHex: hash), .clean, hash)
        }
    }
}

/// Links: brand phishing, raw IPs, IDN, malware downloads, shorteners and spoofed display text.
final class SafegramUrlShieldTests: XCTestCase {
    private let links = SafegramLinkSecurity(defaults: UserDefaults(suiteName: "SafegramUrlShieldTests")!)

    private func reason(_ url: String) -> String {
        return links.inspectUrl(url, lang: "en").reasonCode
    }

    func testOfficialDomainsAreSafe() {
        for url in ["https://click.uz", "https://my.click.uz/pay", "https://payme.uz", "https://checkout.paycom.uz/x",
                    "https://t.me/safegram", "https://web.telegram.org", "https://my.gov.uz", "https://www.kapitalbank.uz",
                    "https://google.com/search?q=click"] {
            XCTAssertEqual(reason(url), "SAFE", url)
        }
    }

    func testBrandImpersonation() {
        XCTAssertEqual(reason("https://click.uz.evil.example"), "BRAND_PHISHING_CLICK")
        XCTAssertEqual(reason("https://payme-bonus.example"), "BRAND_PHISHING_PAYME")
        XCTAssertEqual(reason("https://c1ick.uz"), "BRAND_PHISHING_CLICK")
        XCTAssertEqual(reason("https://te1egram.org"), "BRAND_PHISHING_TELEGRAM")
        XCTAssertEqual(reason("https://openbudget-vote.example"), "BRAND_PHISHING_OPENBUDGET")
        XCTAssertTrue(links.inspectUrl("https://click.uz.evil.example").isHighRisk)
    }

    func testCyrillicLookalikesAreCaught() {
        let verdict = links.inspectUrl("https://сlick.uz")
        XCTAssertTrue(verdict.isDangerous)
    }

    func testRawIpAndUserinfo() {
        XCTAssertEqual(reason("http://192.168.1.1/login"), "RAW_IP_HOST")
        XCTAssertEqual(reason("https://telegram.org@evil.example"), "USERINFO_AT_SPOOF")
    }

    func testIdnHomograph() {
        XCTAssertEqual(reason("https://xn--clck-epa.uz"), "IDN_HOMOGRAPH")
    }

    func testMalwareDownloads() {
        for url in ["https://cdn.example/app.apk", "https://cdn.example/app.apk?v=2", "https://cdn.example/vpn.mobileconfig",
                    "https://cdn.example/app.ipa", "https://cdn.example/setup.exe", "https://cdn.example/x.mobileprovision"] {
            XCTAssertEqual(reason(url), "MALWARE_DOWNLOAD_URL", url)
        }
    }

    func testDisposableTldWithBait() {
        let verdict = links.inspectUrl("https://free-bonus.xyz")
        XCTAssertEqual(verdict.reasonCode, "SUSPICIOUS_TLD_BAIT")
        XCTAssertFalse(verdict.isHighRisk)
        XCTAssertEqual(reason("https://myblog.xyz"), "SAFE")
    }

    func testNonWebInputsAreSafe() {
        XCTAssertEqual(links.inspectUrl(""), .safe)
        XCTAssertEqual(links.inspectUrl("mailto:a@b.uz"), .safe)
        XCTAssertEqual(links.inspectUrl("tel:+998901234567"), .safe)
        XCTAssertEqual(links.inspectUrl("user@gmail.com"), .safe)
    }

    func testShorteners() {
        XCTAssertTrue(links.isShortenerUrl("https://bit.ly/abc"))
        XCTAssertTrue(links.isShortenerUrl("bit.ly/abc"))
        XCTAssertTrue(links.isShortenerUrl("https://www.clck.ru/x"))
        XCTAssertFalse(links.isShortenerUrl("https://example.com/bit.ly"))
    }

    func testSpoofedDisplayText() {
        let spoofed = links.inspectDisplayedUrl(displayText: "https://my.gov.uz", actualUrl: "https://secure-portal.example/x", lang: "en")
        XCTAssertEqual(spoofed.reasonCode, "SPOOFED_DISPLAY_URL")
        XCTAssertEqual(links.inspectDisplayedUrl(displayText: "https://my.gov.uz", actualUrl: "https://my.gov.uz/services"), .safe)
        XCTAssertEqual(links.inspectDisplayedUrl(displayText: "https://gov.uz", actualUrl: "https://my.gov.uz"), .safe)
        XCTAssertEqual(links.inspectDisplayedUrl(displayText: "shu yerni bosing", actualUrl: "https://example.com"), .safe)
        // A dangerous target wins over the display check
        XCTAssertEqual(links.inspectDisplayedUrl(displayText: "https://my.gov.uz", actualUrl: "http://10.1.1.1/").reasonCode, "RAW_IP_HOST")
    }

    func testExtractsOnlyWebLinks() {
        let urls = links.extractUrls(from: "Sayt: https://my.gov.uz, pochta: a@b.uz, ftp://x.uz/f")
        XCTAssertEqual(urls, ["https://my.gov.uz"])
    }

    func testShortBrandsInsideOrdinaryWordsAreSafe() {
        XCTAssertEqual(reason("https://app.clickup.com"), "SAFE")
        XCTAssertEqual(reason("https://gov-payments.example"), "SAFE")
        XCTAssertEqual(reason("https://clicker-game.example"), "SAFE")
    }

    func testShortBrandsStandingAloneAreCaught() {
        XCTAssertEqual(reason("https://click-uz.example"), "BRAND_PHISHING_CLICK")
        XCTAssertEqual(reason("https://bonus.payme.example"), "BRAND_PHISHING_PAYME")
        XCTAssertEqual(reason("https://mygov-uz.example"), "BRAND_PHISHING_MYGOV")
        // Long brands still match inside a word
        XCTAssertEqual(reason("https://myuzumbankbonus.example"), "BRAND_PHISHING_UZUMBANK")
    }

    func testLookalikeLettersAreFolded() {
        XCTAssertEqual(reason("https://cIick.uz"), "BRAND_PHISHING_CLICK")
        XCTAssertEqual(reason("https://telegrarn.org"), "BRAND_PHISHING_TELEGRAM")
        XCTAssertEqual(SafegramLinkSecurity.skeletonizeHomoglyphs("cIick"), SafegramLinkSecurity.skeletonizeHomoglyphs("click"))
        XCTAssertEqual(SafegramLinkSecurity.skeletonizeHomoglyphs("payrne"), "payme")
    }

    func testNumericHostsInEveryFormAreRawIps() {
        XCTAssertEqual(reason("http://3232235777/"), "RAW_IP_HOST")
        XCTAssertEqual(reason("http://0xc0a80101/"), "RAW_IP_HOST")
        XCTAssertEqual(reason("http://0300.0250.1.1/"), "RAW_IP_HOST")
        XCTAssertEqual(reason("http://[2001:db8::1]/login"), "RAW_IP_HOST")
        XCTAssertTrue(SafegramLinkSecurity.isRawIpHost("10.0.0.1."))
        XCTAssertFalse(SafegramLinkSecurity.isRawIpHost("1.2.3.4.5"))
        XCTAssertFalse(SafegramLinkSecurity.isRawIpHost("365.uz"))
        XCTAssertFalse(SafegramLinkSecurity.isRawIpHost("0xcafe.example"))
        XCTAssertFalse(SafegramLinkSecurity.isRawIpHost(""))
    }
}

/// Smart Blur geometry.
final class SafegramSmartBlurTests: XCTestCase {
    func testOverlapIsIntersectionOverTheSmallerBox() {
        let big = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertEqual(SafegramSmartBlur.overlap(big, CGRect(x: 2, y: 2, width: 2, height: 2)), 1.0, accuracy: 0.0001)
        XCTAssertEqual(SafegramSmartBlur.overlap(big, CGRect(x: 5, y: 0, width: 10, height: 10)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SafegramSmartBlur.overlap(big, CGRect(x: 20, y: 20, width: 5, height: 5)), 0.0)
        XCTAssertEqual(SafegramSmartBlur.overlap(big, CGRect(x: 10, y: 0, width: 5, height: 5)), 0.0)
        XCTAssertEqual(SafegramSmartBlur.overlap(big, CGRect(x: 1, y: 1, width: 0, height: 5)), 0.0)
    }

    func testMosaicKeepsTheSizeAndChangesOnlyTheRegion() throws {
        let width = 64
        let height = 64
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // Vertical stripes, so averaging inside a mosaic cell changes the pixels
        for x in 0..<width {
            context.setFillColor(x % 2 == 0 ? CGColor(red: 1, green: 1, blue: 1, alpha: 1) : CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: x, y: 0, width: 1, height: height))
        }
        let source = try XCTUnwrap(context.makeImage())
        let result = try XCTUnwrap(SafegramSmartBlur.renderMosaic(cgImage: source, regions: [CGRect(x: 0, y: 0, width: 0.5, height: 0.5)]))
        XCTAssertEqual(result.width, width)
        XCTAssertEqual(result.height, height)
        XCTAssertNotEqual(pixels(of: result), pixels(of: source))
    }

    private func pixels(of image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        data.withUnsafeMutableBytes { buffer in
            if let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
        }
        return data
    }
}
