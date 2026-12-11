import Foundation

/// What a keyboard is told about where its text goes, and how Jot formats for it.
///
/// iOS never tells a keyboard which app it is in. It shows the text box's own settings (the
/// return key, the keyboard type, the content type) and the text around the cursor, so Jot
/// reads those, and remembers the destination he picks for a box with the same settings. The
/// destination also names the occasion My style writes for (`WritingRegister`); Notes is only
/// ever his choice, never a guess.
enum DictationDestination: String, CaseIterable, Sendable {
    case automatic, email, chat, plain, notes

    var title: String {
        switch self {
        case .automatic: String(localized: "Format: Automatic")
        case .email: String(localized: "Format: Email")
        case .chat: String(localized: "Format: Chat")
        case .plain: String(localized: "Format: As spoken")
        case .notes: String(localized: "Format: Notes")
        }
    }

    var next: DictationDestination {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// The text box's settings, as names (`UIReturnKeyType` and friends turned into words by the keyboard).
    struct Field: Equatable, Sendable {
        var returnKey = "default"
        var keyboardType = "default"
        var contentType = ""
        var isSecure = false
        var before = ""

        /// Boxes with the same settings share one remembered choice.
        var signature: String { "\(returnKey)|\(keyboardType)|\(contentType)" }
    }

    private static let emailCues = try! NSRegularExpression(
        pattern: #"(^|\n)\s*(dear |hi |hello |hey )[^\n]{0,40}[,!]?\s*$|(^|\n)(best|regards|kind regards|thanks|thank you|cheers|sincerely)[,.]?\s*$|sent from my|^(on|\w+, ).{5,60} wrote:$"#,
        options: [.caseInsensitive, .anchorsMatchLines]
    )

    /// What Jot treats the box as when he hasn't chosen.
    static func guess(for field: Field) -> DictationDestination {
        if field.isSecure || field.keyboardType == "emailAddress" || field.keyboardType == "URL"
            || field.contentType == "emailAddress" { return .plain }
        let tail = String(field.before.suffix(400))
        let range = NSRange(tail.startIndex..., in: tail)
        if emailCues.firstMatch(in: tail, range: range) != nil { return .email }
        // Chat boxes show a Send key; Mail, Notes and documents show Return.
        if ["send", "go"].contains(field.returnKey) { return .chat }
        return .plain
    }

    /// The choice he made, else the guess.
    static func resolve(_ choice: DictationDestination, for field: Field) -> DictationDestination {
        choice == .automatic ? guess(for: field) : choice
    }

    // MARK: Formatting

    static func format(_ text: String, as destination: DictationDestination) -> String {
        switch destination {
        case .automatic, .plain, .notes: text
        case .chat: chat(text)
        case .email: email(text)
        }
    }

    /// A lone short sentence reads as a text message without its full stop; questions,
    /// exclamations, lists and several sentences keep theirs.
    private static func chat(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("."), !trimmed.hasSuffix(".."), !trimmed.contains("\n") else { return text }
        let body = trimmed.dropLast()
        let inner = body.filter { ".!?".contains($0) }
        guard inner.isEmpty else { return text }
        return String(body)
    }

    /// Every sentence starts with a capital and every paragraph ends in punctuation.
    private static func email(_ text: String) -> String {
        let paragraphs = text.components(separatedBy: "\n").map { line -> String in
            let body = line.trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty, !body.hasPrefix("-"), !body.hasPrefix("•") else { return line }
            var out = ""
            var capitalizeNext = true
            for character in line {
                if capitalizeNext, character.isLetter {
                    out += character.uppercased()
                    capitalizeNext = false
                } else {
                    out.append(character)
                    if !character.isWhitespace, !character.isLetter { capitalizeNext = ".!?".contains(character) }
                    else if character.isLetter { capitalizeNext = false }
                }
            }
            let end = out.trimmingCharacters(in: .whitespaces).last
            // A greeting line ("Hi Sam,") and a sign-off end in a comma and are left so.
            if let end, !".!?,:;)\"'".contains(end), out.split(separator: " ").count > 3 { out += "." }
            return out
        }
        return paragraphs.joined(separator: "\n")
    }

    // MARK: His choice, remembered per kind of box

    private static let storeKey = "jot.destination.choices"

    static func choice(for field: Field, in defaults: UserDefaults) -> DictationDestination {
        let saved = defaults.dictionary(forKey: storeKey) as? [String: String]
        return saved?[field.signature].flatMap(DictationDestination.init(rawValue:)) ?? .automatic
    }

    static func remember(_ choice: DictationDestination, for field: Field, in defaults: UserDefaults) {
        var saved = (defaults.dictionary(forKey: storeKey) as? [String: String]) ?? [:]
        saved[field.signature] = choice == .automatic ? nil : choice.rawValue
        defaults.set(saved, forKey: storeKey)
    }
}
