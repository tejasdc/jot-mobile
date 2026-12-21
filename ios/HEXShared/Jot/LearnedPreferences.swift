import Foundation

/// One dictation and what became of it: what was heard, what Jot inserted, how he changed it.
nonisolated struct LearningPair: Codable, Identifiable, Equatable, Sendable {
    fileprivate func redactedForPersistence() -> LearningPair {
        var safe = self
        func redact(_ value: String) -> String { JotAutofillPrivacy.redactCardNumbers(value) }
        safe.heard = redact(heard)
        safe.inserted = redact(inserted)
        safe.final = final.map(redact)
        safe.outcome = redact(outcome)
        safe.changes = changes.map { .init(from: redact($0.from), to: redact($0.to)) }
        safe.style = redact(style)
        safe.destination = redact(destination)
        safe.source = redact(source)
        return safe
    }

    struct Change: Codable, Equatable, Sendable {
        var from: String
        var to: String
    }

    var id = UUID()
    var date = Date()
    var heard: String
    var inserted: String
    /// His version of it, when the whole text is known (a pasted correction, or edits that applied cleanly).
    var final: String?
    /// kept, edited, rewritten, undone, deleted or redictated (Hex's words for it).
    var outcome: String
    var changes: [Change] = []
    /// The dictation style it was written in.
    var style: String
    /// Where it went: email, chat or plain.
    var destination: String
    /// keyboard (watched automatically) or pasted (he gave the corrected text).
    var source: String
    /// The id of the dictation's record and History entry.
    var dictation: UUID?
}

/// The pairs, on this iPhone only: one file each in the App Group, so the keyboard writes and
/// the app reads without either overwriting the other.
nonisolated struct LearningLedger {
    static let limit = 500
    let folder: URL?

    init(folder: URL? = LearningLedger.sharedFolder) { self.folder = folder }

    static var sharedFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)?
            .appendingPathComponent("Learning", isDirectory: true)
    }

    func add(_ pair: LearningPair) {
        let safePair = pair.redactedForPersistence()
        guard let folder, let data = try? JSONEncoder().encode(safePair) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = String(format: "%017.3f-%@.json", safePair.date.timeIntervalSince1970, safePair.id.uuidString)
        try? data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        for old in files().dropFirst(Self.limit) { try? FileManager.default.removeItem(at: old) }
    }

    /// Newest first.
    func pairs(limit: Int = LearningLedger.limit) -> [LearningPair] {
        files().prefix(limit).compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(LearningPair.self, from: $0) }
        }.map { $0.redactedForPersistence() }
    }

    func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// One JSON object per line, for tuning the rewrite prompt on a computer.
    func exportLines() -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return pairs().reversed().compactMap { try? encoder.encode($0) }
            .compactMap { String(data: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    private func files() -> [URL] {
        guard let folder,
              let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// What My style is told about how he corrects it; empty until there is something to say.
    func promptBlock() -> String { LearnedPreferences.block(from: pairs(limit: 120)) }
}

/// Turns his corrections into the lines My style's prompt carries. Only what he did more than
/// once becomes a rule; single corrections are shown as examples instead.
nonisolated enum LearnedPreferences {
    static let maxCharacters = 1400

    static func block(from pairs: [LearningPair]) -> String {
        var counts: [String: (change: LearningPair.Change, count: Int)] = [:]
        for pair in pairs where ["edited", "rewritten"].contains(pair.outcome) {
            for change in pair.changes {
                let key = change.from.lowercased() + "\u{1}" + change.to.lowercased()
                counts[key, default: (change, 0)].count += 1
            }
        }
        let rules = counts.values.filter { $0.count >= 2 }.sorted { $0.count > $1.count }.prefix(6)
            .map { rule in
                rule.change.to.isEmpty ? "- He removes “\(rule.change.from)”."
                    : rule.change.from.isEmpty ? "- He adds “\(rule.change.to)”."
                    : "- He changes “\(rule.change.from)” to “\(rule.change.to)”."
            }

        let mine = pairs.filter { $0.style == "myStyle" && words($0.heard) <= 60 }
        // Only a text he gave in full is a target; edits the keyboard saw cover part of it.
        let corrected = mine.filter { $0.source == "pasted" && $0.final != nil && $0.final != $0.inserted }.prefix(2).map {
            "Input: \($0.heard)\nYour output: \($0.inserted)\nWhat he wanted: \($0.final ?? "")"
        }
        // Unchanged is not accepted: it may have been sent, abandoned or left unseen. Not taught.
        guard !rules.isEmpty || !corrected.isEmpty else { return "" }

        var text = "What he has taught you from his own corrections:"
        if !rules.isEmpty { text += "\n" + rules.joined(separator: "\n") }
        for example in corrected { text += "\n\n" + example }
        return text.count <= maxCharacters ? text : String(text.prefix(maxCharacters))
    }

    private static func words(_ text: String) -> Int {
        text.split { $0.isWhitespace }.count
    }
}
