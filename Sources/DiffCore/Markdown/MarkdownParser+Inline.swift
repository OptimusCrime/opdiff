import Foundation
import Markdown

// Inline conversion: one case per supported inline node; anything else becomes `.raw`.
extension MarkdownConverter {
    func text(_ container: Markup) -> MarkdownText {
        MarkdownText(inlines(container))
    }

    func inlines(_ container: Markup) -> [MarkdownInline] {
        container.children.map(inline)
    }

    func inline(_ node: Markup) -> MarkdownInline {
        switch node {
        case let n as Markdown.Text: return .text(n.string)
        case let n as InlineCode: return .code(n.code)
        case let n as Emphasis: return .emphasis(inlines(n))
        case let n as Strong: return .strong(inlines(n))
        case let n as Strikethrough: return .strikethrough(inlines(n))
        case let n as Link: return .link(destination: n.destination, inlines(n))
        case let n as Image: return image(n)
        case is SoftBreak: return .softBreak
        case is LineBreak: return .lineBreak
        case let n as InlineHTML: return .raw(n.rawHTML)
        default: return .raw(node.format())
        }
    }

    /// Images are shown by their alt text (which is also their `plainText`).
    func image(_ node: Image) -> MarkdownInline {
        .image(source: node.source, alt: inlines(node).map(\.plainText).joined())
    }
}
