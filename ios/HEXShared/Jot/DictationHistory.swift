import Foundation

/// One finished dictation: what was inserted and what was said.
nonisolated struct DictationHistoryEntry: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var date = Date()
    /// What Jot wrote.
    var text: String
    /// What the speech model heard, before commands, cleanup and style.
    var original: String
    var failedInstructions: [String] = []
    /// When spoken edits changed it: the text as dictated, which "keep the original" restores.
    var beforeInstructions: String?
    /// Paragraphs he marked while speaking it.
    var bookmarks: [JotBookmarkMark]?
    /// Why the spoken instructions were left out.
    var instructionNote: String?
    /// Why My style wasn't used, when it was asked for.
    var styleNote: String?

    fileprivate func redactedForHistory() -> Self {
        var safe = self
        let redact = JotAutofillPrivacy.redactCardNumbers
        safe.text = redact(text)
        safe.original = redact(original)
        safe.beforeInstructions = beforeInstructions.map(redact)
        safe.failedInstructions = failedInstructions.map(redact)
        safe.instructionNote = instructionNote.map(redact)
        safe.styleNote = styleNote.map(redact)
        safe.bookmarks = bookmarks?.filter {
            redact($0.paragraph) == $0.paragraph && redact($0.name ?? "") == ($0.name ?? "")
        }
        return safe
    }

    /// What there is to say about it, in History and the keyboard's bar.
    var notes: [String] {
        (instructionNote.map { [$0] } ?? []) + failedInstructions.map { "Couldn't apply: \($0)" }
            + (styleNote.map { [$0] } ?? [])
    }
}

extension DictationPipeline.Stages {
    var historyEntry: DictationHistoryEntry {
        DictationHistoryEntry(
            text: formatted,
            original: heard,
            // A declined instruction is already named in the note.
            failedInstructions: commandFailures.filter { instructionDecline?.instructions.contains($0) != true },
            beforeInstructions: beforeInstructions,
            bookmarks: bookmarks.isEmpty ? nil : bookmarks,
            instructionNote: instructionDecline.map { InstructionWriter.declinedNote($0.instructions) }
                ?? instructionFailure.map { "Instructions left out: \($0)" }
                // An instruction such as "delete all that" may leave nothing; say so.
                ?? (usedCommands && !spokenInstructions.isEmpty && formatted.isEmpty
                    ? "Your instructions left nothing to insert" : nil),
            styleNote: styleFallback?.note
        )
    }

    /// With the id its record has, when it has one.
    func historyEntry(id: UUID?) -> DictationHistoryEntry {
        var entry = historyEntry
        if let id { entry.id = id }
        return entry
    }

    /// What the keyboard's bar says after inserting it, if anything.
    var note: String? { historyEntry.notes.first }
}

/// History, on this iPhone only: one file per dictation in the App Group, so the app and the
/// keyboard can both add without either overwriting the other.
nonisolated struct DictationHistory {
    static let limit = 200

    let folder: URL?

    init(folder: URL? = DictationHistory.sharedFolder) {
        self.folder = folder
    }

    static var sharedFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)?
            .appendingPathComponent("History", isDirectory: true)
    }

    func add(_ entry: DictationHistoryEntry) {
        guard let folder, !entry.original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = try? JSONEncoder().encode(entry.redactedForHistory()) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The name sorts by time, so reading the newest needs no other index.
        let name = String(format: "%017.3f-%@.json", entry.date.timeIntervalSince1970, entry.id.uuidString)
        try? data.write(
            to: folder.appendingPathComponent(name),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
        for old in files().dropFirst(Self.limit) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// Newest first.
    func entries(limit: Int = DictationHistory.limit) -> [DictationHistoryEntry] {
        files().prefix(limit).compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(DictationHistoryEntry.self, from: $0) }
        }.map { $0.redactedForHistory() }
    }

    func delete(_ id: UUID) {
        for url in files() where url.lastPathComponent.contains(id.uuidString) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func files() -> [URL] {
        guard let folder,
              let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return all.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// The old Jot app left its last 20 dictations in the App Group for its keyboard
    /// (`transcript-history.json`). Brought in once; the old file is then removed.
    func importOldJotHistory() {
        guard let folder else { return }
        let url = folder.deletingLastPathComponent().appendingPathComponent("transcript-history.json")
        struct Old: Decodable {
            let id: UUID
            let text: String
            let createdAt: Date
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url), let old = try? decoder.decode([Old].self, from: data) else { return }
        for entry in old {
            add(DictationHistoryEntry(id: entry.id, date: entry.createdAt, text: entry.text, original: entry.text))
        }
        try? FileManager.default.removeItem(at: url)
    }
}
