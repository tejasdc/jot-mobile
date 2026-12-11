import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// His thnkr.ing vocabulary (thesaurus terms, people and learned names) as Jot keeps it on the
/// phone, and the words Jot has learned that are still to be sent back. One file each in the App
/// Group, so the keyboard writes them and the app's dictation reads them.
nonisolated struct JotVocabulary {
    struct Entry: Codable, Equatable, Sendable {
        var term: String
        var heard: [String]?
    }

    /// A speech rule thnkr.ing has proven by replaying it over his recordings.
    struct Correction: Codable, Equatable, Sendable {
        var term: String
        var heard: [String]
        var skipWhenFollowedBy: [String]?
    }

    struct Payload: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Entry]
        var corrections: [Correction]
        /// Words for Parakeet to listen for, on top of the ones he picked (`JotSpeechList`).
        var speechList: [Entry]?
        /// More instructions for My style.
        var rewritePrompt: String?
    }

    /// Words to send, kept with their action ID until thnkr.ing accepts them.
    struct Outgoing: Codable, Equatable, Sendable {
        var actionId: String
        var entries: [Entry]
    }

    static let batchLimit = 50
    /// Terms that are everyday words as often as names: never given a capital by themselves.
    static let everydayWords: Set<String> = [
        "art", "bill", "can", "chase", "frank", "grace", "hope", "mark", "may", "pat", "rose", "run", "sun", "will",
    ]

    let folder: URL?

    init(folder: URL? = JotVocabulary.sharedFolder) { self.folder = folder }

    static var sharedFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)?
            .appendingPathComponent("Vocabulary", isDirectory: true)
    }

    // MARK: What came from thnkr.ing

    var payload: Payload? { read("thinkering.json") }
    var etag: String? { read("etag-2.json") }

    func save(_ payload: Payload, etag: String?) {
        write(payload, to: "thinkering.json")
        write(etag ?? "", to: "etag-2.json")
        NotificationCenter.default.post(name: JotSpeechList.changed, object: nil)
    }

    /// The names the keys treat as his own words, like contact names.
    func keyboardTerms() -> [String] {
        (payload?.entries ?? []).map(\.term).filter { !$0.isEmpty && !Self.everydayWords.contains($0.lowercased()) }
    }

    /// The names dictation may put in by sound. A name that is also an ordinary word ("Queen")
    /// is left out: sound matching turned "Quen" (Qwen) into it. The keys still know it as his.
    func soundAlikeTerms() -> [String] {
        let terms = keyboardTerms()
        #if canImport(UIKit)
        return SoundAlikeCache.shared.terms(from: terms) { word in
            UITextChecker().rangeOfMisspelledWord(
                in: word, range: NSRange(location: 0, length: word.utf16.count),
                startingAt: 0, wrap: false, language: "en_US"
            ).location == NSNotFound
        }
        #else
        return terms
        #endif
    }

    /// Only the proven rules rewrite dictation. A rule that depends on the next word is left to
    /// thnkr.ing, which can check it.
    func corrections() -> [DictationCorrection] {
        (payload?.corrections ?? []).filter { $0.skipWhenFollowedBy?.isEmpty != false }.flatMap { rule in
            rule.heard.map { DictationCorrection(heard: $0, meant: rule.term) }
        }
    }

    // MARK: What Jot learned

    private var queued: [String] { read("learned.json") ?? [] }
    var outgoing: Outgoing? { read("outgoing.json") }

    /// A word he added, or typed often enough for the keyboard to keep.
    func learned(_ raw: String) {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...80).contains(word.count), word.contains(where: \.isLetter),
              !(payload?.entries ?? []).contains(where: { $0.term.caseInsensitiveCompare(word) == .orderedSame }),
              !queued.contains(word)
        else { return }
        write(Array((queued + [word]).suffix(500)), to: "learned.json")
    }

    /// The batch to send now: the one already under way, else a new one from the queue.
    func nextBatch() -> Outgoing? {
        if let outgoing { return outgoing }
        let words = Array(queued.prefix(Self.batchLimit))
        guard !words.isEmpty else { return nil }
        let batch = Outgoing(actionId: UUID().uuidString.lowercased(), entries: words.map { Entry(term: $0) })
        write(batch, to: "outgoing.json")
        return batch
    }

    /// thnkr.ing has the batch, or will never take it.
    func finished(_ batch: Outgoing) {
        let sent = Set(batch.entries.map(\.term))
        write(queued.filter { !sent.contains($0) }, to: "learned.json")
        if let folder { try? FileManager.default.removeItem(at: folder.appendingPathComponent("outgoing.json")) }
    }

    func read<T: Decodable>(_ name: String) -> T? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func write<T: Encodable>(_ value: T, to name: String) {
        guard let folder, let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Checking a thousand names against the dictionary is done once per list, not per dictation.
nonisolated private final class SoundAlikeCache: @unchecked Sendable {
    static let shared = SoundAlikeCache()
    private let lock = NSLock()
    private var last: (input: [String], output: [String])?

    func terms(from input: [String], isOrdinary: (String) -> Bool) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if let last, last.input == input { return last.output }
        let output = input.filter { !isOrdinary($0.lowercased()) }
        last = (input, output)
        return output
    }
}
