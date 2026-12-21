import Foundation

/// A copy of the field around a dictation, kept in step with what the host shows. iOS shows a
/// keyboard only the text near the cursor, so each window is aligned against the copy and its
/// changes applied to it; the text outside the window stays as it was. Edits anywhere in a long
/// dictation add up this way. A window that fits two places equally well, or none, changes
/// nothing: a missed edit costs less than a wrong one.
nonisolated struct JotDictationCopy: Sendable {
    private typealias Text = [UInt32]

    private struct Change {
        var old: Range<Int>
        var new: Text
    }

    /// A way of laying the window on the copy.
    private struct Fit {
        var changes: [Change]
        /// Where the window starts and ends in the copy, before the changes.
        var start: Int
        var end: Int
        var cost: Int
        var result: JotDictationCopy
    }

    /// The last window that was placed.
    private struct Seen {
        var start: Int
        var end: Int
        var cursor: Int
        var before: Text
        var after: Text
    }

    private static let seedLength = 8
    private static let maxSeeds = 24
    /// How far a window may sit from where its neighbours suggest: a selection deleted at once.
    private static let slack = 600
    /// The most one press of a delete key takes.
    private static let maxKeyDeletion = 32
    /// A field this short, last seen whole, may be typed over entirely.
    private static let shortField = 120

    private var text: Text
    /// The dictation's place in `text`.
    private var start: Int
    private var end: Int
    /// Whether the copy ends where the field did, so writing past it belongs to the field.
    private let openEnd: Bool
    private var seen: Seen?

    init(inserted: String, before: String?, after: String?) {
        let prefix = Self.scalars(before ?? "")
        let body = Self.scalars(inserted)
        let suffix = Self.scalars(after ?? "")
        text = prefix + body + suffix
        start = prefix.count
        end = prefix.count + body.count
        openEnd = suffix.isEmpty
    }

    /// The dictation was taken out whole (Undo, or the keys emptied the field).
    mutating func empty() {
        text.removeSubrange(start..<end)
        end = start
        seen = nil
    }

    /// Takes in the text around the cursor. Returns the dictation as it stands when the window
    /// shows part of it, nil when the window is elsewhere or can't be placed.
    mutating func observe(before: String?, after: String?, fromKeys: Bool) -> DictationSpan? {
        let head = Self.scalars(before ?? "")
        let tail = Self.scalars(after ?? "")
        let window = head + tail
        guard !window.isEmpty else {
            seen = nil
            return nil
        }
        if text.isEmpty {
            // Everything was taken out and something new written: that is what stands there now.
            text = window
            start = 0
            end = window.count
            return placed(0, window.count, head, tail)
        }
        if fromKeys, let span = deletedAtCursor(head, tail) { return span }

        let exact = Self.occurrences(of: window, in: text)
        if exact.count == 1 { return placed(exact[0], exact[0] + window.count, head, tail) }
        if exact.count > 1 {
            seen = nil
            return exact.contains { overlaps($0, $0 + window.count) } ? span : nil
        }

        switch bestFit(window) {
        case .one(let fit):
            let newStart = fit.start
            let newEnd = fit.end + fit.changes.reduce(0) { $0 + $1.new.count - $1.old.count }
            self = fit.result
            return placed(newStart, newEnd, head, tail)
        case .ambiguous:
            seen = nil
            return nil
        case .none:
            break
        }
        // A short field the host showed whole, typed over: nothing of it is left to align on.
        if let seen, seen.start == 0, seen.end == text.count, text.count <= Self.shortField,
           window.count <= Self.shortField, start == 0, end == text.count {
            apply([Change(old: 0..<text.count, new: window)])
            return placed(0, window.count, head, tail)
        }
        seen = nil
        return nil
    }

    /// Proxy text is only a locator. The sole source of new content is the keyboard operation.
    mutating func applyKeyboardEdit(before: String?, after: String?, selected: String?,
                                    inserted: String, backspace: Bool) -> DictationSpan? {
        let head = Self.scalars(before ?? "")
        let tail = Self.scalars(after ?? "")
        let selection = Self.scalars(selected ?? "")
        let window = head + selection + tail
        let occurrences = Self.occurrences(of: window, in: text)
        guard occurrences.count == 1, let offset = occurrences.first else { return nil }
        let cursor = offset + head.count
        let count = backspace && selection.isEmpty ? (before?.last.map { String($0).unicodeScalars.count } ?? 0) : 0
        let replaced = (cursor - count)..<(cursor + selection.count)
        guard replaced.lowerBound >= start, replaced.upperBound <= end else { return nil }
        apply([Change(old: replaced, new: Self.scalars(inserted))])
        seen = nil
        return span
    }

    // MARK: - Placing the window

    private var span: DictationSpan {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: text[start..<end].compactMap(Unicode.Scalar.init))
        return DictationSpan(text: String(view), startIsCertain: true, endIsCertain: true)
    }

    private func overlaps(_ from: Int, _ to: Int) -> Bool {
        start == end ? from <= start && to >= end : from < end && to > start
    }

    private mutating func placed(_ from: Int, _ to: Int, _ head: Text, _ tail: Text) -> DictationSpan? {
        let from = max(0, from)
        let to = min(text.count, max(from, to))
        seen = Seen(start: from, end: to, cursor: min(text.count, from + head.count), before: head, after: tail)
        return overlaps(from, to) ? span : nil
    }

    /// A delete key at the end of what the host shows leaves a window that is simply part of the
    /// copy, so it is read from the cursor: the same text after it, less before it.
    private mutating func deletedAtCursor(_ head: Text, _ tail: Text) -> DictationSpan? {
        guard let seen, tail == seen.after, head != seen.before, head.count <= seen.before.count,
              !(head.isEmpty && tail.isEmpty), seen.cursor + tail.count <= text.count,
              Array(text[seen.cursor..<(seen.cursor + tail.count)]) == tail
        else { return nil }
        // Where the host showed everything, a selection deleted at once is as plain as a key.
        if seen.start == 0, seen.end == text.count, seen.before.starts(with: head) {
            apply([Change(old: head.count..<seen.cursor, new: [])])
            return placed(0, head.count + tail.count, head, tail)
        }
        for count in 1...Self.maxKeyDeletion {
            let cursor = seen.cursor - count
            guard cursor >= head.count else { break }
            guard Array(text[(cursor - head.count)..<cursor]) == head else { continue }
            // A key doesn't take a sentence's end and what follows it: the cursor moved instead.
            let removed = text[cursor..<seen.cursor]
            if let mark = removed.firstIndex(where: Self.endsSentence),
               removed[mark...].contains(where: Self.isWordScalar) { return nil }
            apply([Change(old: cursor..<seen.cursor, new: [])])
            return placed(cursor - head.count, cursor + tail.count, head, tail)
        }
        return nil
    }

    // MARK: - Aligning

    private enum Outcome {
        case one(Fit)
        case ambiguous
        case none
    }

    private struct Match {
        var window: Int
        var copy: Int
        var length: Int
    }

    private func bestFit(_ window: Text) -> Outcome {
        let length = max(3, min(Self.seedLength, window.count / 2, text.count / 2))
        var seeds = Self.matches(window, 0..<window.count, text, 0..<text.count, atLeast: length)
        guard let longest = seeds.map(\.length).max() else { return .none }
        seeds = seeds.filter { $0.length * 2 >= longest }.sorted { $0.length > $1.length }
        // Text this repetitive can't say where the window is.
        if seeds.count > Self.maxSeeds {
            guard seeds[Self.maxSeeds].length < longest else { return .ambiguous }
            seeds = Array(seeds.prefix(Self.maxSeeds))
        }
        var best: Fit?
        var tied = false
        for seed in seeds {
            guard let fit = fit(window, seed: seed, minimum: length) else { continue }
            if let current = best, fit.cost >= current.cost {
                if fit.cost == current.cost, fit.result.text != current.result.text { tied = true }
                continue
            }
            best = fit
            tied = false
        }
        guard let best else { return .none }
        return tied ? .ambiguous : .one(best)
    }

    /// Grows one shared run into a placement of the whole window: more shared runs on each side,
    /// changes between them, and the two ends of the window.
    private func fit(_ window: Text, seed: Match, minimum: Int) -> Fit? {
        var runs = [seed]
        while let first = runs.first, first.window > 0, first.copy > 0 {
            let from = max(0, first.copy - first.window - Self.slack)
            let found = Self.matches(window, 0..<first.window, text, from..<first.copy, atLeast: minimum)
            guard let next = found.max(by: { Self.weaker($0, $1, than: first, leading: true) }) else { break }
            runs.insert(next, at: 0)
        }
        while let last = runs.last, last.window + last.length < window.count, last.copy + last.length < text.count {
            let windowFrom = last.window + last.length, copyFrom = last.copy + last.length
            let to = min(text.count, copyFrom + (window.count - windowFrom) + Self.slack)
            let found = Self.matches(window, windowFrom..<window.count, text, copyFrom..<to, atLeast: minimum)
            guard let next = found.max(by: { Self.weaker($0, $1, than: last, leading: false) }) else { break }
            runs.append(next)
        }

        var changes: [Change] = []
        var cost = 0
        var matched = runs.reduce(0) { $0 + $1.length }
        for (left, right) in zip(runs, runs.dropFirst()) {
            let old = (left.copy + left.length)..<right.copy
            let new = Array(window[(left.window + left.length)..<right.window])
            let change = trimmed(Change(old: old, new: new))
            matched += new.count - change.new.count
            changes.append(change)
            cost += change.old.count + change.new.count
        }

        // The window's two ends, past the outer shared runs.
        var outside = 0
        let first = runs[0], last = runs[runs.count - 1]
        var from = first.copy - first.window
        if first.window > 0 {
            let head = Array(window[..<first.window])
            if first.copy == 0 {
                // Written before everything known: not this dictation.
                outside += head.count
                from = 0
            } else if let edge = edge(head, at: first.copy, leading: true) {
                let change = trimmed(Change(old: edge..<first.copy, new: head))
                matched += head.count - change.new.count
                changes.insert(change, at: 0)
                cost += change.old.count + change.new.count
                from = edge
            } else {
                return nil
            }
        }
        let lastWindow = last.window + last.length, lastCopy = last.copy + last.length
        var to = lastCopy + (window.count - lastWindow)
        if lastWindow < window.count {
            let tail = Array(window[lastWindow...])
            if lastCopy == text.count {
                outside += tail.count
                if openEnd { changes.append(Change(old: lastCopy..<lastCopy, new: tail)) }
                to = lastCopy
            } else if let edge = edge(tail, at: lastCopy, leading: false) {
                let change = trimmed(Change(old: lastCopy..<edge, new: tail))
                matched += tail.count - change.new.count
                changes.append(change)
                cost += change.old.count + change.new.count
                to = edge
            } else {
                return nil
            }
        }
        // A few shared letters, or mostly unfamiliar text, is new writing rather than an edit.
        guard matched >= min(Self.seedLength, text.count), matched * 2 >= window.count - outside else { return nil }
        var result = self
        result.apply(changes)
        return Fit(changes: changes, start: max(0, from), end: min(text.count, max(0, to)), cost: cost, result: result)
    }

    /// Prefers the longer run, then the one that keeps the window and the copy in step.
    private static func weaker(_ a: Match, _ b: Match, than neighbour: Match, leading: Bool) -> Bool {
        if a.length != b.length { return a.length < b.length }
        func drift(_ match: Match) -> Int {
            leading
                ? abs((neighbour.copy - match.copy) - (neighbour.window - match.window))
                : abs((match.copy - neighbour.copy) - (match.window - neighbour.window))
        }
        return drift(a) > drift(b)
    }

    /// Where in the copy the text replaced by a window's end piece begins (or stops). Only a
    /// sentence's edge, the copy's edge or the last window's edge can say that.
    private func edge(_ piece: Text, at point: Int, leading: Bool) -> Int? {
        let reach = piece.count * 2 + 40
        let range = leading ? max(0, point - reach)...point : point...min(text.count, point + reach)
        var candidates = range.filter { leading ? startsSentence($0) : stopsSentence($0) }
        if let seen {
            let known = leading ? seen.start : seen.end
            if range.contains(known) { candidates.append(known) }
        }
        var best: (at: Int, distance: Int, longest: Int)?
        for candidate in candidates {
            let old = Array(text[leading ? candidate..<point : point..<candidate])
            let distance = Self.distance(old, piece)
            if best == nil || distance < best!.distance {
                best = (candidate, distance, max(old.count, piece.count))
            }
        }
        guard let best, best.distance <= max(4, best.longest * 2 / 3) else { return nil }
        return best.at
    }

    private func startsSentence(_ index: Int) -> Bool {
        guard index > 0 else { return true }
        if text[index - 1] == 10 { return true }
        guard index < text.count, !Self.isSpace(text[index]), Self.isSpace(text[index - 1]) else { return false }
        var back = index - 1
        while back > 0, Self.isSpace(text[back]) { back -= 1 }
        return Self.endsSentence(text[back])
    }

    private func stopsSentence(_ index: Int) -> Bool {
        guard index < text.count else { return true }
        if text[index] == 10 { return true }
        var back = index
        while back > 0, Self.isSpace(text[back - 1]) { back -= 1 }
        return back > 0 && Self.endsSentence(text[back - 1])
    }

    // MARK: - Applying

    private func trimmed(_ change: Change) -> Change {
        var old = change.old
        var new = change.new[...]
        while let first = new.first, !old.isEmpty, text[old.lowerBound] == first {
            old = (old.lowerBound + 1)..<old.upperBound
            new = new.dropFirst()
        }
        while let last = new.last, !old.isEmpty, text[old.upperBound - 1] == last {
            old = old.lowerBound..<(old.upperBound - 1)
            new = new.dropLast()
        }
        return Change(old: old, new: Array(new))
    }

    /// Changes in order, none overlapping. Writing at either edge of the dictation counts as part
    /// of it, as the classifier already sets apart new writing there.
    private mutating func apply(_ changes: [Change]) {
        for change in changes.reversed() where !(change.old.isEmpty && change.new.isEmpty) {
            let old = change.old, count = change.new.count
            func moved(_ bound: Int) -> Int {
                if bound <= old.lowerBound { return bound }
                if bound >= old.upperBound { return bound + count - old.count }
                return old.lowerBound + min(bound - old.lowerBound, count)
            }
            let newEnd = old.isEmpty && old.lowerBound == end ? end + count : moved(end)
            start = moved(start)
            end = max(start, newEnd)
            text.replaceSubrange(old, with: change.new)
        }
    }

    // MARK: - Text

    private static func scalars(_ string: String) -> Text { string.unicodeScalars.map(\.value) }

    private static func isSpace(_ scalar: UInt32) -> Bool {
        scalar == 32 || scalar == 10 || scalar == 13 || scalar == 9 || scalar == 160
    }

    private static func endsSentence(_ scalar: UInt32) -> Bool {
        // . ! ? … 。 ！ ？ and a line break
        [46, 33, 63, 8230, 12290, 65281, 65311, 10].contains(scalar)
    }

    private static func isWordScalar(_ scalar: UInt32) -> Bool {
        Unicode.Scalar(scalar).map { $0.properties.isAlphabetic || $0.properties.numericType != nil } ?? false
    }

    private static func occurrences(of needle: Text, in text: Text) -> [Int] {
        guard !needle.isEmpty, needle.count <= text.count else { return [] }
        var found: [Int] = []
        for at in 0...(text.count - needle.count) where text[at] == needle[0] {
            if text[at..<(at + needle.count)].elementsEqual(needle) { found.append(at) }
        }
        return found
    }

    /// Every run the two ranges share that can't be made longer.
    private static func matches(
        _ window: Text, _ windowRange: Range<Int>, _ text: Text, _ textRange: Range<Int>, atLeast length: Int
    ) -> [Match] {
        guard windowRange.count >= length, textRange.count >= length else { return [] }
        var index: [ArraySlice<UInt32>: [Int]] = [:]
        for at in windowRange.lowerBound...(windowRange.upperBound - length) {
            index[window[at..<(at + length)], default: []].append(at)
        }
        var found: [Match] = []
        for at in textRange.lowerBound...(textRange.upperBound - length) {
            for start in index[text[at..<(at + length)]] ?? [] {
                // Already counted from one character earlier.
                if start > windowRange.lowerBound, at > textRange.lowerBound, window[start - 1] == text[at - 1] { continue }
                var size = length
                while start + size < windowRange.upperBound, at + size < textRange.upperBound,
                      window[start + size] == text[at + size] {
                    size += 1
                }
                found.append(Match(window: start, copy: at, length: size))
            }
        }
        return found
    }

    private static func distance(_ a: Text, _ b: Text) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var diagonal = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, diagonal + (a[i - 1] == b[j - 1] ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }
}
