import Foundation

// What happens to a removed block paired with an added block: containers (lists, tables, block
// quotes) are diffed inside and stay `.unchanged`; text blocks become removed + added with
// word-level emphasis; anything else is removed + added.
extension MarkdownDiff {
    static func blockMatch(_ a: MarkdownBlock, _ b: MarkdownBlock) -> Match {
        switch (a.kind, b.kind) {
        case (.paragraph(let x), .paragraph(let y)), (.heading(_, let x), .heading(_, let y)):
            return WordDiff.ranges(old: x.plainText, new: y.plainText) == nil ? .compatible : .similar
        case (.list(let x), .list(let y)) where x.ordered == y.ordered:
            let keys = Set(x.items.map(MarkdownDiffKey.item))
            return y.items.contains { keys.contains(MarkdownDiffKey.item($0)) } ? .similar : .compatible
        case (.table(let x), .table(let y)) where x.alignments.count == y.alignments.count:
            return MarkdownDiffKey.row(x.header) == MarkdownDiffKey.row(y.header) ? .similar : .compatible
        case (.blockQuote, .blockQuote), (.codeBlock, .codeBlock), (.raw, .raw):
            return .compatible
        default:
            return .none
        }
    }

    static func pair(_ a: MarkdownBlock, _ b: MarkdownBlock) -> [MarkdownBlock] {
        var merged: MarkdownBlock.Kind?
        switch (a.kind, b.kind) {
        case (.paragraph(let x), .paragraph(let y)):
            let (ex, ey) = emphasize(x, y)
            return [
                MarkdownBlock(.paragraph(ex), change: .removed, lines: a.lines),
                MarkdownBlock(.paragraph(ey), change: .added, lines: b.lines),
            ]
        case (.heading(let lx, let x), .heading(let ly, let y)):
            let (ex, ey) = emphasize(x, y)
            return [
                MarkdownBlock(.heading(level: lx, ex), change: .removed, lines: a.lines),
                MarkdownBlock(.heading(level: ly, ey), change: .added, lines: b.lines),
            ]
        case (.list(let x), .list(let y)) where x.ordered == y.ordered:
            merged = .list(MarkdownList(ordered: y.ordered, start: y.start, items: diffItems(x.items, y.items)))
        case (.table(let x), .table(let y))
        where x.alignments.count == y.alignments.count
            && MarkdownDiffKey.row(x.header) == MarkdownDiffKey.row(y.header):
            merged = .table(MarkdownTable(alignments: y.alignments, header: y.header, rows: diffRows(x.rows, y.rows)))
        case (.blockQuote(let x), .blockQuote(let y)):
            merged = .blockQuote(diffBlocks(x, y))
        default:
            break
        }
        // A container whose difference isn't visible inside (e.g. only the list's start number
        // or a column alignment changed) is shown as removed + added instead.
        if let merged, hasChanges(merged) {
            return [MarkdownBlock(merged, change: .unchanged, lines: b.lines)]
        }
        return [a.with(.removed), b.with(.added)]
    }

    /// Word-level emphasis for a changed text, or the texts unchanged when they are too different.
    static func emphasize(_ a: MarkdownText, _ b: MarkdownText) -> (MarkdownText, MarkdownText) {
        guard let r = WordDiff.ranges(old: a.plainText, new: b.plainText) else { return (a, b) }
        var x = a
        var y = b
        x.emphasis = r.old
        y.emphasis = r.new
        return (x, y)
    }

    // MARK: - Lists

    static func diffItems(_ old: [MarkdownListItem], _ new: [MarkdownListItem]) -> [MarkdownListItem] {
        var out: [MarkdownListItem] = []
        for step in align(old.map(MarkdownDiffKey.item), new.map(MarkdownDiffKey.item)) {
            switch step {
            case .same(_, let j):
                out.append(new[j])
            case .changed(let removed, let added):
                let a = Array(old[removed])
                let b = Array(new[added])
                for event in pairRun(a, b, match: itemMatch) {
                    switch event {
                    case .removed(let i): out.append(a[i].with(.removed))
                    case .added(let j): out.append(b[j].with(.added))
                    case .paired(let i, let j): out += pairItems(a[i], b[j])
                    }
                }
            }
        }
        return out
    }

    /// Items whose first block (usually the item's text) is the same are diffed inside.
    static func sameLead(_ a: MarkdownListItem, _ b: MarkdownListItem) -> Bool {
        guard a.checkbox == b.checkbox, let x = a.blocks.first, let y = b.blocks.first else { return false }
        return MarkdownDiffKey.block(x) == MarkdownDiffKey.block(y)
    }

