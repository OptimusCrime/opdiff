import Foundation

/// Compares two versions of a Markdown file block by block.
///
/// Top-level blocks are matched by a normalized key (`MarkdownDiffKey`) with an LCS. Between
/// matches, removed and added blocks of a compatible kind are paired in order: paired lists,
/// tables and block quotes are diffed item by item / row by row / block by block, paired text
/// blocks get word-level emphasis, and everything else is shown as removed followed by added.
public enum MarkdownDiff {
    /// Largest key grid compared with LCS; bigger inputs only match a common prefix and suffix.
    static let maxCells = 4_000_000
    /// How far ahead in a change run to look for a counterpart when pairing.
    static let pairWindow = 64

    /// One document annotated with changes: unchanged blocks once, removed blocks (from `old`)
    /// and added blocks (from `new`) in reading order. `old` is nil for an added file,
    /// `new` is nil for a deleted one.
    public static func diff(old: String?, new: String?) -> MarkdownDocument {
        let oldBlocks = old.map { MarkdownParser.parse($0).blocks } ?? []
        let newBlocks = new.map { MarkdownParser.parse($0).blocks } ?? []
        return MarkdownDocument(blocks: diffBlocks(oldBlocks, newBlocks))
    }

    /// Unchanged blocks are taken from `new` (so their lines are new-file lines).
    static func diffBlocks(_ old: [MarkdownBlock], _ new: [MarkdownBlock]) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        for step in align(old.map(MarkdownDiffKey.block), new.map(MarkdownDiffKey.block)) {
            switch step {
            case .same(_, let j):
                out.append(new[j])
            case .changed(let removed, let added):
                let a = Array(old[removed])
                let b = Array(new[added])
                for event in pairRun(a, b, match: blockMatch) {
                    switch event {
                    case .removed(let i): out.append(a[i].with(.removed))
                    case .added(let j): out.append(b[j].with(.added))
                    case .paired(let i, let j): out += pair(a[i], b[j])
                    }
                }
            }
        }
        return out
    }

    // MARK: - Alignment

    enum Step: Equatable {
        /// Index in old, index in new.
        case same(Int, Int)
        /// A run of removed old indices and added new indices between two matches.
        case changed(Range<Int>, Range<Int>)
    }

    /// Matches equal keys with an LCS and returns matches and the change runs between them.
    static func align(_ a: [String], _ b: [String]) -> [Step] {
        var steps: [Step] = []
        var i = 0
        var j = 0
        for (x, y) in matches(a, b) + [(a.count, b.count)] {
            if i < x || j < y { steps.append(.changed(i..<x, j..<y)) }
            if x < a.count, y < b.count { steps.append(.same(x, y)) }
            i = x + 1
            j = y + 1
        }
        return steps
    }

    /// Index pairs of an LCS of `a` and `b` (common prefix and suffix only for huge inputs).
    static func matches(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix,
            a[a.count - 1 - suffix] == b[b.count - 1 - suffix]
        {
            suffix += 1
        }
        var pairs = (0..<prefix).map { ($0, $0) }
        let n = a.count - prefix - suffix
        let m = b.count - prefix - suffix
        if n > 0, m > 0, n * m <= maxCells {
            // Compare integer ids instead of strings in the table.
            var ids: [String: Int] = [:]
            for key in a[prefix..<(prefix + n)] where ids[key] == nil { ids[key] = ids.count }
            let ka = a[prefix..<(prefix + n)].map { ids[$0]! }
            let kb = b[prefix..<(prefix + m)].map { ids[$0] ?? -1 }
            var table = [Int](repeating: 0, count: (n + 1) * (m + 1))
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    table[i * (m + 1) + j] =
                        ka[i] == kb[j]
                        ? table[(i + 1) * (m + 1) + j + 1] + 1
                        : max(table[(i + 1) * (m + 1) + j], table[i * (m + 1) + j + 1])
                }
            }
            var i = 0
            var j = 0
            while i < n, j < m {
                if ka[i] == kb[j] {
                    pairs.append((prefix + i, prefix + j))
                    i += 1
                    j += 1
                } else if table[(i + 1) * (m + 1) + j] >= table[i * (m + 1) + j + 1] {
                    i += 1
                } else {
                    j += 1
                }
            }
        }
        pairs += (0..<suffix).map { (a.count - suffix + $0, b.count - suffix + $0) }
        return pairs
    }

    // MARK: - Pairing within a change run

    enum Match { case none, compatible, similar }

    enum RunEvent: Equatable {
        case removed(Int)
        case added(Int)
        case paired(Int, Int)
    }

    /// Pairs removed and added nodes of a change run, keeping their order: first nodes that are
    /// `similar` (e.g. a paragraph with a few words edited), then, in the gaps between those,
    /// nodes that are merely `compatible` (same kind). Events are in reading order: before each
    /// pair the unpaired removed nodes, then the unpaired added ones.
    static func pairRun<T>(_ old: [T], _ new: [T], match: (T, T) -> Match) -> [RunEvent] {
        func firstMatch(_ i: Int, in range: Range<Int>, _ wanted: Match) -> Int? {
            range.prefix(pairWindow).first { k in
                let m = match(old[i], new[k])
                return m == wanted || (wanted == .compatible && m == .similar)
            }
        }
        var similar: [(Int, Int)] = []
        var j = 0
        for i in old.indices {
            if let k = firstMatch(i, in: j..<new.count, .similar) {
                similar.append((i, k))
                j = k + 1
            }
        }
        var pairs: [(Int, Int)] = []
        var lastI = 0
        var lastJ = 0
        for (i, k) in similar + [(old.count, new.count)] {
            var gapJ = lastJ
            for gapI in lastI..<i {
                if let gapK = firstMatch(gapI, in: gapJ..<k, .compatible) {
                    pairs.append((gapI, gapK))
                    gapJ = gapK + 1
                }
            }
            if i < old.count { pairs.append((i, k)) }
            lastI = i + 1
            lastJ = k + 1
        }
        var events: [RunEvent] = []
        lastI = 0
        lastJ = 0
        for (i, k) in pairs + [(old.count, new.count)] {
            events += (lastI..<i).map(RunEvent.removed)
            events += (lastJ..<k).map(RunEvent.added)
            if i < old.count { events.append(.paired(i, k)) }
            lastI = i + 1
            lastJ = k + 1
        }
        return events
    }
}

extension MarkdownBlock {
    func with(_ change: MarkdownChange) -> MarkdownBlock {
        var copy = self
        copy.change = change
        return copy
    }
}
