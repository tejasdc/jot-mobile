import Foundation

nonisolated enum JotAutofillPrivacy {
    private static let digitRuns = try! NSRegularExpression(pattern: #"\p{Nd}(?:[ \u00a0\u202f\-\u2010-\u2014]*\p{Nd})*"#)

    static func redactCardNumbers(_ text: String) -> String {
        redact(text, privateValues: [])
    }

    static func redact(_ text: String, privateValues: Set<String>) -> String {
        let matches = digitRuns.matches(in: text, range: NSRange(text.startIndex..., in: text))
        // Neighbouring numbers (a year after a card, a quantity before it) join one digit run, so
        // every span of whole groups holding 12–19 digits is checked, not only the whole run.
        var withheld: [(range: NSRange, isPrivate: Bool)] = matches.flatMap { match in
            cardSpans(in: text, run: match.range).map { ($0, false) }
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

    private static let digitGroups = try! NSRegularExpression(pattern: #"\p{Nd}+"#)

    private static func cardSpans(in text: String, run: NSRange) -> [NSRange] {
        let groups: [(range: NSRange, digits: [Int])] = digitGroups.matches(in: text, range: run).compactMap { group in
            guard let range = Range(group.range, in: text) else { return nil }
            return (group.range, text[range].compactMap(\.wholeNumberValue))
        }
        var spans: [NSRange] = []
        for first in groups.indices {
            var digits: [Int] = []
            for last in first..<groups.count {
                digits += groups[last].digits
                if digits.count > 19 { break }
                if digits.count >= 12, passesLuhn(digits) {
                    spans.append(NSUnionRange(groups[first].range, groups[last].range))
                }
            }
        }
        return spans
    }

    private static func passesLuhn(_ digits: [Int]) -> Bool {
        let sum = digits.reversed().enumerated().reduce(0) { total, item in
            let digit = item.offset.isMultiple(of: 2) ? item.element : 2 * item.element
            return total + (digit > 9 ? digit - 9 : digit)
        }
        return sum.isMultiple(of: 10)
    }
}
