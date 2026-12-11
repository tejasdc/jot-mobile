import UIKit

/// The change just made to his writing, shown for a moment in the keyboard's strip: replaced
/// words struck through, the new words in the margin ink, the rest as it stands. After
/// `seconds` the strip goes back to what it was, and only the writing remains.
@MainActor
final class JotChangeNote {
    static let shared = JotChangeNote()
    static let seconds: TimeInterval = 3.5

    private(set) var current: NSAttributedString?
    private var dismissWork: DispatchWorkItem?

    /// `refresh` redraws the strip; it runs now and again when the note goes.
    func show(old: String, new: String, refresh: @escaping () -> Void) {
        dismissWork?.cancel()
        dismissWork = nil
        guard let pieces = JotChangeMarks.pieces(old: old, new: new) else {
            if current != nil { current = nil; refresh() }
            return
        }
        let result = NSMutableAttributedString()
        for piece in pieces {
            if result.length > 0 { result.append(NSAttributedString(string: " ")) }
            var attributes: [NSAttributedString.Key: Any] = [:]
            switch piece.kind {
            case .kept: break
            case .removed:
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.foregroundColor] = UIColor.secondaryLabel
            case .added:
                attributes[.foregroundColor] = JotLedger.marginInkUI
            }
            result.append(NSAttributedString(string: piece.text, attributes: attributes))
        }
        current = result
        refresh()
        let work = DispatchWorkItem { [weak self] in
            self?.current = nil
            refresh()
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seconds, execute: work)
    }
}
