import XCTest
@testable import HEX

final class DictationDestinationTests: XCTestCase {
    private func field(_ returnKey: String = "default", keyboard: String = "default", content: String = "",
                       secure: Bool = false, before: String = "") -> DictationDestination.Field {
        .init(returnKey: returnKey, keyboardType: keyboard, contentType: content, isSecure: secure, before: before)
    }

    func testSendKeyMeansChat() {
        XCTAssertEqual(DictationDestination.guess(for: field("send")), .chat)
    }

    func testGreetingAboveCursorMeansEmail() {
        XCTAssertEqual(DictationDestination.guess(for: field(before: "Hi Sam,\n\n")), .email)
        XCTAssertEqual(DictationDestination.guess(for: field("send", before: "Hello Priya,\n")), .email)
    }

    func testAddressPasswordAndPlainBoxesStayAsSpoken() {
        XCTAssertEqual(DictationDestination.guess(for: field(keyboard: "emailAddress")), .plain)
        XCTAssertEqual(DictationDestination.guess(for: field("send", secure: true)), .plain)
        XCTAssertEqual(DictationDestination.guess(for: field()), .plain)
    }

    func testChoiceBeatsGuess() {
        XCTAssertEqual(DictationDestination.resolve(.email, for: field("send")), .email)
        XCTAssertEqual(DictationDestination.resolve(.automatic, for: field("send")), .chat)
    }

    func testChatDropsOnlyALoneFullStop() {
        XCTAssertEqual(DictationDestination.format("Running ten minutes late.", as: .chat), "Running ten minutes late")
        XCTAssertEqual(DictationDestination.format("Are you free?", as: .chat), "Are you free?")
        XCTAssertEqual(DictationDestination.format("I'm here. Where are you.", as: .chat), "I'm here. Where are you.")
        XCTAssertEqual(DictationDestination.format("Thanks!", as: .chat), "Thanks!")
    }

    func testEmailCapitalisesAndEndsParagraphs() {
        XCTAssertEqual(
            DictationDestination.format("thanks for the update. i will send the file tomorrow morning", as: .email),
            "Thanks for the update. I will send the file tomorrow morning."
        )
        XCTAssertEqual(DictationDestination.format("hi sam,\n\nsee you soon", as: .email), "Hi sam,\n\nSee you soon")
    }

    func testPlainLeavesTextAlone() {
        XCTAssertEqual(DictationDestination.format("ok then.", as: .plain), "ok then.")
    }

    func testRememberedChoicePerKindOfBox() {
        let defaults = UserDefaults(suiteName: "jot.destination.test")!
        defaults.removePersistentDomain(forName: "jot.destination.test")
        let box = field("send")
        XCTAssertEqual(DictationDestination.choice(for: box, in: defaults), .automatic)
        DictationDestination.remember(.email, for: box, in: defaults)
        XCTAssertEqual(DictationDestination.choice(for: box, in: defaults), .email)
        XCTAssertEqual(DictationDestination.choice(for: field(), in: defaults), .automatic)
        DictationDestination.remember(.automatic, for: box, in: defaults)
        XCTAssertEqual(DictationDestination.choice(for: box, in: defaults), .automatic)
    }
}
