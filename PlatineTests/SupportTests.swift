import XCTest
@testable import Platine

final class SupportTests: XCTestCase {
    func testAdresseOfficielle() {
        XCTAssertEqual(Support.url?.absoluteString, "https://ko-fi.com/teknologie")
        XCTAssertEqual(Support.official.host(), "ko-fi.com")
    }

    func testSeulesLesAdressesSurementOuvertesPassent() {
        XCTAssertNil(Support.url(from: nil))
        XCTAssertNil(Support.url(from: ""))
        XCTAssertNil(Support.url(from: "http://ko-fi.com/teknologie"))
        XCTAssertNil(Support.url(from: "file:///tmp/x"))
        XCTAssertNil(Support.url(from: "https:"))
        XCTAssertNil(Support.url(from: "https://exemple.fr/dons"))
        XCTAssertNil(Support.url(from: "https://ko-fi.com.pirate.example/teknologie"))
        XCTAssertNil(Support.url(from: "https://ko-fi.com@pirate.example/"))
        XCTAssertNil(Support.url(from: "https://ko-fi.com:8443/teknologie"))
        XCTAssertEqual(Support.url(from: "https://github.com/TEK-nologies/platine")?.host(), "github.com")
    }

    /// Le lien de don ne doit plus pouvoir être changé depuis le paquet de l'app.
    func testPasDeReglageDansLePaquet() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "PlatineDonationURL"))
    }
}
