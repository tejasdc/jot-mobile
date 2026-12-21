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
    var onFill: (() -> Void)?
    var onUseApplePasswords: (() -> Void)?
    var destinationTitle: String?
    var onCycleDestination: (() -> Void)?

    struct Row {
        let title: String
        var chevron = false
        var showsTopDivider = false
        let action: () -> Void
    }

    /// The first page holds only what is picked while dictating: Polished, My style, Verbatim
    /// (and the chosen style, so its checkmark shows), Rewrite, the selection's rows, Fill, and More.
    /// `rows` are Hex's: a row for every style, then language, translation and Open Jot.
    func folded<View>(
        _ rows: [View], selected: DictationStyle, onMorePage: Bool,
        make: (Row) -> View, show: @escaping (HexStyleMenuView.Page) -> Void
    ) -> [View] {
        let styles = Array(zip(DictationStyle.allCases, rows))
        let first: [DictationStyle] = [.polished, .myStyle, .verbatim]
        if onMorePage {
            return styles.filter { !first.contains($0.0) }.map(\.1)
                + rarerRows(show: show).map(make)
                + rows.dropFirst(styles.count)
        }
        let shown = first + (first.contains(selected) ? [] : [selected])
        let more = Row(title: String(localized: "More"), chevron: true, showsTopDivider: true) { show(.more) }
        let fill = onFill.map { Row(title: String(localized: "Fill"), showsTopDivider: true, action: $0) }
        return shown.compactMap { style in styles.first { $0.0 == style }?.1 }
            + dictationRows.map(make)
            + (fill.map { [make($0)] } ?? [])
            + [make(more)]
    }

    private var dictationRows: [Row] {
        var rows: [Row] = []
        if let onRewrite {
            rows.append(Row(title: String(localized: "Rewrite"), showsTopDivider: true, action: onRewrite))
        }
        if let onRewriteSelection {
            rows.append(Row(title: String(localized: "My style on selection"), action: onRewriteSelection))
        }
        if let onListen, let listenTitle {
            rows.append(Row(title: listenTitle, action: onListen))
        }
        return rows
    }

    private func rarerRows(show: @escaping (HexStyleMenuView.Page) -> Void) -> [Row] {
        var rows: [Row] = []
        if let onCycleDestination, let destinationTitle {
            rows.append(Row(title: destinationTitle, showsTopDivider: true, action: onCycleDestination))
        }
        if !recentDictations.isEmpty {
            rows.append(Row(title: String(localized: "History"), chevron: true, showsTopDivider: rows.isEmpty) { show(.history) })
        }
        if let onUseApplePasswords {
            rows.append(Row(title: String(localized: "Passwords"), action: onUseApplePasswords))
        }
        return rows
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
