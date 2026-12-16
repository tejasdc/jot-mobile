import Foundation
import XCTest
@testable import HEX

final class JotEmailChipsTests: XCTestCase {
    private let saved = ["tejas@chann.app", "Tejas@Gmail.com", "work@ideaflow.io"]

    func testAnEmptyBoxOffersTheFirstTwo() {
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "", saved: saved), ["tejas@chann.app", "Tejas@Gmail.com"])
    }

    func testMatchesWhatIsTypedWithoutCase() {
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "TE", saved: saved), ["tejas@chann.app", "Tejas@Gmail.com"])
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "w", saved: saved), ["work@ideaflow.io"])
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "x", saved: saved), [])
    }

    func testNoChipsOnceTheBoxHoldsAFullAddress() {
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "tejas@chann.app", saved: saved), [])
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "someone@else.com", saved: saved), [])
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "tejas@chann", saved: saved), ["tejas@chann.app"])
    }

    func testAtMostTwoAndNoDuplicates() {
        let many = ["a@x.com", "A@X.com", "ab@x.com", "ac@x.com"]
        XCTAssertEqual(JotEmailChips.chips(typedBefore: "a", saved: many), ["a@x.com", "ab@x.com"])
    }

    func testTheSuffixIsOnlyWhatIsMissing() {
        XCTAssertEqual(JotEmailChips.suffix(of: "Tejas@Gmail.com", typed: "te"), "jas@Gmail.com")
        XCTAssertEqual(JotEmailChips.suffix(of: "tejas@chann.app", typed: ""), "tejas@chann.app")
        XCTAssertEqual(JotEmailChips.suffix(of: "tejas@chann.app", typed: "tejas@chann.app"), "")
        XCTAssertEqual(JotEmailChips.suffix(of: "tejas@chann.app", typed: "zz"), "")
    }

    func testNormalizingWhatIsAdded() {
        XCTAssertEqual(JotEmailChips.normalized("  me@site.com \n"), "me@site.com")
        XCTAssertNil(JotEmailChips.normalized("me@site"))
        XCTAssertNil(JotEmailChips.normalized("me site@x.com"))
        XCTAssertNil(JotEmailChips.normalized(""))
    }

    func testLongAddressesAreCut() {
        XCTAssertEqual(JotEmailChips.title("short@x.com"), "short@x.com")
        let long = "averyveryverylongaddress@example.com"
        XCTAssertEqual(JotEmailChips.title(long).count, 24)
        XCTAssertTrue(JotEmailChips.title(long).hasSuffix("…"))
    }

    func testTheListIsKeptInDefaults() {
        let defaults = UserDefaults(suiteName: "jot-email-chips-test")!
        defaults.removePersistentDomain(forName: "jot-email-chips-test")
        JotEmailChips.save(saved, in: defaults)
        XCTAssertEqual(JotEmailChips.saved(in: defaults), saved)
    }
}
