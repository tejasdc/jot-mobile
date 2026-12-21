import Foundation

nonisolated enum JotAutofillPrivacy {
    private static let digitRuns = try! NSRegularExpression(pattern: #"\p{Nd}(?:[ \u00a0\u202f\-\u2010-\u2014]*\p{Nd})*"#)

    static func redactCardNumbers(_ text: String) -> String {
        let matches = digitRuns.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.reversed().reduce(into: text) { redacted, match in
            guard let range = Range(match.range, in: redacted) else { return }
            let digits = redacted[range].compactMap(\.wholeNumberValue)
            guard (12...19).contains(digits.count) else { return }
            let sum = digits.reversed().enumerated().reduce(0) { total, item in
                let digit = item.offset.isMultiple(of: 2) ? item.element : 2 * item.element
                return total + (digit > 9 ? digit - 9 : digit)
            }
            if sum.isMultiple(of: 10) { redacted.replaceSubrange(range, with: "[card number withheld]") }
        }
    }
}
