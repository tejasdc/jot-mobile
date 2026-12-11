import SwiftUI
import UIKit

/// Jot's design language, "Ledger" (docs/design/brand-assets.md): ink ground, amber accent,
/// hairline ruled paper, a serif wordmark and monospaced, tracked capitals for the instrument's
/// own words (REC, PROC, entry numbers, actions). Compiled into the app, the keyboard and
/// the widgets, so there is one set of values.
enum JotLedger {
    static let inkHex: UInt32 = 0x0F0F12
    static let inkSoftHex: UInt32 = 0x161619
    static let amberHex: UInt32 = 0xFFB81A
    static let amberPressedHex: UInt32 = 0xD99A0B

    static let ink = color(inkHex)
    static let inkSoft = color(inkSoftHex)
    static let amber = color(amberHex)
    static let rule = Color.white.opacity(0.07)

    static let inkUI = uiColor(inkHex)
    static let amberUI = uiColor(amberHex)

    /// The fine wordmark period needs the deeper amber on a paper key.
    static func spacePeriod(isDark: Bool) -> UIColor {
        isDark ? amberUI : uiColor(0x995D00)
    }

    static func color(_ hex: UInt32) -> Color {
        Color(uiColor: uiColor(hex))
    }

    static func uiColor(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    /// The instrument's labels: monospaced and heavy, to be tracked and set in capitals.
    static func labelFont(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .heavy, design: .monospaced)
    }

    static func badgeTint(cooling: Bool) -> SIMD3<Double> {
        cooling ? SIMD3(0.85, 0.75, 0.54) : SIMD3(1.0, 0.72, 0.10)
    }

    static func serifFont(size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        guard let serif = base.fontDescriptor.withDesign(.serif) else { return base }
        return UIFont(descriptor: serif, size: size)
    }
}

/// "Ga·ri" as the app signs it: the middle dot, in amber, is its one dot.
struct JotWordmark: View {
    var font: Font = .system(.title2, design: .serif).weight(.bold)

    var body: some View {
        (Text("Ga").foregroundColor(.white) + Text("·").foregroundColor(JotLedger.amber) + Text("ri").foregroundColor(.white))
            .font(font)
            .accessibilityLabel("Gari")
    }
}

/// Ruled paper behind a page.
struct JotLedgerRules: View {
    var spacing: CGFloat = 32

    var body: some View {
        Canvas { context, size in
            var y = spacing
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)), with: .color(.white.opacity(0.035)))
                y += spacing
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Gari's curled sheet and feather at Hex's existing SwiftUI mark call sites, always in its
/// own colours; `coreColor` adds the recording dot.
struct HexMarkView: View {
    var size: CGFloat = 20
    var color: Color = HexTheme.textBase
    var coreColor: Color? = nil

    var body: some View {
        Image("gari-mark")
            .resizable()
            .scaledToFit()
            // The picture has clear space round the sheet.
            .frame(width: size * 1.2, height: size * 1.2)
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                if let coreColor {
                    Circle().fill(coreColor).frame(width: size * 0.28, height: size * 0.28)
                }
            }
            .accessibilityHidden(true)
    }
}