    static func itemMatch(_ a: MarkdownListItem, _ b: MarkdownListItem) -> Match {
        if sameLead(a, b) { return .similar }
        if let x = a.blocks.first, let y = b.blocks.first, blockMatch(x, y) == .similar { return .similar }
        return .compatible
    }

    static func pairItems(_ a: MarkdownListItem, _ b: MarkdownListItem) -> [MarkdownListItem] {
        if sameLead(a, b) {
            return [MarkdownListItem(checkbox: b.checkbox, blocks: diffBlocks(a.blocks, b.blocks))]
        }
        var x = a.with(.removed)
        var y = b.with(.added)
        // Emphasise the item's leading text, e.g. "- Buy milk" -> "- Buy oat milk".
        if let first = x.blocks.first, let second = y.blocks.first {
            switch (first.kind, second.kind) {
            case (.paragraph(let p), .paragraph(let q)):
                let (ep, eq) = emphasize(p, q)
                x.blocks[0].kind = .paragraph(ep)
                y.blocks[0].kind = .paragraph(eq)
            default:
                break
            }
        }
        return [x, y]
    }

    // MARK: - Tables

    static func diffRows(_ old: [MarkdownTableRow], _ new: [MarkdownTableRow]) -> [MarkdownTableRow] {
        var out: [MarkdownTableRow] = []
        for step in align(old.map { MarkdownDiffKey.row($0.cells) }, new.map { MarkdownDiffKey.row($0.cells) }) {
            switch step {
            case .same(_, let j):
                out.append(new[j])
            case .changed(let removed, let added):
                let a = Array(old[removed])
                let b = Array(new[added])
                for event in pairRun(a, b, match: rowMatch) {
                    switch event {
                    case .removed(let i): out.append(MarkdownTableRow(cells: a[i].cells, change: .removed))
                    case .added(let j): out.append(MarkdownTableRow(cells: b[j].cells, change: .added))
                    case .paired(let i, let j): out += pairRows(a[i], b[j])
                    }
                }
            }
        }
        return out
    }

    /// Rows sharing a cell, or with a cell that changed only a little, are treated as edits.
    static func rowMatch(_ a: MarkdownTableRow, _ b: MarkdownTableRow) -> Match {
        for (x, y) in zip(a.cells, b.cells) where !x.plainText.isEmpty {
            if MarkdownDiffKey.text(x) == MarkdownDiffKey.text(y)
                || WordDiff.ranges(old: x.plainText, new: y.plainText) != nil
            {
                return .similar
            }
        }
        return .compatible
    }

    static func pairRows(_ a: MarkdownTableRow, _ b: MarkdownTableRow) -> [MarkdownTableRow] {
        var x = a.cells
        var y = b.cells
        for i in 0..<min(x.count, y.count) where MarkdownDiffKey.text(x[i]) != MarkdownDiffKey.text(y[i]) {
            (x[i], y[i]) = emphasize(x[i], y[i])
            // Cells are short: when the words are too different, the whole cell is the change.
            if x[i].emphasis.isEmpty, y[i].emphasis.isEmpty {
                x[i].emphasis = x[i].plainText.isEmpty ? [] : [0..<x[i].plainText.count]
                y[i].emphasis = y[i].plainText.isEmpty ? [] : [0..<y[i].plainText.count]
            }
        }
        return [MarkdownTableRow(cells: x, change: .removed), MarkdownTableRow(cells: y, change: .added)]
    }

    // MARK: - Helpers

    /// Whether a merged container shows any change inside it.
    static func hasChanges(_ kind: MarkdownBlock.Kind) -> Bool {
        switch kind {
        case .list(let list):
            return list.items.contains { $0.change != .unchanged || $0.blocks.contains(where: blockHasChanges) }
        case .table(let table):
            return table.rows.contains { $0.change != .unchanged }
        case .blockQuote(let blocks):
            return blocks.contains(where: blockHasChanges)
        default:
            return false
        }
    }

    static func blockHasChanges(_ block: MarkdownBlock) -> Bool {
        block.change != .unchanged || hasChanges(block.kind)
    }
}

extension MarkdownListItem {
    func with(_ change: MarkdownChange) -> MarkdownListItem {
        var copy = self
        copy.change = change
        return copy
    }
}
