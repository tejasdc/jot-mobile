import SwiftUI
import UIKit

/// The Jot key menu's additions, drawn with the same rows as the language and style choices.
@MainActor
struct JotStyleMenu {
    var recentDictations: [String] = []
    var onInsertRecent: ((String) -> Void)?
    /// Say what to change in the selection, or else in the last dictation.
    var onRewrite: (() -> Void)?
    var onRewriteSelection: (() -> Void)?
    /// Listen for this, or its undoing, for the selected word.
    var listenTitle: String?
    var onListen: (() -> Void)?
    var onUseApplePasswords: (() -> Void)?
    var destinationTitle: String?
    var onCycleDestination: (() -> Void)?

    struct Row {
        let title: String
        var chevron = false
        var showsTopDivider = false
        let action: () -> Void
    }

    func styleRows(showHistory: @escaping () -> Void) -> [Row] {
        var rows: [Row] = []
        if let onCycleDestination, let destinationTitle {
            rows.append(Row(title: destinationTitle, showsTopDivider: true, action: onCycleDestination))
        }
        if let onRewrite {
            rows.append(Row(title: String(localized: "Rewrite"), showsTopDivider: true, action: onRewrite))
        }
        if let onRewriteSelection {
            rows.append(Row(title: String(localized: "My style on selection"), action: onRewriteSelection))
        }
        if let onListen, let listenTitle {
            rows.append(Row(title: listenTitle, action: onListen))
        }
        if !recentDictations.isEmpty {
            rows.append(Row(
                title: String(localized: "History"),
                chevron: true,
                showsTopDivider: onRewrite == nil && onCycleDestination == nil,
                action: showHistory
            ))
        }
        return rows
    }

    /// The first page ends at the rows used while dictating (the styles and `styleRows`), then
    /// More, which holds Passwords and Hex's language, translation and Open Jot rows.
    func folded<View>(_ rows: [View], onMorePage: Bool, make: (Row) -> View, showMore: @escaping () -> Void) -> [View] {
        let kept = DictationStyle.allCases.count + styleRows {}.count
        let passwords = onUseApplePasswords.map { make(Row(title: String(localized: "Passwords"), action: $0)) }
        let rarer = (passwords.map { [$0] } ?? []) + Array(rows.dropFirst(kept))
        if onMorePage { return rarer }
        guard !rarer.isEmpty else { return rows }
        let more = Row(title: String(localized: "More"), chevron: true, showsTopDivider: true, action: showMore)
        return Array(rows.prefix(kept)) + [make(more)]
    }

    /// Rows squeezed under (or over) the key take the keyboard's whole height instead, beside
    /// the key, so a finger resting on it picks nothing.
    static func makeRoom(for rows: [UIView], in panel: UIView, beside key: CGRect, of bounds: CGRect) {
        guard let first = rows.first else { return }
        let padding = first.frame.minY
        let rowHeight = min(36, (bounds.height - 4 - 2 * padding) / CGFloat(rows.count))
        guard rowHeight > first.frame.height else { return }
        let size = CGSize(width: panel.frame.width, height: CGFloat(rows.count) * rowHeight + 2 * padding)
        let x = key.midX < bounds.midX ? key.maxX + 4 : key.minX - 4 - size.width
        let y = key.midY < bounds.midY ? 2 : bounds.height - 2 - size.height
        panel.frame = CGRect(origin: CGPoint(x: min(bounds.width - 6 - size.width, max(6, x)), y: max(2, y)), size: size)
        for (index, row) in rows.enumerated() {
            row.frame.origin.y = padding + CGFloat(index) * rowHeight
            row.frame.size.height = rowHeight
        }
    }

    var historyRows: [Row] {
        recentDictations.map { text in
            let line = text.replacingOccurrences(of: "\n", with: " ")
            let title = line.count > 28 ? String(line.prefix(27)) + "…" : line
            return Row(title: title) { onInsertRecent?(text) }
        }
    }
}

extension FullKeyboardPalette {
    var jotMenuBackground: UIColor {
        isDark ? JotLedger.uiColor(JotLedger.inkSoftHex) : KeyboardThemeColors.ledgerPaper.bubbleFill
    }

    var jotMenuCheckmark: UIColor {
        isDark ? JotLedger.amberUI : JotLedger.uiColor(0x795300)
    }

    func jotMenuRowFill(isPressed: Bool) -> UIColor {
        isPressed ? JotLedger.amberUI.withAlphaComponent(0.30) : JotLedger.menuSelectionUI
    }
}

extension JotLedger {
    static let menuSelectionUI = amberUI.withAlphaComponent(0.16)
    static let menuSelection = Color(uiColor: menuSelectionUI)
}
