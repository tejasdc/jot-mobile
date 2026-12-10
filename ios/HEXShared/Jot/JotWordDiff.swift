import Foundation

extension DictationWordDiff {
    /// The word diff of a pair too long for one table, in memory that grows with the length of
    /// the texts rather than its square (Hirschberg): halve the old words, find where in the new
    /// ones a longest common subsequence crosses that half, and diff each side.
    static func splitHunks(_ old: [String], _ new: [String], offset: Int) -> [Hunk] {
        guard old.count > 1 else {
            return [Hunk(old: offset..<(offset + old.count), new: offset..<(offset + new.count))]
        }
        var ids: [String: Int32] = [:]
        func id(_ word: String) -> Int32 {
            if let known = ids[word] { return known }
            let next = Int32(ids.count)
            ids[word] = next
            return next
        }
        let a = old.map(id), b = new.map(id)
        let half = a.count / 2
        let head = commonLengths(Array(a[..<half]), b)
        let tail = commonLengths(a[half...].reversed(), b.reversed())
        var split = 0
        for k in 0...b.count where head[k] + tail[b.count - k] > head[split] + tail[b.count - split] {
            split = k
        }
        let left = hunks(Array(old[..<half]), Array(new[..<split]))
        let right = hunks(Array(old[half...]), Array(new[split...])).map {
            Hunk(old: ($0.old.lowerBound + half)..<($0.old.upperBound + half),
                 new: ($0.new.lowerBound + split)..<($0.new.upperBound + split))
        }
        var joined: [Hunk] = []
        for hunk in left + right {
            // Two changes that meet at the cut are one change.
            if let last = joined.last, last.old.upperBound == hunk.old.lowerBound, last.new.upperBound == hunk.new.lowerBound {
                joined[joined.count - 1] = Hunk(old: last.old.lowerBound..<hunk.old.upperBound,
                                                new: last.new.lowerBound..<hunk.new.upperBound)
            } else {
                joined.append(hunk)
            }
        }
        return joined.map {
            Hunk(old: ($0.old.lowerBound + offset)..<($0.old.upperBound + offset),
                 new: ($0.new.lowerBound + offset)..<($0.new.upperBound + offset))
        }
    }

    /// The longest common subsequence of all of `a` with each beginning of `b`, one row at a time.
    private static func commonLengths(_ a: [Int32], _ b: [Int32]) -> [Int32] {
        var row = [Int32](repeating: 0, count: b.count + 1)
        for word in a {
            var diagonal: Int32 = 0
            for j in b.indices {
                let above = row[j + 1]
                row[j + 1] = word == b[j] ? diagonal + 1 : max(above, row[j])
                diagonal = above
            }
        }
        return row
    }
}
