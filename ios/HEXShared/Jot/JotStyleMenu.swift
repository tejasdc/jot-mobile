import Foundation

/// The Jot key menu's additions, drawn with the same rows as the language and style choices.
@MainActor
struct JotStyleMenu {
    var recentDictations: [String] = []
    var onInsertRecent: ((String) -> Void)?
    var onRewriteSelection: (() -> Void)?

    struct Row {
        let title: String
        var chevron = false
        var showsTopDivider = false
        let action: () -> Void
    }

    func styleRows(showHistory: @escaping () -> Void) -> [Row] {
        var rows: [Row] = []
        if let onRewriteSelection {
            rows.append(Row(title: String(localized: "Rewrite selection"), showsTopDivider: true, action: onRewriteSelection))
        }
        if !recentDictations.isEmpty {
            rows.append(Row(
                title: String(localized: "History"),
                chevron: true,
                showsTopDivider: onRewriteSelection == nil,
                action: showHistory
            ))
        }
        return rows
    }

    var historyRows: [Row] {
        recentDictations.map { text in
            let line = text.replacingOccurrences(of: "\n", with: " ")
            let title = line.count > 28 ? String(line.prefix(27)) + "…" : line
            return Row(title: title) { onInsertRecent?(text) }
        }
    }
}
