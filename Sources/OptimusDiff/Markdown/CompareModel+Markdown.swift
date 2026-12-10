import DiffCore
import Foundation

/// A Markdown file rendered as a document, or why it couldn't be. `key` says which version of
/// the comparison it was made for (see `markdownKey`).
struct RenderedMarkdown {
    let key: String
    let document: MarkdownDocument?
    /// `document` without change marks: a plain read of the file (see `withoutChanges`).
    let plain: MarkdownDocument?
    let error: String?

    init(key: String, document: MarkdownDocument?, error: String? = nil) {
        self.key = key
        self.document = document
        self.plain = document?.withoutChanges()
        self.error = error
    }
}

extension CompareModel {
    // MARK: Source / Rendered

    /// Markdown files can be shown rendered; binary ones can't.
    func offersRenderedMarkdown(_ file: FileDiff) -> Bool {
        !file.isBinary && MarkdownFile.isMarkdown(path: file.path)
    }

    func isRenderedMarkdown(_ file: FileDiff) -> Bool {
        offersRenderedMarkdown(file) && (markdownRendered[file.id] ?? renderMarkdownByDefault)
    }

    func setRenderedMarkdown(_ file: FileDiff, _ rendered: Bool) {
        markdownRendered[file.id] = rendered
        // Line-based state doesn't apply to the rendered view.
        if rendered, lineSelection?.fileID == file.id { lineSelection = nil }
    }

    // MARK: Change colouring

    /// The per-file choice, or by default: off when the whole file is new, deleted or rewritten
    /// (colouring would mark everything), on otherwise.
    func showsMarkdownChanges(_ file: FileDiff) -> Bool {
        if let choice = markdownShowsChanges[file.id] { return choice }
        if file.status == .added || file.status == .deleted { return false }
        return renderedMarkdown(file)?.document?.isEntirelyChanged != true
    }

    func setShowsMarkdownChanges(_ file: FileDiff, _ shows: Bool) {
        markdownShowsChanges[file.id] = shows
    }

    // MARK: Loading

    /// The two refs the file is compared between, as in `reloadWithContext`; nil `to` is the working tree.
    private var markdownRefs: (from: String, to: String?) {
        (onlyUncommitted ? "HEAD" : mergeBase ?? base, effectiveUncommitted ? nil : head)
    }

    /// Changes when the comparison or the file's changes do, so a stale document is reloaded.
    /// `changeHash` covers working tree edits: any edit to the file changes its diff.
    func markdownKey(_ file: FileDiff) -> String {
        let (from, to) = markdownRefs
        return [
            repo?.path ?? "", from, to ?? "<worktree>", file.oldPath ?? "", file.path, file.status.rawValue,
            String(file.changeHash),
        ].joined(separator: "|")
    }

    /// For the view's `.task(id:)`: nil when nothing needs loading.
    func markdownTaskID(_ file: FileDiff) -> String? {
        guard isRenderedMarkdown(file), !isCollapsed(file), !isLargeHidden(file) else { return nil }
        return markdownKey(file)
    }

    /// The document to show. May be one made for an older version of the file while the
    /// current one loads, so a refresh doesn't flash a loading state.
    func renderedMarkdown(_ file: FileDiff) -> RenderedMarkdown? { markdownDocuments[file.id] }

    func ensureMarkdownLoaded(_ file: FileDiff) async {
        guard let repo, isRenderedMarkdown(file) else { return }
        let key = markdownKey(file)
        guard markdownDocuments[file.id]?.key != key else { return }
        let (from, to) = markdownRefs
        let (status, path, oldPath) = (file.status, file.path, file.oldPath ?? file.path)
        let result = await Task.detached(priority: .userInitiated) { () -> RenderedMarkdown in
            do {
                let old = status == .added ? nil : try Git.fileContents(repo: repo, ref: from, path: oldPath)
                let new: String?
                if status == .deleted {
                    new = nil
                } else if let to {
                    new = try Git.fileContents(repo: repo, ref: to, path: path)
                } else {
                    let data = try Data(contentsOf: repo.appendingPathComponent(path))
                    new = String(decoding: data, as: UTF8.self)
                }
                return RenderedMarkdown(key: key, document: MarkdownDiff.diff(old: old, new: new))
            } catch {
                return RenderedMarkdown(key: key, document: nil, error: error.localizedDescription)
            }
        }.value
        guard !Task.isCancelled, let current = self.file(id: file.id), markdownKey(current) == key else { return }
        markdownDocuments[file.id] = result
    }
}
