import SwiftUI
import UIKit

@MainActor
func jotHistoryCard(isPresented: Binding<Bool>) -> some View {
    SettingsCard {
        Button {
            isPresented.wrappedValue = true
        } label: {
            SettingsLinkLabel(title: String(localized: "History"), icon: "clock")
        }
        .buttonStyle(.plain)
        .sheet(isPresented: isPresented) {
            DictationHistoryView()
        }
    }
}

/// Home › History, as Jot's ledger: numbered entries on ruled ink, newest first, with what
/// was said beside what Jot wrote.
struct DictationHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [DictationHistoryEntry] = []
    @State private var search = ""
    @State private var copiedID: UUID?
    @State private var confirmingClear = false
    @State private var correcting: DictationHistoryEntry?
    @State private var records: [UUID: DictationRecord] = [:]
    @State private var explaining: DictationRecord?
    @State private var exporting = false

    private let history = DictationHistory()

    private var shown: [DictationHistoryEntry] {
        guard !search.isEmpty else { return entries }
        return entries.filter {
            $0.text.localizedCaseInsensitiveContains(search) || $0.original.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JotLedger.ink.ignoresSafeArea()
                JotLedgerRules().ignoresSafeArea()
                if entries.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(shown) { entry in
                            row(entry)
                                .listRowBackground(JotLedger.ink)
                                .listRowSeparatorTint(JotLedger.rule)
                                .listSectionSeparator(.hidden)
                        }
                        .onDelete { offsets in
                            for entry in offsets.map({ shown[$0] }) { delete(entry) }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .searchable(text: $search)
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(JotLedger.ink, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear", role: .destructive) { confirmingClear = true }
                        .disabled(entries.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .secondaryAction) {
                    // The corrections Jot has learned from, for tuning its prompt on a computer.
                    ShareLink(item: LearningLedger().exportLines(), subject: Text("Gari learning data")) {
                        Text("Share learning data")
                    }
                }
                ToolbarItem(placement: .secondaryAction) {
                    // Every keyboard dictation's record and recording, for replaying elsewhere.
                    Button(exporting ? "Preparing…" : "Share dictation records") { export() }
                        .disabled(exporting)
                }
            }
            .confirmationDialog("Clear history?", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) {
                    history.clear()
                    DictationRecords().clear()
                    entries = []
                    records = [:]
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            entries = history.entries()
            records = Dictionary(DictationRecords().all().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        .sheet(item: $explaining) { DictationRecordView(record: $0) }
        .sheet(item: $correcting) { entry in CorrectionView(entry: entry) }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("— no entries —")
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .tracking(2)
                .foregroundStyle(.white.opacity(0.55))
            Text("What you dictate is kept here, on this iPhone only.")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.45))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ entry: DictationHistoryEntry) -> some View {
        let differs = entry.original != entry.text
        // Counted from the oldest kept, so a new dictation takes the next number.
        let number = (entries.firstIndex(of: entry)).map { entries.count - $0 } ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(String(format: "#%04d", number))
                    .foregroundStyle(JotLedger.amber)
                Text("·").foregroundStyle(.white.opacity(0.3))
                Text(entry.date, format: .dateTime.month().day().hour().minute())
                    .foregroundStyle(.white.opacity(0.58))
            }
            .font(.system(.footnote, design: .monospaced).weight(.bold))

            Text(entry.text.isEmpty ? "— nothing written —" : entry.text)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineSpacing(3)
                .textSelection(.enabled)

            if differs {
                DisclosureGroup {
                    Text(entry.original)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text("AS SAID")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            if let record = records[entry.id] {
                action("HOW THIS WAS MADE") { explaining = record }
                    .buttonStyle(.borderless)
            }
            ForEach(entry.notes, id: \.self) { note in
                Text(note)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(JotLedger.amber.opacity(0.8))
            }
            HStack(spacing: 18) {
                action(copiedID == entry.id ? "COPIED" : "COPY") { copy(entry.text, entry.id) }
                    .disabled(entry.text.isEmpty)
                if differs {
                    action("USE ORIGINAL") { copy(entry.original, entry.id) }
                }
                ShareLink(item: entry.text.isEmpty ? entry.original : entry.text) {
                    label("SHARE")
                }
                action("I FIXED IT") { correcting = entry }
                action("DELETE", color: .red) { delete(entry) }
                Spacer()
            }
            // Each button takes its own taps inside a list row.
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 10)
    }

    private func label(_ title: String, color: Color = .white.opacity(0.6)) -> some View {
        Text(title)
            .font(JotLedger.labelFont())
            .tracking(1.2)
            .foregroundStyle(color)
    }

    private func action(_ title: String, color: Color = .white.opacity(0.6), perform: @escaping () -> Void) -> some View {
        Button(action: perform) { label(title, color: color) }
    }

    private func delete(_ entry: DictationHistoryEntry) {
        history.delete(entry.id)
        DictationRecords().delete(entry.id)
        records[entry.id] = nil
        entries = history.entries()
    }

    private func export() {
        exporting = true
        Task {
            let url = await Task.detached(priority: .userInitiated) { ExportedDictations.make() }.value
            exporting = false
            if let url { ShareSheet.present([url]) }
        }
    }

    /// Onto the clipboard, where the keyboard's Paste offers it.
    private func copy(_ text: String, _ id: UUID) {
        UIPasteboard.general.string = text
        KeyboardClipboardTracker().markOwnedCopy()
        copiedID = id
    }
}

private struct CorrectionView: View {
    @Environment(\.dismiss) private var dismiss
    let entry: DictationHistoryEntry
    @State private var corrected: String
    @State private var teaching: Task<Void, Never>?
    @State private var couldNotCheckPrivateDetails = false

    init(entry: DictationHistoryEntry) {
        self.entry = entry
        _corrected = State(initialValue: entry.text)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Paste or type your correction. Gari learns from what you choose to teach it.")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.6))
                TextEditor(text: $corrected)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(JotLedger.inkSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                Button("Paste from clipboard") {
                    if let text = UIPasteboard.general.string { corrected = text }
                }
                .tint(JotLedger.amber)
            }
            .disabled(teaching != nil)
            .padding(16)
            .background(JotLedger.ink.ignoresSafeArea())
            .navigationTitle("What it should have been")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(teaching == nil ? "Teach Gari" : "Checking…", action: teach)
                        .disabled(teaching != nil || corrected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Correction wasn’t saved", isPresented: $couldNotCheckPrivateDetails) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Gari couldn’t check your private Autofill details. You can try again.")
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear { teaching?.cancel() }
    }

    private func teach() {
        let correction = JotPastedCorrection(heard: entry.original, inserted: entry.text, final: corrected)
        let authentication = JotAutofillCorrectionAuthentication()
        teaching = Task {
            let redacted = await withTaskCancellationHandler {
                await Task.detached {
                    JotAutofillStore(correctionAuthentication: authentication).redactCorrection(correction)
                }.value
            } onCancel: {
                authentication.invalidate()
            }
            guard !Task.isCancelled else { return }
            teaching = nil
            guard let redacted else {
                couldNotCheckPrivateDetails = true
                return
            }
            JotLearning.shared.addPasted(entryID: entry.id, correction: redacted, style: KeyboardBridge().style.rawValue)
            dismiss()
        }
    }
}
