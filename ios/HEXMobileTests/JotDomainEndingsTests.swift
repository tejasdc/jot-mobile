import XCTest
@testable import HEX

final class JotDomainEndingsTests: XCTestCase {
    private let key = CGRect(x: 300, y: 160, width: 38, height: 42)

    func testWebAndEmailBoxesOfferEndingsWithComUnderTheFinger() throws {
        for field in [KeyboardFieldKind.url, .email, .webSearch] {
            let menu = try XCTUnwrap(JotDomainEndings.menu(base: ".", field: field, keyFrame: key, in: 393, inset: 0))
            XCTAssertEqual(menu.selectedOption, ".com")
            XCTAssertEqual(Set(menu.options), [".com", ".net", ".org", ".edu", "."])
        }
    }

    func testAKeyOnTheLeftAlsoStartsOnCom() throws {
        let left = CGRect(x: 40, y: 160, width: 38, height: 42)
        let menu = try XCTUnwrap(JotDomainEndings.menu(base: ".", field: .url, keyFrame: left, in: 393, inset: 0))
        XCTAssertEqual(menu.selectedOption, ".com")
    }

    func testOrdinaryTextAndOtherKeysKeepHexsChoices() {
        XCTAssertNil(JotDomainEndings.menu(base: ".", field: .text, keyFrame: key, in: 393, inset: 0))
        XCTAssertNil(JotDomainEndings.menu(base: "/", field: .url, keyFrame: key, in: 393, inset: 0))
    }
}
