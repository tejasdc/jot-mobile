import UIKit

/// Marks spoken commands as chips among the preview's live words.
@MainActor
struct SpokenCommandHighlights {
    private let trigger = SpokenCommandSettings().trigger

    func mark(in result: NSMutableAttributedString, original: String, dropped: Int, color: UIColor) {
        for command in SpokenCommands.commandRanges(in: original, trigger: trigger) {
            // In the shown words' characters, after the lines dropped from the top.
            let start = original.distance(from: original.startIndex, to: command.lowerBound) - dropped
            let end = original.distance(from: original.startIndex, to: command.upperBound) - dropped
            let shown = result.string
            guard end > 0, start < shown.count else { continue }
            let lower = shown.index(shown.startIndex, offsetBy: max(0, start))
            let upper = shown.index(shown.startIndex, offsetBy: min(end, shown.count))
            result.addAttribute(
                .backgroundColor,
                value: color.withAlphaComponent(0.22),
                range: NSRange(lower..<upper, in: shown)
            )
        }
    }
}
