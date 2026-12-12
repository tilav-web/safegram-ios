import XCTest
@testable import SafegramCore

/// `SafegramAntiDelete.action`: what happens to a message someone deleted.
final class SafegramAntiDeletePolicyTests: XCTestCase {
    private func facts(
        cloud: Bool = true,
        secret: Bool = false,
        stored: Bool = true,
        userDeleted: Bool = false,
        kept: Bool = false,
        channel: Bool = false
    ) -> SafegramAntiDelete.Facts {
        return SafegramAntiDelete.Facts(isCloudMessage: cloud, isSecretChat: secret, isStored: stored, isUserDeleted: userDeleted, wasKept: kept, isChannel: channel)
    }

    private let bothSources: [SafegramAntiDelete.Source] = [.deleteUpdate, .receivedDeletion]

    func testOffDeletesEverything() {
        for source in bothSources {
            XCTAssertEqual(SafegramAntiDelete.action(enabled: false, facts: facts(), source: source), .delete(forgetUserDeletion: false))
            XCTAssertEqual(SafegramAntiDelete.action(enabled: false, facts: facts(userDeleted: true), source: source), .delete(forgetUserDeletion: false))
        }
    }

    func testNothingToKeepIsDeletedOnBothPaths() {
        for source in bothSources {
            XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(secret: true), source: source), .delete(forgetUserDeletion: false), "secret chat")
            XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(stored: false), source: source), .delete(forgetUserDeletion: false), "not stored")
            XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(cloud: false), source: source), .delete(forgetUserDeletion: false), "not Cloud")
        }
    }

    func testUsersOwnDeletionIsDeletedAndOnlyTheEchoForgetsTheMark() {
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(userDeleted: true), source: .deleteUpdate), .delete(forgetUserDeletion: true))
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(userDeleted: true), source: .receivedDeletion), .delete(forgetUserDeletion: false))
    }

    func testSomeoneElsesDeletionIsKeptByTheReplay() {
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(), source: .deleteUpdate), .keep(mark: true, rewrite: true, stampChannelPts: false))
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(kept: true, channel: true), source: .deleteUpdate), .keep(mark: true, rewrite: true, stampChannelPts: false))
    }

    func testReceivedDeletionMarksOnceAndStampsChannels() {
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(), source: .receivedDeletion), .keep(mark: true, rewrite: true, stampChannelPts: true))
        // Already kept: nothing to mark or redraw in a group or private chat
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(kept: true), source: .receivedDeletion), .keep(mark: false, rewrite: false, stampChannelPts: true))
        // Already kept in a channel: stamped again so the history validation stops asking
        XCTAssertEqual(SafegramAntiDelete.action(enabled: true, facts: facts(kept: true, channel: true), source: .receivedDeletion), .keep(mark: false, rewrite: true, stampChannelPts: true))
    }

    func testEveryCombinationGivesOneAnswer() {
        // No combination may keep a message the user deleted, a secret one, or one that is not stored.
        for bits in 0..<64 {
            let f = facts(cloud: bits & 1 != 0, secret: bits & 2 != 0, stored: bits & 4 != 0, userDeleted: bits & 8 != 0, kept: bits & 16 != 0, channel: bits & 32 != 0)
            for source in bothSources {
                let action = SafegramAntiDelete.action(enabled: true, facts: f, source: source)
                if case .keep = action {
                    XCTAssertTrue(f.isCloudMessage && !f.isSecretChat && f.isStored && !f.isUserDeleted, "\(f) \(source)")
                }
            }
        }
    }
}

/// Hidden chats' notifications: which chat, and what it is replaced with.
final class SafegramNotificationMaskTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var vault: SafegramHiddenChatsManager!

    override func setUp() {
        super.setUp()
        suiteName = "SafegramNotificationMaskTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        vault = SafegramHiddenChatsManager(defaults: defaults, keychainService: "test.\(suiteName)", useKeychain: false)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testChatPeerIdComesFromUserInfo() {
        XCTAssertEqual(SafegramHiddenChatsManager.notificationChatPeerId(["peerId": "-1001234567"]), -1001234567)
        XCTAssertEqual(SafegramHiddenChatsManager.notificationChatPeerId(["peerId": NSNumber(value: 42)]), 42)
        XCTAssertNil(SafegramHiddenChatsManager.notificationChatPeerId(["peerId": "abc"]))
        XCTAssertNil(SafegramHiddenChatsManager.notificationChatPeerId(["from_id": "42"]))
        XCTAssertNil(SafegramHiddenChatsManager.notificationChatPeerId([:]))
    }

    func testVisibleChatsAreNotMasked() {
        vault.setPeerHidden(42, hidden: true)
        XCTAssertNil(vault.notificationMask(chatPeerId: 43))
        XCTAssertNil(vault.notificationMask(chatPeerId: nil))
    }

    func testHiddenChatIsMaskedPerMode() {
        vault.setPeerHidden(-1001234567, hidden: true)

        vault.notificationMode = .silent
        XCTAssertEqual(vault.notificationMask(chatPeerId: -1001234567), SafegramNotificationMask(title: "", body: "", playsSound: false))

        vault.notificationMode = .disguised
        vault.disguisedNotificationTitle = "Ob-havo"
        vault.disguisedNotificationBody = "Bugun quyoshli"
        XCTAssertEqual(vault.notificationMask(chatPeerId: -1001234567), SafegramNotificationMask(title: "Ob-havo", body: "Bugun quyoshli", playsSound: true))

        vault.notificationMode = .hiddenPreview
        XCTAssertEqual(vault.notificationMask(chatPeerId: -1001234567, lang: "en"), SafegramNotificationMask(title: "Safegram", body: "New message", playsSound: true))
        XCTAssertEqual(vault.notificationMask(chatPeerId: -1001234567, lang: "ru")?.body, "Новое сообщение")
        XCTAssertEqual(vault.notificationMask(chatPeerId: -1001234567, lang: "uz")?.body, "Yangi xabar")
    }

    func testUnhidingStopsMasking() {
        vault.setPeerHidden(42, hidden: true)
        XCTAssertNotNil(vault.notificationMask(chatPeerId: 42))
        vault.setPeerHidden(42, hidden: false)
        XCTAssertNil(vault.notificationMask(chatPeerId: 42))
    }

    func testDefaultModeIsSilentWithDefaultDisguise() {
        XCTAssertEqual(vault.notificationMode, .silent)
        XCTAssertEqual(vault.disguisedNotificationTitle, "Safegram")
        XCTAssertEqual(vault.disguisedNotificationBody, "Sinxronizatsiya yakunlandi")
    }
}

/// Remembered push and broadcast ids: the oldest are forgotten first.
final class SafegramRecentIdsTests: XCTestCase {
    func testNewIdsAreAppendedOnce() {
        XCTAssertEqual(SafegramSyncService.appendingRecentIds(["b", "c", "b"], to: ["a", "b"]), ["a", "b", "c"])
        XCTAssertEqual(SafegramSyncService.appendingRecentIds([], to: []), [])
    }

    func testTheOldestIdsAreDroppedPastTheLimit() {
        let stored = (1...500).map { "id\($0)" }
        let result = SafegramSyncService.appendingRecentIds(["new"], to: stored)
        XCTAssertEqual(result.count, 500)
        XCTAssertEqual(result.first, "id2")
        XCTAssertEqual(result.last, "new")
        XCTAssertEqual(SafegramSyncService.appendingRecentIds(["x", "y", "z"], to: ["a", "b"], limit: 3), ["x", "y", "z"])
    }
}
