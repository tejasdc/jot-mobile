import SwiftUI

/// History › How this was made: one dictation's record, in the order it happened.
struct DictationRecordView: View {
    @Environment(\.dismiss) private var dismiss
    let record: DictationRecord

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    recording
                    speech
                    steps
                    writingModel
                    result
                    rewrites
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(JotLedger.ink.ignoresSafeArea())
            .navigationTitle("How this was made")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(JotLedger.ink, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var recording: some View {
        field("WHEN", record.date.formatted(date: .abbreviated, time: .standard))
        field("RECORDING", String(format: "%.1f seconds", record.recordingSeconds)
            + (DictationRecords().audio(record.id) == nil ? " · audio no longer kept" : " · audio kept"))
        field("STYLE", DictationStyle(rawValue: record.style)?.label ?? record.style)
    }

    @ViewBuilder private var speech: some View {
        field("SPEECH ENGINE", record.engine ?? "none finished")
        if let reason = record.parakeetNotUsed { field("WHY NOT PARAKEET", reason) }
        if let milliseconds = record.transcriptionMilliseconds { field("TRANSCRIBING TOOK", seconds(milliseconds)) }
        field("LIVE WORDS WHILE SPEAKING", record.livePreview ?? "none")
        field("SPEECH MODEL HEARD", record.speechText ?? "nothing")
        if let list = record.wordList { wordList(list) }
        if let failure = record.failure { field("FAILED", failure) }
        if record.sentWhileTyping {
            field("SENT WHILE TYPING", "The words went out as typed, with no second pass.")
        }
    }

    @ViewBuilder private func wordList(_ list: DictationRecord.WordList) -> some View {
        if !list.swaps.isEmpty {
            field("BEFORE YOUR SPEECH LIST", list.before)
            field("YOUR SPEECH LIST SWAPPED", list.swaps.map { "“\($0.from)” → “\($0.to)”" }.joined(separator: "\n"))
        }
        if let reason = list.notUsed {
            field("YOUR SPEECH LIST", "Not applied: \(words(reason))")
        } else if list.swaps.isEmpty {
            field("YOUR SPEECH LIST", "Listened for \(list.terms) words and swapped nothing")
        }
    }

    private func words(_ reason: DictationRecord.WordList.NotUsed) -> String {
        switch reason {
        case .multilingual: "it works with English Parakeet only"
        case .notDownloaded: "its model isn't downloaded yet"
        case .stillLoading: "its model was still loading"
        case .shortOfMemory: "the keyboard was short of memory"
        case .keyboardTooSmall: "its model doesn't fit the keyboard's memory limit"
        case .endedKeyboard: "iOS closed the keyboard twice while it ran, so it is off until the next update"
        case .memoryWarning: "iOS warned about memory"
        case .failed: "it failed"
        }
    }

    @ViewBuilder private var steps: some View {
        if let steps = record.steps {
            // Each step is shown only when it changed the text before it.
            let changes: [(String, String, String)] = [
                ("AFTER YOUR WORD FIXES", steps.fixed, steps.heard),
                ("AFTER YOUR VOCABULARY", steps.spelled, steps.fixed),
                ("AFTER COMMANDS AND CLEANUP", steps.tagged, steps.spelled),
                ("AFTER FURTHER CLEANUP", steps.cleaned, steps.tagged),
            ]
            if steps.heard != record.speechText { field("IN LATIN LETTERS", steps.heard) }
            ForEach(changes.filter { $0.1 != $0.2 }, id: \.0) { field($0.0, $0.1) }
            if let translated = steps.translated { field("TRANSLATED", translated) }
            if record.translationFailed { field("TRANSLATION", "Failed, so it went in as spoken.") }
            field("AFTER THE STYLE", steps.formatted)
            if let milliseconds = record.pipelineMilliseconds { field("THESE STEPS TOOK", seconds(milliseconds)) }
        }
    }

    @ViewBuilder private var writingModel: some View {
        if record.modelRuns.isEmpty {
            field("APPLE'S WRITING MODEL", record.styleFallback.map { "Didn't run: \($0)" } ?? "Didn't run")
        }
        ForEach(Array(record.modelRuns.enumerated()), id: \.offset) { _, run in
            field(run.purpose == .command ? "APPLE'S WRITING MODEL, FOR YOUR INSTRUCTIONS" : "APPLE'S WRITING MODEL, FOR MY STYLE",
                  "Took \(seconds(run.milliseconds))")
            field("GIVEN", run.input)
            if let output = run.output { field("ANSWERED", output) }
            if let error = run.error { field("NO ANSWER", error) }
            if let rejected = run.rejected { field("NOT USED", rejected) }
        }
        if let reason = record.instructionFailure { field("INSTRUCTIONS LEFT OUT", reason) }
        ForEach(record.commandFailures, id: \.self) { field("COMMAND NOT APPLIED", $0) }
    }

    @ViewBuilder private var result: some View {
        field("INSERTED", record.inserted ?? "not inserted")
        if let destination = record.destination { field("FORMATTED FOR", destination) }
        if record.edits.isEmpty { field("WHAT YOU DID NEXT", "nothing seen") }
        ForEach(Array(record.edits.enumerated()), id: \.offset) { _, edit in
            let changes = edit.changes.map { "“\($0.from)” → “\($0.to)”" }.joined(separator: "\n")
            field(edit.source == "pasted" ? "YOUR CORRECTION" : "WHAT YOU DID NEXT",
                  [edit.outcome, changes, edit.final ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
    }

    @ViewBuilder private var rewrites: some View {
        ForEach(Array((record.rewrites ?? []).enumerated()), id: \.offset) { _, rewrite in
            field(rewrite.source == .selection ? "REWRITE OF A SELECTION" : "REWRITE OF THIS DICTATION",
                  "\(rewrite.date.formatted(date: .omitted, time: .standard)) · took \(seconds(rewrite.milliseconds))")
            field("YOU ASKED", rewrite.instruction)
            field("GIVEN", rewrite.input)
            if let output = rewrite.output { field("ANSWERED", output) }
            if let reason = rewrite.notApplied { field("NOT USED", reason) }
            if rewrite.undone { field("THEN", "You undid it") }
        }
    }

    private func seconds(_ milliseconds: Int) -> String {
        String(format: "%.2f seconds", Double(milliseconds) / 1000)
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(JotLedger.labelFont())
                .tracking(1.2)
                .foregroundStyle(JotLedger.amber)
            Text(value)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
                .textSelection(.enabled)
        }
    }
}

/// The records and recordings as one zip, made by the system's own folder upload copy so
/// nothing is loaded into memory.
enum ExportedDictations {
    static func make() -> URL? {
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("dictation-export", isDirectory: true)
        try? manager.removeItem(at: work)
        let folder = work.appendingPathComponent("gari-dictations", isDirectory: true)
        let zip = work.appendingPathComponent("gari-dictations.zip")
        do {
            DictationRecords.flush()
            try DictationRecords().export(to: folder)
        } catch {
            return nil
        }
        var coordinationError: NSError?
        var made = false
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipped in
            made = (try? manager.copyItem(at: zipped, to: zip)) != nil
        }
        try? manager.removeItem(at: folder)
        return made ? zip : nil
    }
}
