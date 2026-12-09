import UIKit

/// Holding the dot in a web-address, email or search box offers domain endings, as Apple's
/// keyboard does there: .com is under the finger, so letting go types it.
nonisolated enum JotDomainEndings {
    static let endings = [".com", ".net", ".org", ".edu", "."]
    /// Wide enough for ".com" at the callout's size.
    private static let cellWidth: CGFloat = 58

    static func menu(base: String, field: KeyboardFieldKind, keyFrame: CGRect, in width: CGFloat, inset: CGFloat) -> AccentMenu? {
        guard base == ".", [.url, .email, .webSearch].contains(field) else { return nil }
        // A key on the right opens leftward, so .com stays nearest the finger on either side.
        let opensLeft = keyFrame.midX > width * 0.52
        let row = opensLeft ? Array(endings.reversed()) : endings
        return AccentMenu.build(
            for: keyFrame,
            arrangement: AccentArrangement(rows: [row], baseRow: 0, baseColumn: opensLeft ? row.count - 1 : 0),
            in: width,
            horizontalInset: inset,
            cellWidth: cellWidth
        )
    }
}
