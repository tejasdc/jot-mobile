import SwiftUI
import UIKit

/// The Jot key's serif mark, using Hex's drawing entry point.
enum HexMarkPath {
    static func draw(in context: CGContext, rect: CGRect, color: UIColor, coreColor: UIColor?) {
        UIGraphicsPushContext(context)
        JotLedger.drawMark(in: rect, letter: coreColor ?? color, period: JotLedger.amberUI)
        UIGraphicsPopContext()
    }
}

extension FullKeyboardPalette {
    var stripHexFill: UIColor { theme == .ledger ? JotLedger.inkUI : upstreamStripHexFill }
    var stripHexPressedFill: UIColor { theme == .ledger ? JotLedger.uiColor(0x2A2A30) : upstreamStripHexPressedFill }
    var stripHexWarmFill: UIColor { theme == .ledger ? JotLedger.inkUI : upstreamStripHexWarmFill }
    var stripHexWarmPressedFill: UIColor { theme == .ledger ? JotLedger.uiColor(0x2A2A30) : upstreamStripHexWarmPressedFill }
    var stripMarkInk: UIColor { theme == .ledger ? .white : textBase }
    var actionText: UIColor { theme == .ledger ? JotLedger.inkUI : .white }

    var ledgerDisabledReturnFill: UIColor { theme == .ledger ? JotLedger.amberUI : actionDisabledFill }
    var ledgerDisabledReturnInk: UIColor {
        theme == .ledger ? JotLedger.inkUI.withAlphaComponent(0.55) : returnDisabledInk
    }

    func drawSpaceSignature(in frame: CGRect, language: String?) -> Bool {
        guard theme == .ledger else { return false }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let markFont = JotLedger.serifFont(size: min(18, frame.height * 0.44))
        let mark = NSMutableAttributedString(
            string: "Jot.",
            attributes: [.font: markFont, .foregroundColor: keyText, .paragraphStyle: paragraph]
        )
        mark.addAttribute(.foregroundColor, value: JotLedger.spacePeriod(isDark: isDark),
                          range: NSRange(location: 3, length: 1))
        let languageFont = UIFont.systemFont(ofSize: min(12, frame.height * 0.30), weight: .medium)
        let captionHeight = language == nil ? 0 : languageFont.lineHeight
        let markFrame = CGRect(
            x: frame.minX + 4, y: frame.midY - (markFont.lineHeight + captionHeight) / 2,
            width: max(0, frame.width - 8), height: markFont.lineHeight
        )
        mark.draw(in: markFrame)
        if let language {
            (language as NSString).draw(in: CGRect(
                x: markFrame.minX, y: markFrame.maxY, width: markFrame.width, height: captionHeight
            ), withAttributes: [.font: languageFont, .foregroundColor: keyText, .paragraphStyle: paragraph])
        }
        return true
    }

    func jotCapsuleFill(warm: Bool, pressed: Bool) -> UIColor {
        if warm { return pressed ? stripHexWarmPressedFill : stripHexWarmFill }
        return pressed ? stripHexPressedFill : stripHexFill
    }
}

struct LedgerBarSpaceLabel: View {
    let ink: Color
    let isDark: Bool

    var body: some View {
        (Text("Jot").foregroundColor(ink) + Text(".").foregroundColor(Color(uiColor: JotLedger.spacePeriod(isDark: isDark))))
            .font(.system(size: 17, weight: .bold, design: .serif))
            .accessibilityLabel("Space")
    }
}

/// The status and ink backing inside the recording meter's well.
final class LedgerRecordingStatus: UILabel {
    func attach(to well: UIView) {
        well.backgroundColor = JotLedger.inkUI
        textAlignment = .center
        layer.cornerRadius = 8
        clipsToBounds = true
        backgroundColor = JotLedger.inkUI
        isAccessibilityElement = false
        well.addSubview(self)
    }

    func update(phase: DotScopePhase) {
        attributedText = NSAttributedString(
            string: phase == .processing ? "PROC" : phase == .starting ? "MIC" : "REC",
            attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 10, weight: .heavy),
                .foregroundColor: JotLedger.amberUI,
                .kern: 2,
            ]
        )
    }

    func position(rowHeight: CGFloat) {
        frame = CGRect(x: 6, y: (rowHeight - 16) / 2, width: 44, height: 16)
    }
}

extension KeyboardTheme {
    func jotColors(isDark: Bool) -> KeyboardThemeColors? {
        self == .ledger && !isDark ? .ledgerPaper : colors
    }
}

extension KeyboardThemeColors {
    static let ledger = KeyboardThemeColors(
        keyFill: 0x2C2C33,
        keyPressedFill: 0x404049,
        keyHeldFill: 0x46464F,
        functionHeldFill: 0x50505A,
        spaceHeldFill: 0x35353D,
        bubbleFill: 0x35353D,
        accentSelectFill: 0x50505A,
        actionFill: JotLedger.amberHex,
        actionPressedFill: JotLedger.amberPressedHex
    )

    static let ledgerPaper = KeyboardThemeColors(
        hasDarkLabels: true,
        keyFill: 0xF7F0DF,
        keyPressedFill: 0xE8DEC4,
        keyHeldFill: 0xE2D7BB,
        functionHeldFill: 0xD8CBAA,
        spaceHeldFill: 0xEFE7D2,
        bubbleFill: 0xFBF6E9,
        accentSelectFill: 0xE2D7BB,
        actionFill: JotLedger.amberHex,
        actionPressedFill: JotLedger.amberPressedHex
    )
}
