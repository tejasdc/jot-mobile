// Stand-ins used only by scripts/linux-check.sh. Never part of the app.
import Foundation

enum KeyboardBridge {
    nonisolated(unsafe) static let sharedDefaults: UserDefaults? = UserDefaults(suiteName: "jot-linux")
    static let appGroup = "jot-linux"
    static func defaults(suiteName: String) -> UserDefaults? { UserDefaults(suiteName: suiteName) }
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

// The compressed word-list format needs Apple's Compression; English's list is plain text.
nonisolated struct CompactValidWords {
    init?(base: UnsafePointer<UInt8>, byteCount: Int) { return nil }
    func contains(_ word: String) -> Bool { false }
}
