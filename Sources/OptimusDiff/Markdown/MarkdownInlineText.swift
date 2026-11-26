import DiffCore
import SwiftUI

extension EnvironmentValues {
    /// The change of the nearest changed container (block, list item, table row): colours word
    /// emphasis, and keeps nested nodes with the same change from being marked twice.
    @Entry var markdownChange: MarkdownChange = .unchanged
    /// Directory of the Markdown file, for resolving relative links.
    @Entry var markdownBaseURL: URL?
}

/// Prose metrics shared by the rendered Markdown views.
enum MarkdownStyle {
    static let fontSize: CGFloat = 14
    static let prose = Font.system(size: fontSize)
    static let lineSpacing: CGFloat = 4
    static let code = Font.system(size: 12, design: .monospaced)
    static let codeBackground = Color.primary.opacity(0.06)
    static let readingWidth: CGFloat = 860

    static func headingFont(_ level: Int) -> Font {
        let sizes: [CGFloat] = [26, 21, 17.5, 15, 14, 13]
        return .system(size: sizes[min(max(level, 1), 6) - 1], weight: .semibold)
    }

    static func background(_ change: MarkdownChange) -> Color {
        switch change {
        case .added: Palette.addBg
        case .removed: Palette.delBg
        case .unchanged: .clear
        }
    }

    static func bar(_ change: MarkdownChange) -> Color {
        switch change {
        case .added: Color.green.opacity(0.75)
        case .removed: Color.red.opacity(0.75)
        case .unchanged: .clear
        }
    }

    static func word(_ change: MarkdownChange) -> Color? {
        switch change {
        case .added: Palette.addWord
        case .removed: Palette.delWord
        case .unchanged: nil
        }
    }
}

extension View {
    /// Marks an added/removed node: diff-row background plus a coloured bar on the leading
    /// edge (readable in both themes). Does nothing when an enclosing node already shows
    /// the same change. `inset` is the space between the bar and the content; with `alignInset`
    /// unmarked content is inset too, so siblings (list items) stay aligned.
    func markdownChange(_ change: MarkdownChange, inset: CGFloat = 8, alignInset: Bool = false) -> some View {
        modifier(MarkdownChangeMark(change: change, inset: inset, alignInset: alignInset))
    }
}

private struct MarkdownChangeMark: ViewModifier {
    let change: MarkdownChange
    let inset: CGFloat
    let alignInset: Bool
    @Environment(\.markdownChange) private var inherited

    func body(content: Content) -> some View {
        if change == .unchanged || change == inherited {
            content.padding(.leading, alignInset ? inset : 0)
        } else {
            content
                .padding(.leading, inset)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MarkdownStyle.background(change))
                .overlay(alignment: .leading) {
                    MarkdownStyle.bar(change).frame(width: 3)
                }
                .environment(\.markdownChange, change)
        }
    }
}

/// Inline Markdown as one `Text`, so it wraps and selects like any paragraph.
struct MarkdownInlineText: View {
    let text: MarkdownText
    @Environment(\.markdownChange) private var change
    @Environment(\.markdownBaseURL) private var baseURL

    var body: some View {
        MarkdownInlines.text(text, word: MarkdownStyle.word(change), baseURL: baseURL)
    }
}

enum MarkdownInlines {
    /// Builds the text. Word emphasis (`text.emphasis`, offsets into `plainText`) is painted with
    /// `word` as each piece is appended, so decorations such as the image symbol don't shift it.
    static func text(_ text: MarkdownText, word: Color?, baseURL: URL?) -> Text {
        var builder = Builder(emphasis: word == nil ? [] : text.emphasis, word: word, baseURL: baseURL)
        builder.walk(text.inlines, Attributes())
        var result = Text(verbatim: "")
        for segment in builder.segments {
            switch segment {
            case .text(let string): result = Text("\(result)\(Text(string))")
            case .image: result = Text("\(result)\(Image(systemName: "photo"))")
            }
        }
        return result
    }

    private enum Segment {
        case text(AttributedString)
        case image
    }

    private struct Attributes {
        var intent: InlinePresentationIntent = []
        var link: URL?
        var isLink = false
    }

    private struct Builder {
        let emphasis: [Range<Int>]
        let word: Color?
        let baseURL: URL?
        var segments: [Segment] = []
        /// Characters of `plainText` appended so far.
        var offset = 0

        mutating func walk(_ inlines: [MarkdownInline], _ attributes: Attributes) {
            for inline in inlines {
                var a = attributes
                switch inline {
                case .text(let s), .raw(let s):
                    append(s, a)
                case .code(let s):
                    a.intent.insert(.code)
                    append(s, a, background: MarkdownStyle.codeBackground)
                case .emphasis(let children):
                    a.intent.insert(.emphasized)
                    walk(children, a)
                case .strong(let children):
                    a.intent.insert(.stronglyEmphasized)
                    walk(children, a)
                case .strikethrough(let children):
                    a.intent.insert(.strikethrough)
                    walk(children, a)
                case .link(let destination, let children):
                    a.isLink = true
                    a.link = destination.flatMap(resolve)
                    walk(children, a)
                case .image(_, let alt):
                    segments.append(.image)
                    append(alt.isEmpty ? "" : " " + alt, a, secondary: true, decoration: alt.isEmpty ? 0 : 1)
                case .softBreak:
                    append(" ", a)
                case .lineBreak:
                    append("\n", a)
                }
            }
        }

        /// `decoration`: leading characters that aren't part of `plainText`.
        private mutating func append(
            _ s: String, _ a: Attributes, background: Color? = nil, secondary: Bool = false, decoration: Int = 0
        ) {
            guard !s.isEmpty else { return }
            var piece = AttributedString(s)
            if !a.intent.isEmpty { piece.inlinePresentationIntent = a.intent }
            if let link = a.link { piece.link = link }
            if a.isLink { piece.foregroundColor = .accentColor }
            if secondary { piece.foregroundColor = .secondary }
            if let background { piece.backgroundColor = background }
            let count = piece.characters.count - decoration
            if let word {
                for r in emphasis {
                    let lower = max(r.lowerBound - offset, 0)
                    let upper = min(r.upperBound - offset, count)
                    guard lower < upper else { continue }
                    let start = piece.characters.index(piece.startIndex, offsetBy: lower + decoration)
                    let end = piece.characters.index(start, offsetBy: upper - lower)
                    piece[start..<end].backgroundColor = word
                }
            }
            offset += count
            if case .text(let previous) = segments.last {
                segments[segments.count - 1] = .text(previous + piece)
            } else {
                segments.append(.text(piece))
            }
        }

        /// Absolute URLs as-is; relative paths against the file's directory (opened in the
        /// default app). In-page anchors aren't clickable.
        private func resolve(_ destination: String) -> URL? {
            let trimmed = destination.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
            if let url = URL(string: trimmed), url.scheme != nil { return url }
            guard let baseURL else { return nil }
            let path = trimmed.split(separator: "#", maxSplits: 1).first.map(String.init) ?? trimmed
            let decoded = path.removingPercentEncoding ?? path
            return path.hasPrefix("/") ? nil : baseURL.appendingPathComponent(decoded).standardizedFileURL
        }
    }
}
