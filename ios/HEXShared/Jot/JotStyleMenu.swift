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
        if let onUseApplePasswords {
            rows.append(Row(title: String(localized: "Passwords"), action: onUseApplePasswords))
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
