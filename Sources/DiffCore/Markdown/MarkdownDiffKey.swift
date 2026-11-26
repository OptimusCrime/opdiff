import Foundation

/// Normalized keys used to decide whether two nodes are "the same" in the Markdown diff.
/// Whitespace runs are collapsed (so re-wrapping a paragraph is not a change), but styling,
/// structure and code are kept (so making a word bold, or editing code, is a change).
/// Source line numbers and diff annotations are never part of a key.
enum MarkdownDiffKey {
    static func block(_ node: MarkdownBlock) -> String {
        switch node.kind {
        case .heading(let level, let text): return "h\(level):" + self.text(text)
        case .paragraph(let text): return "p:" + self.text(text)
        case .list(let list):
            let head = list.ordered ? "ol\(list.start):" : "ul:"
            return head + list.items.map(item).joined(separator: "\u{1}")
        case .codeBlock(let language, let code): return "c\(language ?? ""):" + code
        case .table(let table):
            return "t:\(table.alignments)" + row(table.header) + "\u{1}"
                + table.rows.map { row($0.cells) }.joined(separator: "\u{1}")
        case .blockQuote(let blocks): return "q:" + blocks.map(block).joined(separator: "\u{1}")
        case .thematicBreak: return "hr"
        case .raw(let source): return "r:" + collapse(source)
        }
    }

    static func item(_ item: MarkdownListItem) -> String {
        let box = item.checkbox.map { $0 ? "[x]" : "[ ]" } ?? ""
        return box + "{" + item.blocks.map(block).joined(separator: "\u{2}") + "}"
    }

    static func row(_ cells: [MarkdownText]) -> String {
        cells.map(text).joined(separator: "\u{3}")
    }

    static func text(_ text: MarkdownText) -> String {
        collapse(text.inlines.map(inline).joined())
    }

    static func inline(_ inline: MarkdownInline) -> String {
        func wrap(_ tag: String, _ children: [MarkdownInline]) -> String {
            "\u{4}" + tag + children.map(self.inline).joined() + "\u{5}"
        }
        switch inline {
        case .text(let s): return s
        case .code(let s): return "\u{4}`" + s + "\u{5}"
        case .emphasis(let c): return wrap("e", c)
        case .strong(let c): return wrap("s", c)
        case .strikethrough(let c): return wrap("d", c)
        case .link(let destination, let c): return wrap("a" + (destination ?? "") + "\u{6}", c)
        case .image(let source, let alt): return "\u{4}i" + (source ?? "") + "\u{6}" + alt + "\u{5}"
        case .softBreak: return " "
        case .lineBreak: return "\u{7}"
        case .raw(let s): return "\u{4}r" + s + "\u{5}"
        }
    }

    /// Collapses runs of whitespace to one space and trims the ends.
    static func collapse(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
