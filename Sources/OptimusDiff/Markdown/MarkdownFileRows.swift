import DiffCore
import SwiftUI

/// The rendered view of a Markdown file in the diff list. Each top-level block is its own
/// row of the list's LazyVStack, so long documents stay lazy.
struct MarkdownFileRows: View {
    let file: FileDiff
    let model: CompareModel

    var body: some View {
        let comments = model.annotations(for: file).count
        if comments > 0 {
            NoteRow(
                text: "\(comments) comment\(comments == 1 ? "" : "s") on this file. Switch to Source to see them.",
                action: ("Show Source", { model.setRenderedMarkdown(file, false) }))
        }
        if let rendered = model.renderedMarkdown(file) {
            if let document = model.showsMarkdownChanges(file) ? rendered.document : rendered.plain {
                if document.blocks.isEmpty {
                    NoteRow(text: "The file is empty.")
                } else {
                    let baseURL = model.fileURL(file)?.deletingLastPathComponent()
                    let last = document.blocks.count - 1
                    // Ids unique across files: the LazyVStack's children share one identity space.
                    ForEach(document.blocks.indices.map { MarkdownRowKey(fileID: file.id, index: $0) }, id: \.self) {
                        key in
                        let i = key.index
                        MarkdownBlockRow(block: document.blocks[i], isFirst: i == 0, isLast: i == last)
                            .equatable()
                            .environment(\.markdownBaseURL, baseURL)
                    }
                }
            } else {
                NoteRow(text: "Couldn't render this file: \(rendered.error ?? "unknown error").")
            }
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Rendering…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .cardSides()
        }
    }
}

private struct MarkdownRowKey: Hashable {
    let fileID: String
    let index: Int
}

/// One top-level block, padded to read like a document. Added/removed blocks are coloured
/// across the full width of the card, like diff rows.
private struct MarkdownBlockRow: View, Equatable {
    let block: MarkdownBlock
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        MarkdownBlockView(block: block)
            .environment(\.markdownChange, block.change)
            .padding(.top, (isFirst ? 18 : 6) + (isHeading && !isFirst ? 10 : 0))
            .padding(.bottom, isLast ? 18 : 6)
            .padding(.horizontal, 28)
            // A centred reading column; the change background still spans the whole card.
            .frame(maxWidth: MarkdownStyle.readingWidth + 56, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(MarkdownStyle.background(block.change))
            .overlay(alignment: .leading) { MarkdownStyle.bar(block.change).frame(width: 3) }
            .textSelection(.enabled)
            .cardSides()
    }

    private var isHeading: Bool {
        if case .heading = block.kind { return true }
        return false
    }
}

/// Source/Rendered switch in a Markdown file's header, plus the change colouring switch
/// when rendered.
struct MarkdownModeToggle: View {
    let file: FileDiff
    let model: CompareModel

    var body: some View {
        if model.isRenderedMarkdown(file) {
            Toggle(
                isOn: Binding(
                    get: { model.showsMarkdownChanges(file) },
                    set: { model.setShowsMarkdownChanges(file, $0) })
            ) {
                Image(systemName: "plus.forwardslash.minus")
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .help(
                model.showsMarkdownChanges(file)
                    ? "Hide changes: read the file without change colouring"
                    : "Show changes: colour what was added and removed")
        }
        Picker(
            "View",
            selection: Binding(
                get: { model.isRenderedMarkdown(file) },
                set: { model.setRenderedMarkdown(file, $0) })
        ) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .help("Source: the line diff")
                .tag(false)
            Image(systemName: "doc.richtext")
                .help("Rendered: the Markdown as a document")
                .tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help("Show this Markdown file as source or rendered")
    }
}
