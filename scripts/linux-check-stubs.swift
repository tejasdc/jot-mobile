// Stand-ins used only by scripts/linux-check.sh. Never part of the app.
import Foundation

enum KeyboardBridge {
    nonisolated(unsafe) static let sharedDefaults: UserDefaults? = UserDefaults(suiteName: "jot-linux")
    static let appGroup = "jot-linux"
    static func defaults(suiteName: String) -> UserDefaults? { UserDefaults(suiteName: suiteName) }
}

/// Apple's sentence tokenizer, close enough for the tests' plain sentences.
final class NLTokenizer {
    enum Unit { case sentence }
    var string: String = ""
    init(unit: Unit) {}

    func tokens(for range: Range<String.Index>) -> [Range<String.Index>] {
        var tokens: [Range<String.Index>] = []
        var start = range.lowerBound
        var index = range.lowerBound
        while index < range.upperBound {
            let character = string[index]
            index = string.index(after: index)
            let ends = character == "\n"
                || (".!?".contains(character) && (index == range.upperBound || string[index].isWhitespace))
            guard ends else { continue }
            while index < range.upperBound, string[index].isWhitespace { index = string.index(after: index) }
            tokens.append(start..<index)
            start = index
        }
        if start < range.upperBound { tokens.append(start..<range.upperBound) }
        return tokens
    }
}

/// Translation is off here; Apple's framework is not on Linux.
struct DictationTranslationSettings {
    var isEnabled: Bool { false }
    var targetLanguage: String { "ja" }
}
struct TranslationEngine: Sendable {}
struct TranslationFailure: Codable, Equatable, Sendable {}
struct TranslationOutcome: Sendable {
    var text: String? { nil }
    var failure: TranslationFailure? { nil }
}
enum DictationTranslator {
    @MainActor static func translate(
        _ text: String, source: Locale.Language? = nil, settings: DictationTranslationSettings, engine: TranslationEngine? = nil
    ) async -> TranslationOutcome { TranslationOutcome() }
}

// Hex's vocabulary, learned fixes and language tables, which pull in its autocorrect engine.
extension String {
    init(localized value: String) { self = value }
}
enum SpeechLanguagePicker {
    static func isEnglish(_ language: String?) -> Bool { language?.hasPrefix("en") ?? true }
}
struct DictationCorrection: Codable, Equatable, Sendable {
    var heard: String
    var meant: String
}
enum DictationText {
    static func phraseKey(_ text: String) -> String { text.lowercased() }
}
enum DictationCorrections {
    static func apply(_ corrections: [DictationCorrection], to text: String, maxWords: Int = 3) -> String { text }
    static func recognitionHints(vocabulary: [String], corrections: [DictationCorrection]) -> [String] { vocabulary }
    static func spellings(_ corrections: [DictationCorrection]) -> [String] { [] }
}
struct CustomVocabularySettings {
    var activeTerms: [String] { [] }
}
struct WordReplacementsSettings {
    static let maxWords = 6
    var activeCorrections: [DictationCorrection] { [] }
}
enum VocabularySpelling {
    static func apply(_ vocabulary: [String], to text: String) -> String { text }
}
enum SoundAlikeSpelling {
    static func apply(_ vocabulary: [String], to text: String, language: String) -> String { text }
}
