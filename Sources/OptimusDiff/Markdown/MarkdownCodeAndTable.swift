import DiffCore
import SwiftUI

/// A fenced or indented code block: monospaced on a rounded background, syntax highlighted
/// when the language is known. Scrolls sideways instead of wrapping, like an editor.
struct MarkdownCodeBlockView: View {
    let language: String?
    let code: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var highlighted: AttributedString?

    private var source: String {
        SyntaxHighlighter.displayText(code.hasSuffix("\n") ? String(code.dropLast()) : code)
    }

    var body: some View {
        ScrollView(.horizontal) {
            Group {
                if let highlighted {
                    Text(highlighted)
                } else {
                    Text(verbatim: source.isEmpty ? " " : source)
                }
            }
            .font(MarkdownStyle.code)
            .lineSpacing(3)
            .fixedSize()
            .padding(12)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MarkdownStyle.codeBackground, in: RoundedRectangle(cornerRadius: 6))
        .task(id: highlightID) {
            guard let language, !language.isEmpty else {
                highlighted = nil
                return
            }
            let result = await SyntaxHighlighter.shared.highlight(
                code: source, language: language, dark: colorScheme == .dark)
            if !Task.isCancelled { highlighted = result }
        }
    }

    private var highlightID: String { "\(language ?? "")#\(colorScheme == .dark)#\(code.hashValue)" }
}

/// A GFM table: bold header, cell borders, column alignment, and a change background per row.
/// Columns take their natural width; when the table is wider than the space available, the
/// widest columns shrink and their text wraps (see `MarkdownTableLayout`).
struct MarkdownTableView: View {
    let table: MarkdownTable
    @Environment(\.markdownChange) private var inherited

    var body: some View {
        let columns = max(table.header.count, table.rows.map(\.cells.count).max() ?? 0)
        MarkdownTableLayout(columns: columns) {
            ForEach(0..<columns, id: \.self) { c in
                cell(c < table.header.count ? table.header[c] : nil, column: c, change: .unchanged, header: true)
            }
            ForEach(table.rows.indices, id: \.self) { r in
                let row = table.rows[r]
                ForEach(0..<columns, id: \.self) { c in
                    cell(c < row.cells.count ? row.cells[c] : nil, column: c, change: row.change, header: false)
                }
            }
        }
        .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: 0.5))
        .padding(.vertical, 1)
        .font(MarkdownStyle.prose)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cell(_ text: MarkdownText?, column: Int, change: MarkdownChange, header: Bool) -> some View {
        let alignment = column < table.alignments.count ? table.alignments[column] : .none
        // A row that differs from its table gets its own colour (and colours its word emphasis).
        let rowChange = change == .unchanged ? inherited : change
        let marked = change != .unchanged && change != inherited
        return Group {
            if let text {
                MarkdownInlineText(text: text)
                    .multilineTextAlignment(alignment.textAlignment)
                    .lineSpacing(2)
                    .fontWeight(header ? .semibold : nil)
            } else {
                Text(verbatim: "")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        // Fill the slot the layout gives the cell, so backgrounds and borders line up per row.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment.frameAlignment)
        .background(header ? Palette.empty : marked ? MarkdownStyle.background(change) : .clear)
        .overlay(alignment: .leading) {
            if marked, column == 0 { MarkdownStyle.bar(change).frame(width: 3) }
        }
        .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: 0.5))
        .environment(\.markdownChange, rowChange)
    }
}

/// Lays out table cells (row-major, `columns` per row). Column widths are computed first, then
/// each row is as tall as its tallest cell at those widths, so wrapped text never overflows
/// into the next row (SwiftUI's `Grid` sizes rows from single-line text).
struct MarkdownTableLayout: Layout {
    let columns: Int
    /// A column never shrinks below this (unless its content is narrower).
    static let minColumnWidth: CGFloat = 80
    /// Natural column width is capped here, so one long cell doesn't take the whole table.
    static let maxColumnWidth: CGFloat = 480

    struct Sizes {
        var widths: [CGFloat] = []
        var heights: [CGFloat] = []
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = measure(width: proposal.width, subviews: subviews)
        return CGSize(width: sizes.widths.reduce(0, +), height: sizes.heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = measure(width: proposal.width ?? bounds.width, subviews: subviews)
        var y = bounds.minY
        for (r, height) in sizes.heights.enumerated() {
            var x = bounds.minX
            for (c, width) in sizes.widths.enumerated() {
                let i = r * columns + c
                guard i < subviews.count else { break }
                subviews[i].place(
                    at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: width, height: height))
                x += width
            }
            y += height
        }
    }

    private func measure(width available: CGFloat?, subviews: Subviews) -> Sizes {
        guard columns > 0 else { return Sizes() }
        let rows = (subviews.count + columns - 1) / columns
        var natural = [CGFloat](repeating: 0, count: columns)
        for (i, view) in subviews.enumerated() {
            let ideal = view.sizeThatFits(.unspecified).width
            natural[i % columns] = max(natural[i % columns], min(ideal.rounded(.up), Self.maxColumnWidth))
        }
        let widths = Self.fit(natural, into: available ?? .infinity)
        var heights = [CGFloat](repeating: 0, count: rows)
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(ProposedViewSize(width: widths[i % columns], height: nil))
            heights[i / columns] = max(heights[i / columns], size.height.rounded(.up))
        }
        return Sizes(widths: widths, heights: heights)
    }

    /// Natural widths when they fit; otherwise narrow columns keep their width and the
    /// remaining space is shared evenly among the wider ones.
    static func fit(_ natural: [CGFloat], into available: CGFloat) -> [CGFloat] {
        guard natural.reduce(0, +) > available else { return natural }
        var widths = natural
        var remaining = available
        var left = natural.count
        for c in natural.indices.sorted(by: { natural[$0] < natural[$1] }) {
            let share = remaining / CGFloat(left)
            widths[c] = min(natural[c], max(share, minColumnWidth))
            remaining = max(0, remaining - widths[c])
            left -= 1
        }
        return widths
    }
}

extension MarkdownTable.Alignment {
    fileprivate var frameAlignment: Alignment {
        switch self {
        case .center: .center
        case .right: .trailing
        case .left, .none: .leading
        }
    }

    fileprivate var textAlignment: TextAlignment {
        switch self {
        case .center: .center
        case .right: .trailing
        case .left, .none: .leading
        }
    }
}
