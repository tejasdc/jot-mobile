import SwiftUI
import UIKit

/// Home › History: what was dictated, newest first, with what was said beside what Jot wrote.
struct DictationHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [DictationHistoryEntry] = []
    @State private var search = ""
    @State private var copiedID: UUID?
    @State private var confirmingClear = false

    private let history = DictationHistory()

    private var shown: [DictationHistoryEntry] {
        guard !search.isEmpty else { return entries }
        return entries.filter {
            $0.text.localizedCaseInsensitiveContains(search) || $0.original.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "No dictations yet",
                        systemImage: "clock",
                        description: Text("What you dictate is kept here, on this iPhone only.")
                    )
                } else {
                    List {
                        ForEach(shown) { entry in
                            row(entry)
                        }
                        .onDelete { offsets in
                            for entry in offsets.map({ shown[$0] }) { history.delete(entry.id) }
                            entries = history.entries()
                        }
                    }
                    .searchable(text: $search)
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear", role: .destructive) { confirmingClear = true }
                        .disabled(entries.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Clear history?", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) {
                    history.clear()
                    entries = []
                }
            }
        }
        .onAppear { entries = history.entries() }
    }

    private func row(_ entry: DictationHistoryEntry) -> some View {
        let differs = entry.original != entry.text
        return VStack(alignment: .leading, spacing: 8) {
            Text(entry.text.isEmpty ? "Nothing was written" : entry.text)
                .textSelection(.enabled)
            if differs {
                DisclosureGroup("Original") {
                    Text(entry.original)
                        .foregroundStyle(HexTheme.textMuted)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline)
            }
            ForEach(entry.notes, id: \.self) { note in
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(HexTheme.textMuted)
            }
            HStack(spacing: 16) {
                Text(entry.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(HexTheme.textMuted)
                Spacer()
                if differs {
                    Button("Use original") { copy(entry.original, entry.id) }
                }
                Button(copiedID == entry.id ? "Copied" : "Copy") { copy(entry.text, entry.id) }
                    .disabled(entry.text.isEmpty)
                ShareLink(item: entry.text.isEmpty ? entry.original : entry.text) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share")
            }
            .font(.subheadline)
            // Each button takes its own taps inside a list row.
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    /// Onto the clipboard, where the keyboard's Paste offers it.
    private func copy(_ text: String, _ id: UUID) {
        UIPasteboard.general.string = text
        KeyboardClipboardTracker().markOwnedCopy()
        copiedID = id
    }
}
