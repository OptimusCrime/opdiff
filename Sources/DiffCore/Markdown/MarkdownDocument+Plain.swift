import Foundation

extension MarkdownDocument {
    /// The document as a plain read of one version, with every change mark removed: the new
    /// version (removed blocks, list items and table rows dropped), or the old version when the
    /// document has nothing else (a deleted file).
    public func withoutChanges() -> MarkdownDocument {
        let side: MarkdownChange = blocks.contains { $0.change != .removed } ? .removed : .added
        return MarkdownDocument(blocks: Self.plain(blocks, dropping: side))
    }

    /// Drops nodes marked `dropping` and resets everything else to unchanged, without emphasis.
    static func plain(_ blocks: [MarkdownBlock], dropping: MarkdownChange) -> [MarkdownBlock] {
        blocks.filter { $0.change != dropping }.map { block in
            MarkdownBlock(plain(block.kind, dropping: dropping), lines: block.lines)
        }
    }

    private static func plain(_ kind: MarkdownBlock.Kind, dropping: MarkdownChange) -> MarkdownBlock.Kind {
        switch kind {
        case .heading(let level, let text): return .heading(level: level, plain(text))
        case .paragraph(let text): return .paragraph(plain(text))
        case .blockQuote(let children): return .blockQuote(plain(children, dropping: dropping))
        case .list(var list):
            list.items = list.items.filter { $0.change != dropping }.map {
                MarkdownListItem(checkbox: $0.checkbox, blocks: plain($0.blocks, dropping: dropping))
            }
            return .list(list)
        case .table(var table):
            table.header = table.header.map(plain)
            table.rows = table.rows.filter { $0.change != dropping }.map {
                MarkdownTableRow(cells: $0.cells.map(plain))
            }
            return .table(table)
        case .codeBlock, .thematicBreak, .raw: return kind
        }
    }

    private static func plain(_ text: MarkdownText) -> MarkdownText { MarkdownText(text.inlines) }
}

extension MarkdownDocument {
    /// True when nothing in the document survived the change: every block (and, inside a
    /// matched list, every item) is added or removed. A new, deleted or fully rewritten file:
    /// change colouring would mark everything, so it adds nothing. False for an empty document.
    public var isEntirelyChanged: Bool {
        !blocks.isEmpty && !blocks.contains(where: Self.keepsContent)
    }

    private static func keepsContent(_ block: MarkdownBlock) -> Bool {
        guard block.change == .unchanged else { return false }
        if case .list(let list) = block.kind {
            return list.items.contains { $0.change == .unchanged }
        }
        return true
    }
}
