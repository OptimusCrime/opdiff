import Foundation

// Our own Markdown document model. The parser (swift-markdown / cmark-gfm) is converted
// into these types, and the diff and the SwiftUI views only ever see these types.
//
// Extending: add a case to `MarkdownBlock.Kind` (or `MarkdownInline`), convert it in
// `MarkdownParser`, and render it in the app. Anything not converted yet becomes `.raw`
// with its original source, which the app shows as plain Markdown text.

/// How a node differs between the old and new version of the file.
/// A modified block is shown as a removed copy (old) followed by an added copy (new),
/// the same way the line diff shows a changed line.
public enum MarkdownChange: Sendable, Hashable {
    case unchanged, added, removed
}

public struct MarkdownDocument: Sendable, Hashable {
    public var blocks: [MarkdownBlock]

    public init(blocks: [MarkdownBlock]) {
        self.blocks = blocks
    }
}

public struct MarkdownBlock: Sendable, Hashable {
    public indirect enum Kind: Sendable, Hashable {
        case heading(level: Int, MarkdownText)
        case paragraph(MarkdownText)
        case list(MarkdownList)
        case codeBlock(language: String?, code: String)
        case table(MarkdownTable)
        case blockQuote([MarkdownBlock])
        case thematicBreak
        /// Not supported (yet): the original Markdown source, shown as-is.
        case raw(String)
    }

    public var kind: Kind
    public var change: MarkdownChange
    /// 1-based source lines in the file this block came from (old file for removed blocks).
    public var lines: ClosedRange<Int>?

    public init(_ kind: Kind, change: MarkdownChange = .unchanged, lines: ClosedRange<Int>? = nil) {
        self.kind = kind
        self.change = change
        self.lines = lines
    }
}

/// Inline content of a paragraph, heading or table cell.
public struct MarkdownText: Sendable, Hashable {
    public var inlines: [MarkdownInline]
    /// Word-level changes: character ranges (Character offsets, as in `WordDiff`) into `plainText`.
    /// Empty unless the diff paired this text with a changed counterpart.
    public var emphasis: [Range<Int>]

    public init(_ inlines: [MarkdownInline], emphasis: [Range<Int>] = []) {
        self.inlines = inlines
        self.emphasis = emphasis
    }

    /// The visible text, in the order it is rendered. `emphasis` ranges index into this.
    public var plainText: String { inlines.map(\.plainText).joined() }
}

public indirect enum MarkdownInline: Sendable, Hashable {
    case text(String)
    case code(String)
    case emphasis([MarkdownInline])
    case strong([MarkdownInline])
    case strikethrough([MarkdownInline])
    case link(destination: String?, [MarkdownInline])
    case image(source: String?, alt: String)
    /// A soft line break, rendered as a space.
    case softBreak
    /// A hard line break.
    case lineBreak
    /// Unsupported inline (e.g. inline HTML): original source, shown as-is.
    case raw(String)

    /// Visible text. Must match exactly what the app renders, so emphasis ranges line up.
    public var plainText: String {
        switch self {
        case .text(let s), .code(let s), .raw(let s): return s
        case .emphasis(let c), .strong(let c), .strikethrough(let c), .link(_, let c):
            return c.map(\.plainText).joined()
        case .image(_, let alt): return alt
        case .softBreak: return " "
        case .lineBreak: return "\n"
        }
    }
}

public struct MarkdownList: Sendable, Hashable {
    public var ordered: Bool
    /// First number of an ordered list.
    public var start: Int
    public var items: [MarkdownListItem]

    public init(ordered: Bool, start: Int = 1, items: [MarkdownListItem]) {
        self.ordered = ordered
        self.start = start
        self.items = items
    }
}

public struct MarkdownListItem: Sendable, Hashable {
    /// nil for a plain item, true/false for a task-list checkbox.
    public var checkbox: Bool?
    public var blocks: [MarkdownBlock]
    public var change: MarkdownChange

    public init(checkbox: Bool? = nil, blocks: [MarkdownBlock], change: MarkdownChange = .unchanged) {
        self.checkbox = checkbox
        self.blocks = blocks
        self.change = change
    }
}

public struct MarkdownTable: Sendable, Hashable {
    public enum Alignment: Sendable, Hashable { case none, left, center, right }

    public var alignments: [Alignment]
    public var header: [MarkdownText]
    public var rows: [MarkdownTableRow]

    public init(alignments: [Alignment], header: [MarkdownText], rows: [MarkdownTableRow]) {
        self.alignments = alignments
        self.header = header
        self.rows = rows
    }
}

public struct MarkdownTableRow: Sendable, Hashable {
    public var cells: [MarkdownText]
    public var change: MarkdownChange

    public init(cells: [MarkdownText], change: MarkdownChange = .unchanged) {
        self.cells = cells
        self.change = change
    }
}

/// Markdown file extensions the app offers a rendered view for.
public enum MarkdownFile {
    public static func isMarkdown(path: String) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains((path as NSString).pathExtension.lowercased())
    }
}
