import DiffCore
import SwiftUI

/// One Markdown block, rendered natively. Nested blocks (list items, quotes) recurse.
struct MarkdownBlockView: View {
    let block: MarkdownBlock
    /// List nesting, for bullet styles.
    var depth = 0

    var body: some View {
        content.markdownChange(block.change)
    }

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .heading(let level, let text):
            VStack(alignment: .leading, spacing: 6) {
                MarkdownInlineText(text: text)
                    .font(MarkdownStyle.headingFont(level))
                    .foregroundStyle(level == 6 ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                if level <= 2 {
                    Palette.border.frame(height: 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .paragraph(let text):
            MarkdownInlineText(text: text)
                .font(MarkdownStyle.prose)
                .lineSpacing(MarkdownStyle.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .list(let list):
            MarkdownListView(list: list, depth: depth)
        case .codeBlock(let language, let code):
            MarkdownCodeBlockView(language: language, code: code)
        case .table(let table):
            MarkdownTableView(table: table)
        case .blockQuote(let children):
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 3)
                    .frame(maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(children.indices, id: \.self) { i in
                        MarkdownBlockView(block: children[i], depth: depth)
                    }
                }
                .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .thematicBreak:
            Palette.border.frame(height: 2).padding(.vertical, 6)
        case .raw(let source):
            Text(verbatim: source.hasSuffix("\n") ? String(source.dropLast()) : source)
                .font(MarkdownStyle.code)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("Shown as Markdown source: not rendered yet")
        }
    }
}

struct MarkdownListView: View {
    let list: MarkdownList
    let depth: Int

    var body: some View {
        let markers = Self.markers(list, depth: depth)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(list.items.indices, id: \.self) { i in
                let item = list.items[i]
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    marker(markers[i], checkbox: item.checkbox)
                        .frame(minWidth: list.ordered ? 22 : 14, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(item.blocks.indices, id: \.self) { j in
                            MarkdownBlockView(block: item.blocks[j], depth: depth + 1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .markdownChange(item.change, inset: 4, alignInset: list.items.contains { $0.change != .unchanged })
            }
        }
        .font(MarkdownStyle.prose)
    }

    @ViewBuilder
    private func marker(_ text: String, checkbox: Bool?) -> some View {
        if let checkbox {
            Image(systemName: checkbox ? "checkmark.square.fill" : "square")
                .foregroundStyle(checkbox ? Color.accentColor : Color.secondary)
        } else {
            Text(text).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    /// Bullets by depth; for ordered lists, removed items keep their old number and the
    /// rest are numbered as in the new file.
    static func markers(_ list: MarkdownList, depth: Int) -> [String] {
        guard list.ordered else {
            let bullet = ["•", "◦", "▪"][depth % 3]
            return Array(repeating: bullet, count: list.items.count)
        }
        var old = list.start
        var new = list.start
        return list.items.map { item in
            switch item.change {
            case .removed:
                defer { old += 1 }
                return "\(old)."
            case .added:
                defer { new += 1 }
                return "\(new)."
            case .unchanged:
                defer {
                    old += 1
                    new += 1
                }
                return "\(new)."
            }
        }
    }
}
