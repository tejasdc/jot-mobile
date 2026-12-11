import Foundation

/// A change to his writing shown in place for a moment: what was struck out, what took its
/// place, and what stayed. Words, compared as a person would read the two texts.
nonisolated enum JotChangeMarks {
    enum Kind: Equatable, Sendable { case kept, removed, added }

    struct Piece: Equatable, Sendable {
        var text: String
        var kind: Kind
    }

    /// Past this many words either side it isn't shown: a long rewrite is not a change you
    /// read at a glance, and the comparison grows with the product of the two.
    static let wordLimit = 160

    /// The pieces in reading order, runs of the same kind joined. Nil when there is nothing
    /// to show (the text is unchanged) or too much of it.
    static func pieces(old: String, new: String) -> [Piece]? {
        let before = old.split(whereSeparator: \.isWhitespace).map(String.init)
        let after = new.split(whereSeparator: \.isWhitespace).map(String.init)
        guard before != after, before.count <= wordLimit, after.count <= wordLimit else { return nil }
        // Longest common subsequence of words.
        var table = Array(repeating: Array(repeating: 0, count: after.count + 1), count: before.count + 1)
        for i in stride(from: before.count - 1, through: 0, by: -1) {
            for j in stride(from: after.count - 1, through: 0, by: -1) {
                table[i][j] = before[i] == after[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var words: [(String, Kind)] = []
        var i = 0, j = 0
        while i < before.count || j < after.count {
            if i < before.count, j < after.count, before[i] == after[j] {
                words.append((before[i], .kept)); i += 1; j += 1
            } else if i < before.count, j == after.count || table[i + 1][j] >= table[i][j + 1] {
                words.append((before[i], .removed)); i += 1
            } else {
                words.append((after[j], .added)); j += 1
            }
        }
        var pieces: [Piece] = []
        for (word, kind) in words {
            if let last = pieces.last, last.kind == kind {
                pieces[pieces.count - 1].text += " " + word
            } else {
                pieces.append(Piece(text: word, kind: kind))
            }
        }
        return pieces
    }
}
