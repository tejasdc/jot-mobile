import Foundation

/// The occasion his writing is for, which changes how My style writes it: a chat message is
/// not an email. iOS never says which app the keyboard is in, so it is read from what the
/// keyboard can see of the box (`DictationDestination`: its return key, its kind, the words
/// before the cursor) or set by him with the Format row in the Jot key menu. Anything the
/// keyboard can't tell is `normal`: his own style, as ever.
nonisolated enum WritingRegister: String, Codable, CaseIterable, Sendable {
    case normal, chat, email, notes

    /// Set by the keyboard, which alone can see the box he is writing in. The app has none.
    nonisolated(unsafe) static var provider: @Sendable () -> WritingRegister = { .normal }

    static func current() -> WritingRegister { provider() }

    init(_ destination: DictationDestination) {
        switch destination {
        case .chat: self = .chat
        case .email: self = .email
        case .notes: self = .notes
        case .automatic, .plain: self = .normal
        }
    }

    var title: String {
        switch self {
        case .normal: "your usual style"
        case .chat: "a chat message"
        case .email: "an email"
        case .notes: "notes"
        }
    }

    /// What is added to his My style guide for this occasion. He can replace each in the App
    /// Group (`guideKey`); these are only the starting points.
    var seedGuide: String {
        switch self {
        case .normal: ""
        case .chat: """
            This message is for a chat. Keep it short and relaxed: contractions, no greeting or \
            sign-off, no stiff sentence structure, one or two lines unless they said more.
            """
        case .email: """
            This is for an email. Write complete sentences and break paragraphs where the topic \
            turns. Add a greeting or a sign-off only if they said one. Polite, clear, not stiff.
            """
        case .notes: """
            These are notes the speaker is writing for themselves. Keep them terse: fragments are \
            fine, a list stays a list, drop pleasantries and filler.
            """
        }
    }

    var guideKey: String { "jot.myStyle.register.\(rawValue)" }

    func guide(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) -> String {
        defaults?.string(forKey: guideKey) ?? seedGuide
    }
}
