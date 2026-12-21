import Foundation

nonisolated enum JotAutofillPrivacy {
    private static let digitRuns = try! NSRegularExpression(pattern: #"\p{Nd}(?:[ \u00a0\u202f\-\u2010-\u2014]*\p{Nd})*"#)

    static func redactCardNumbers(_ text: String) -> String {
        redact(text, privateValues: [])
    }

    static func redact(_ text: String, privateValues: Set<String>) -> String {
        let matches = digitRuns.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var withheld: [(range: NSRange, isPrivate: Bool)] = matches.compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let digits = text[range].compactMap(\.wholeNumberValue)
            guard (12...19).contains(digits.count) else { return nil }
            let sum = digits.reversed().enumerated().reduce(0) { total, item in
                let digit = item.offset.isMultiple(of: 2) ? item.element : 2 * item.element
                return total + (digit > 9 ? digit - 9 : digit)
            }
            return sum.isMultiple(of: 10) ? (match.range, false) : nil
        }
        for value in privateValues where !value.isEmpty {
            var cursor = text.startIndex
            while let range = text.range(of: value, options: .literal, range: cursor..<text.endIndex) {
                withheld.append((NSRange(range, in: text), true))
                cursor = text.index(after: range.lowerBound)
            }
        }
        guard !withheld.isEmpty else { return text }
        var merged: [(range: NSRange, isPrivate: Bool)] = []
        for entry in withheld.sorted(by: { $0.range.location < $1.range.location }) {
            if let last = merged.last, NSMaxRange(last.range) > entry.range.location {
                merged[merged.count - 1] = (NSUnionRange(last.range, entry.range), last.isPrivate || entry.isPrivate)
            } else {
                merged.append(entry)
            }
        }
        let redacted = NSMutableString(string: text)
        for entry in merged.reversed() {
            redacted.replaceCharacters(in: entry.range, with: entry.isPrivate ? "[private detail withheld]" : "[card number withheld]")
        }
        return redacted as String
    }
}
