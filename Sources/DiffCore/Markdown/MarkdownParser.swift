import Foundation
import Markdown

/// Converts Markdown source into a `MarkdownDocument`, using swift-markdown (cmark-gfm with
/// tables, strikethrough and task lists).
///
/// Each supported node type has one converter function below (blocks) or in
/// `MarkdownParser+Inline.swift` (inlines). Anything else becomes `.raw` with its original source.
public enum MarkdownParser {
    public static func parse(_ source: String) -> MarkdownDocument {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : String(line)
        }
        var blocks: [MarkdownBlock] = []
        var body = lines
        if let end = frontMatterEnd(lines) {
            blocks.append(MarkdownBlock(.raw(lines[0...end].joined(separator: "\n")), lines: 1...(end + 1)))
            // Blank the front matter for cmark (it would read it as a thematic break and a setext
            // heading) while keeping the line numbers of everything after it.
            for i in 0...end { body[i] = "" }
        }
        // Smart punctuation off: the rendered text should match the source characters.
        let document = Document(parsing: body.joined(separator: "\n"), options: [.disableSmartOpts])
        blocks += MarkdownConverter(lines: lines).blocks(document)
        return MarkdownDocument(blocks: blocks)
    }

    /// Index of the closing `---` (or `...`) line of YAML front matter starting on the first line.
    static func frontMatterEnd(_ lines: [String]) -> Int? {
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        for i in 1..<lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line == "---" || line == "..." { return i }
        }
        return nil
    }
}

/// Converts swift-markdown nodes into our model. Holds the source lines for `.raw` fallbacks.
struct MarkdownConverter {
    let lines: [String]

    func blocks(_ container: Markup) -> [MarkdownBlock] {
        container.children.map(block)
    }

    func block(_ node: Markup) -> MarkdownBlock {
        let kind: MarkdownBlock.Kind
        switch node {
        case let n as Heading: kind = heading(n)
        case let n as Paragraph: kind = .paragraph(text(n))
        case let n as UnorderedList: kind = .list(MarkdownList(ordered: false, items: n.listItems.map(listItem)))
        case let n as OrderedList: kind = orderedList(n)
        case let n as CodeBlock: kind = codeBlock(n)
        case let n as Table: kind = table(n)
        case let n as BlockQuote: kind = .blockQuote(blocks(n))
        case is ThematicBreak: kind = .thematicBreak
        default: kind = .raw(source(of: node))
        }
        return MarkdownBlock(kind, lines: lineRange(of: node))
    }

    func heading(_ node: Heading) -> MarkdownBlock.Kind {
        .heading(level: node.level, text(node))
    }

    func orderedList(_ node: OrderedList) -> MarkdownBlock.Kind {
        .list(MarkdownList(ordered: true, start: Int(node.startIndex), items: node.listItems.map(listItem)))
    }

    func listItem(_ node: ListItem) -> MarkdownListItem {
        MarkdownListItem(checkbox: node.checkbox.map { $0 == .checked }, blocks: blocks(node))
    }

    func codeBlock(_ node: CodeBlock) -> MarkdownBlock.Kind {
        var code = node.code
        if code.hasSuffix("\n") { code.removeLast() }
        let language = node.language?.trimmingCharacters(in: .whitespaces)
        return .codeBlock(language: language?.isEmpty == false ? language : nil, code: code)
    }

    func table(_ node: Table) -> MarkdownBlock.Kind {
        let columns = max(node.maxColumnCount, node.columnAlignments.count)
        func padded(_ cells: [MarkdownText]) -> [MarkdownText] {
            cells + Array(repeating: MarkdownText([]), count: max(0, columns - cells.count))
        }
        let alignments: [MarkdownTable.Alignment] = node.columnAlignments.map {
            switch $0 {
            case .left: return .left
            case .center: return .center
            case .right: return .right
            case nil: return .none
            }
        }
        return .table(
            MarkdownTable(
                alignments: alignments + Array(repeating: .none, count: max(0, columns - alignments.count)),
                header: padded(node.head.cells.map(text)),
                rows: node.body.rows.map { MarkdownTableRow(cells: padded($0.cells.map(text))) }))
    }

    /// 1-based source lines of a node.
    func lineRange(of node: Markup) -> ClosedRange<Int>? {
        guard let range = node.range else { return nil }
        let lower = max(1, range.lowerBound.line)
        var upper = max(lower, range.upperBound.line)
        // cmark ends some blocks (e.g. lists) on the blank line after them.
        while upper > lower, upper <= lines.count, lines[upper - 1].trimmingCharacters(in: .whitespaces).isEmpty {
            upper -= 1
        }
        return lower...upper
    }

    /// The original source lines of a node, for `.raw`. Falls back to re-formatting the node.
    func source(of node: Markup) -> String {
        guard let range = lineRange(of: node), range.lowerBound <= lines.count else { return node.format() }
        var slice = Array(lines[(range.lowerBound - 1)..<min(range.upperBound, lines.count)])
        while let last = slice.last, last.trimmingCharacters(in: .whitespaces).isEmpty { slice.removeLast() }
        return slice.joined(separator: "\n")
    }
}
