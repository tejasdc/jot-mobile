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

    func testTheOccasionIsReadFromTheBoxAndUncertainMeansHisOwnStyle() {
        func register(_ field: DictationDestination.Field) -> WritingRegister {
            WritingRegister(DictationDestination.resolve(.automatic, for: field))
        }
        XCTAssertEqual(register(field("send")), .chat)
        XCTAssertEqual(register(field(before: "Hi Sam,\n\n")), .email)
        XCTAssertEqual(register(field()), .normal)
        XCTAssertEqual(register(field(keyboard: "URL")), .normal)
        // Notes is never a guess, only his choice, which the Format row cycles to.
        XCTAssertEqual(WritingRegister(DictationDestination.resolve(.notes, for: field())), .notes)
        XCTAssertFalse([field("send"), field(), field(before: "Hi,\n")].contains { DictationDestination.guess(for: $0) == .notes })
        XCTAssertEqual(DictationDestination.format("a. b", as: .notes), "a. b")
        var choice = DictationDestination.automatic
        for _ in 0..<DictationDestination.allCases.count { choice = choice.next }
        XCTAssertEqual(choice, .automatic)
    }

    func testMyStyleGainsTheOccasionsGuideOnlyWhenTheOccasionIsKnown() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)
        let usual = MyStyleProfile.current(register: .normal, defaults: defaults)
        XCTAssertEqual(usual.guide, MyStyleProfile.seedGuide)
        let chat = MyStyleProfile.current(register: .chat, defaults: defaults)
        XCTAssertTrue(chat.guide.hasPrefix(MyStyleProfile.seedGuide))
        XCTAssertTrue(chat.guide.contains("chat"))
        XCTAssertEqual(chat.samples, usual.samples)
        defaults?.set("Write chats like a pirate.", forKey: WritingRegister.chat.guideKey)
        XCTAssertTrue(MyStyleProfile.current(register: .chat, defaults: defaults).guide.hasSuffix("Write chats like a pirate."))
        XCTAssertNotEqual(
            MyStyleProfile.current(register: .email, defaults: defaults).guide,
            MyStyleProfile.current(register: .notes, defaults: defaults).guide
        )
    }
}
