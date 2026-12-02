import XCTest
@testable import SafegramCore

final class SafegramCoreTests: XCTestCase {

    override func setUp() {
        super.setUp()
        SafegramLinkSecurity.shared.clearActiveOtpsForTesting()
    }

    func testUzcardAndHumoValidationAndBinLookup() {
        // Valid Luhn Humo card (Xalq Banki 986019)
        let validHumo = "9860 1901 1066 7696"
        XCTAssertTrue(SafegramBankManager.isValidBankCard(validHumo))
        let matches = SafegramBankManager.findCardMatches(in: "Menga shu kartaga tashlab bering: \(validHumo) rahmat")
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.cardSystem, "HUMO")
        XCTAssertEqual(matches.first?.bankName, "Xalq Banki")

        // Reject zero-tail placeholder even if Luhn matches
        XCTAssertFalse(SafegramBankManager.isValidBankCard("8600 0000 0000 0006"))
        // Reject invalid Luhn typo
        XCTAssertFalse(SafegramBankManager.isValidBankCard("9860 1901 1066 7697"))
    }

    func testTelegram777000OtpProtectionBlocksLeakage() {
        let now = Date()
        let serviceMsg = "Login code: 58392. Do not give this code to anyone, even if they say they are from Telegram!"
        let code = SafegramLinkSecurity.shared.inspectIncomingServiceMessage(
            peerId: 777000,
            text: serviceMsg,
            messageDate: now.addingTimeInterval(-30),
            now: now
        )
        XCTAssertEqual(code, "58392")

        // Attempt to send plain or spaced/hyphenated OTP to a scam bot/person -> MUST BLOCK
        XCTAssertTrue(SafegramLinkSecurity.shared.shouldBlockOutgoingTextForOtpLeak(
            outgoingText: "Mana kod: 58-392",
            targetPeerId: 123456789,
            savedMessagesPeerId: 999999,
            now: now
        ))

        // Allowed in Saved Messages (self peer)
        XCTAssertFalse(SafegramLinkSecurity.shared.shouldBlockOutgoingTextForOtpLeak(
            outgoingText: "58392",
            targetPeerId: 999999,
            savedMessagesPeerId: 999999,
            now: now
        ))
    }

    func testIosFileShieldBlocksMobileconfigAndGuardsApkForwarding() {
        // 1. iOS Configuration / MDM Profile (.mobileconfig) -> Strictly blocked on iOS
        let profileVerdict = SafegramFileShield.shared.inspectFile(
            fileName: "Free_Unlimited_VPN.mobileconfig",
            mimeType: "application/x-apple-aspen-config"
        )
        XCTAssertTrue(profileVerdict.isHazardous)
        XCTAssertTrue(profileVerdict.blockOpenOnIos)
        XCTAssertEqual(profileVerdict.kind, .iosConfigProfile)

        // 2. Disguised APK renamed to ".jpg" with ZIP + classes.dex magic bytes -> Caught for Family Forward Guard!
        var fakeJpgApk = Data([0x50, 0x4B, 0x03, 0x04])
        fakeJpgApk.append(Data("classes.dex AndroidManifest.xml".utf8))
        let apkVerdict = SafegramFileShield.shared.inspectFile(
            fileName: "Toy_taklifnomasi.jpg",
            mimeType: "image/jpeg",
            fileDataPrefix: fakeJpgApk
        )
        XCTAssertTrue(apkVerdict.isHazardous)
        XCTAssertTrue(apkVerdict.blockForwardToOthers)
        XCTAssertEqual(apkVerdict.kind, .crossPlatformMalware)
    }

    func testPhishingDomainAndBrandImpersonationDetection() {
        XCTAssertFalse(SafegramLinkSecurity.shared.inspectUrl("https://my.click.uz/clickp2p/1234").isDangerous)
        XCTAssertFalse(SafegramLinkSecurity.shared.inspectUrl("https://openbudget.uz/boards").isDangerous)

        XCTAssertTrue(SafegramLinkSecurity.shared.inspectUrl("https://openbudget-ovoz-bonus.xyz/login").isDangerous)
        XCTAssertTrue(SafegramLinkSecurity.shared.inspectUrl("https://uzumbank-aksiya.uz/card").isDangerous)
        XCTAssertTrue(SafegramLinkSecurity.shared.inspectUrl("http://185.220.101.44/auth").isDangerous)
    }

    func testPhotoScamDetectorMultilingualCategories() {
        let fakeFine = SafegramPhotoShield.analyzeRecognizedText(
            "IIV OGOHLANTIRISHI: Sizga 1 200 000 so'm jarima yozildi. 24 soat ichida to'lash uchun ilovani yuklab oling!"
        )
        XCTAssertTrue(fakeFine.isScam)
        XCTAssertEqual(fakeFine.category, .fakeGovFine)

        let fakePrize = SafegramPhotoShield.analyzeRecognizedText(
            "Tabriklaymiz! Siz 10 mln so'm yutuq egasi bo'ldingiz! Yutuqni olish uchun karta raqam va sms kod kiriting"
        )
        XCTAssertTrue(fakePrize.isScam)
        XCTAssertEqual(fakePrize.category, .fakePrize)

        let ordinaryReceipt = SafegramPhotoShield.analyzeRecognizedText(
            "Korzinka xarid cheki: Non 4 000 so'm, Sut 12 000 so'm. Xaridingiz uchun rahmat!"
        )
        XCTAssertFalse(ordinaryReceipt.isScam)
    }

    func testHiddenChatsVaultPasscodeHashing() {
        let ud = UserDefaults(suiteName: "org.safegram.tilav.test.\(UUID().uuidString)")!
        let vault = SafegramHiddenChatsManager(defaults: ud)
        XCTAssertFalse(vault.isPasscodeConfigured)
        vault.setupPasscode("2580")
        XCTAssertTrue(vault.isPasscodeConfigured)
        XCTAssertFalse(vault.verifyPasscode("0000"))
        XCTAssertTrue(vault.verifyPasscode("2580"))
    }
}
