import XCTest
@testable import Platine

final class SupportTests: XCTestCase {
    func testOnlyACompleteHTTPSAddressShowsTheDonationButton() {
        XCTAssertNil(Support.url(from: nil))
        XCTAssertNil(Support.url(from: ""))
        XCTAssertNil(Support.url(from: "http://exemple.fr/dons"))
        XCTAssertNil(Support.url(from: "file:///tmp/x"))
        XCTAssertNil(Support.url(from: "https:"))
        XCTAssertEqual(Support.url(from: "https://exemple.fr/dons")?.host(), "exemple.fr")
    }
}
