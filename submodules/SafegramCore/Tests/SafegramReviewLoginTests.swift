import XCTest
@testable import SafegramCore

/// `SafegramReviewLogin.parseStatus`: the server's answer to "is review login on, and how long is the code".
final class SafegramReviewLoginTests: XCTestCase {
    private func status(_ json: String) -> SafegramReviewLogin.Status? {
        return SafegramReviewLogin.parseStatus(Data(json.utf8))
    }

    func testActiveCarriesTheCodeLength() {
        XCTAssertEqual(self.status(#"{"enabled":true,"codeLength":5}"#), .active(codeLength: 5))
        XCTAssertEqual(self.status(#"{"enabled":true,"codeLength":6}"#), .active(codeLength: 6))
    }

    func testUnknownOrUnusableLengthKeepsTelegrams() {
        XCTAssertEqual(self.status(#"{"enabled":true}"#), .active(codeLength: nil))
        XCTAssertEqual(self.status(#"{"enabled":true,"codeLength":null}"#), .active(codeLength: nil))
        XCTAssertEqual(self.status(#"{"enabled":true,"codeLength":0}"#), .active(codeLength: nil))
        XCTAssertEqual(self.status(#"{"enabled":true,"codeLength":32}"#), .active(codeLength: nil))
    }

    func testInactiveAndMalformed() {
        XCTAssertEqual(self.status(#"{"enabled":false,"codeLength":5}"#), .inactive)
        XCTAssertNil(self.status("{}"))
        XCTAssertNil(self.status("<html>"))
    }
}
