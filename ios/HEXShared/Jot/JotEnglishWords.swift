import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Whether a spelling is an ordinary English word, by autocorrect's own line between a word and
/// a name (`AutocorrectEngine.isProperName`): not one the books capitalise 90% of the time
/// (`en.names`, the keyboard's list), and in the phone's English dictionary. Sound-alike spelling
/// never puts such a word in: it fixes names, and a synced "Queen" once replaced "Quen" (Qwen).
/// The typing model can't say this: it also holds names ("Vercel", "Qwen").
///
/// `scripts/linux-check.sh` has no phone dictionary; there a word is ordinary when the books
/// write it both ways (it is on that list, as "queen" is).
nonisolated enum JotEnglishWords {
    private static let nameShare = 90
    private static let names = namesURL.flatMap { HexWordList(url: $0) }
    private static let known = Known()

    static func isOrdinary(_ word: String) -> Bool {
        let lower = word.lowercased()
        // Each name is looked up once, not once a dictation.
        return known.value(lower) {
            let share = names?.value(of: lower)
            if let share, share >= nameShare { return false }
            #if canImport(UIKit)
            return UITextChecker().rangeOfMisspelledWord(
                in: lower, range: NSRange(location: 0, length: lower.utf16.count),
                startingAt: 0, wrap: false, language: "en_US"
            ).location == NSNotFound
            #else
            return share != nil
            #endif
        }
    }

    /// The list is the keyboard's; the app reads it from the keyboard inside it.
    private static var namesURL: URL? {
        if let url = Bundle.main.url(forResource: "en", withExtension: "names") { return url }
        return Bundle.main.builtInPlugInsURL
            .flatMap { Bundle(url: $0.appendingPathComponent("HEXKeyboard.appex")) }?
            .url(forResource: "en", withExtension: "names")
    }

    private final class Known: @unchecked Sendable {
        private let lock = NSLock()
        private var words: [String: Bool] = [:]

        func value(_ word: String, read: () -> Bool) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if let value = words[word] { return value }
            let value = read()
            words[word] = value
            return value
        }
    }
}
