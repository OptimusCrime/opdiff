import Foundation

/// Diff algorithm passed per command (`--diff-algorithm`), so the user's global git
/// config is never changed. `.gitConfig` leaves it to their config.
public enum DiffAlgorithm: String, CaseIterable, Sendable, Identifiable {
    case myers, minimal, patience, histogram, gitConfig

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .myers: "Myers (fastest, git's default)"
        case .minimal: "Minimal"
        case .patience: "Patience"
        case .histogram: "Histogram"
        case .gitConfig: "Use my git config"
        }
    }

    var arguments: [String] { self == .gitConfig ? [] : ["--diff-algorithm=\(rawValue)"] }
}

public struct GitError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
}

private final class DataBox: @unchecked Sendable { var data = Data() }

/// Thin wrapper around the `git` command line tool. All calls are blocking;
/// call them off the main thread.
public enum Git {
    static let executable: String = {
        for path in ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/usr/bin/git"]
        where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return "/usr/bin/git"
    }()

    @discardableResult
    public static func run(
        _ args: [String], in dir: URL, allowedExitCodes: Set<Int32> = [0],
        input: Data? = nil
    ) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments =
            [
                "-c", "core.quotePath=false", "-c", "color.ui=never",
                "-c", "diff.suppressBlankEmpty=false",
            ] + args
        process.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_PAGER"] = "cat"
        env["GIT_OPTIONAL_LOCKS"] = "0"  // don't take the index lock while the user works
        process.environment = env

        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let inPipe = input.map { _ in Pipe() }
        process.standardInput = inPipe ?? FileHandle.nullDevice
        do { try process.run() } catch {
            throw GitError(message: "Could not run git: \(error.localizedDescription)")
        }
        if let input, let inPipe {
            DispatchQueue.global().async {
                try? inPipe.fileHandleForWriting.write(contentsOf: input)
                try? inPipe.fileHandleForWriting.close()
            }
        }

        // Drain stderr concurrently so a chatty git can't deadlock on a full pipe.
        let errBox = DataBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errBox.data = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()

        guard allowedExitCodes.contains(process.terminationStatus) else {
            let msg = String(decoding: errBox.data, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw GitError(
                message: msg.isEmpty
                    ? "git \(args.joined(separator: " ")) failed (exit \(process.terminationStatus))"
                    : msg)
        }
        return data
    }

    /// Fixed a/ b/ prefixes, regardless of diff.noprefix / diff.mnemonicPrefix in the user's config.
    static let diffFlags = ["--no-color", "--no-ext-diff", "--src-prefix=a/", "--dst-prefix=b/"]

    static func string(_ args: [String], in dir: URL) throws -> String {
        String(decoding: try run(args, in: dir), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func repositoryInfo(at url: URL) throws -> RepositoryInfo {
        let root = URL(fileURLWithPath: try string(["rev-parse", "--show-toplevel"], in: url))

        let refs = try string(
            ["for-each-ref", "--sort=-committerdate", "--format=%(refname)", "refs/heads", "refs/remotes"],
            in: root)
        var local: [String] = []
        var remote: [String] = []
        for ref in refs.split(separator: "\n").map(String.init) {
            if ref.hasPrefix("refs/heads/") {
                local.append(String(ref.dropFirst("refs/heads/".count)))
            } else if ref.hasPrefix("refs/remotes/"), !ref.hasSuffix("/HEAD") {
                remote.append(String(ref.dropFirst("refs/remotes/".count)))
            }
        }

        let current = try? string(["symbolic-ref", "--quiet", "--short", "HEAD"], in: root)

        // Prefer what GitHub would use as the PR base: the remote's default branch.
        var defaultBase = try? string(["symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD"], in: root)
        if defaultBase?.isEmpty ?? true {
            defaultBase =
                ["origin/main", "origin/master"].first(where: remote.contains)
                ?? ["main", "master", "develop", "trunk"].first(where: local.contains)
        }

        return RepositoryInfo(
            root: root, branches: local + remote,
            currentBranch: current?.isEmpty == false ? current : nil,
            defaultBase: defaultBase)
    }

    /// Same semantics as GitHub's compare view (`base...head`): changes on `head`
    /// since it diverged from `base`. With `includeWorkingTree`, `head` must be the
    /// checked-out branch, and staged, unstaged and untracked changes are included.
    public static func compare(
        repo: URL, base: String, head: String, includeWorkingTree: Bool,
        algorithm: DiffAlgorithm = .gitConfig,
        ignoreWhitespace: Bool = false
    ) throws -> Comparison {
        for ref in [base, head] {
            guard (try? run(["rev-parse", "--verify", "--quiet", "\(ref)^{commit}"], in: repo)) != nil else {
                throw GitError(message: "Unknown branch or revision: \(ref)")
            }
        }

        let mergeBase = (try? string(["merge-base", base, head], in: repo)).flatMap { $0.isEmpty ? nil : $0 }
        let files = try diff(
            repo: repo, from: mergeBase ?? base, to: includeWorkingTree ? nil : head,
            algorithm: algorithm, ignoreWhitespace: ignoreWhitespace)
        let commits = try log(["\(base)..\(head)"], in: repo)
        return Comparison(files: files, commits: commits, mergeBase: mergeBase)
    }

    /// Only the work since the last commit: staged, unstaged and untracked changes
    /// compared with `HEAD`. No commits and no merge base.
    public static func uncommitted(
        repo: URL, algorithm: DiffAlgorithm = .gitConfig, ignoreWhitespace: Bool = false
    ) throws -> Comparison {
        guard (try? run(["rev-parse", "--verify", "--quiet", "HEAD^{commit}"], in: repo)) != nil else {
            throw GitError(message: "This repository has no commits yet.")
        }
        let files = try diff(
            repo: repo, from: "HEAD", to: nil, algorithm: algorithm, ignoreWhitespace: ignoreWhitespace)
        return Comparison(files: files, commits: [], mergeBase: nil)
    }

    /// What one commit changed, compared with `parent`: its first parent, or the empty tree
    /// for a root commit. Lists just that commit, even when it's a merge.
    public static func singleCommit(
        repo: URL, commit: String, parent: String, algorithm: DiffAlgorithm = .gitConfig,
        ignoreWhitespace: Bool = false
    ) throws -> Comparison {
        let files = try diff(
            repo: repo, from: parent, to: commit, algorithm: algorithm, ignoreWhitespace: ignoreWhitespace)
        return Comparison(files: files, commits: try log(["-n", "1", commit], in: repo), mergeBase: nil)
    }

    /// The commit `count` first-parent steps behind `ref` (like `ref~count`), for "the last N
    /// commits". A shorter history stops at the root commit.
    public static func commitBehind(repo: URL, ref: String, count: Int) throws -> String {
        if let commit = try? string(["rev-parse", "--verify", "--quiet", "\(ref)~\(count)^{commit}"], in: repo),
            !commit.isEmpty
        {
            return commit
        }
        return try string(["rev-list", "--first-parent", "--max-parents=0", ref], in: repo)
    }

    /// The empty tree's id (it depends on the repository's hash algorithm). Root commits are compared with it.
    public static func emptyTree(repo: URL) throws -> String {
        try string(["hash-object", "-t", "tree", "--stdin"], in: repo)
    }

    /// `from` against `to`, or against the working tree (plus untracked files) when `to` is nil.
    private static func diff(
        repo: URL, from: String, to: String?, algorithm: DiffAlgorithm, ignoreWhitespace: Bool
    ) throws -> [FileDiff] {
        var args =
            ["diff"] + diffFlags + algorithm.arguments + (ignoreWhitespace ? ["-w"] : [])
            + ["--find-renames", from]
        if let to { args.append(to) }
        args.append("--")

        var files = DiffParser.parse(try run(args, in: repo))
        if ignoreWhitespace {
            // -w leaves a header without hunks for files whose only changes were whitespace.
            files.removeAll { $0.status == .modified && $0.hunks.isEmpty && !$0.isBinary }
        }
        if to == nil {
            files += try untrackedFiles(in: repo)
            files.sort { $0.path < $1.path }
        }
        return files
    }

    /// One file's diff with `context` lines around each change (git's -U), for "show more context".
    /// `to` nil compares with the working tree.
    public static func fileDiff(
        repo: URL, from: String, to: String?, path: String, oldPath: String?,
        context: Int, algorithm: DiffAlgorithm = .gitConfig,
        ignoreWhitespace: Bool = false
    ) throws -> FileDiff? {
        var args =
            ["diff"] + diffFlags + algorithm.arguments + (ignoreWhitespace ? ["-w"] : [])
            + ["-U\(context)", "--find-renames", from]
        if let to { args.append(to) }
        args += ["--", path]
        if let oldPath, oldPath != path { args.append(oldPath) }
        return DiffParser.parse(try run(args, in: repo)).first { $0.path == path }
    }

    /// A file's contents at `ref` (`git show ref:path`), for rendering a whole file. `path` is
    /// relative to the repository root.
    public static func fileContents(repo: URL, ref: String, path: String) throws -> String {
        String(decoding: try run(["show", "--no-textconv", "\(ref):\(path)"], in: repo), as: UTF8.self)
    }

    /// The paths (relative to the repo) that .gitignore excludes.
    public static func ignoredPaths(_ paths: [String], in repo: URL) -> Set<String> {
        guard !paths.isEmpty else { return [] }
        let input = Data(paths.joined(separator: "\0").utf8 + [0])
        guard
            let out = try? run(
                ["check-ignore", "--stdin", "-z"], in: repo,
                allowedExitCodes: [0, 1], input: input)
        else { return [] }
        return Set(out.split(separator: 0).map { String(decoding: $0, as: UTF8.self) })
    }

    /// The most recent commits reachable from `ref`, newest first.
    public static func history(repo: URL, ref: String, limit: Int = 300) throws -> [Commit] {
        try log(["-n", String(limit), ref], in: repo)
    }

    static func log(_ revisionArgs: [String], in repo: URL) throws -> [Commit] {
        let out = try string(["log", "--format=%H%x1f%h%x1f%an%x1f%ar%x1f%P%x1f%s"] + revisionArgs + ["--"], in: repo)
        return out.split(separator: "\n").compactMap { line -> Commit? in
            let f = line.split(separator: "\u{1f}", maxSplits: 5, omittingEmptySubsequences: false).map(String.init)
            guard f.count == 6 else { return nil }
            return Commit(
                sha: f[0], hash: f[1], subject: f[5], author: f[2], date: f[3],
                parents: f[4].split(separator: " ").map(String.init))
        }
    }

    static func untrackedFiles(in repo: URL) throws -> [FileDiff] {
        let data = try run(["ls-files", "--others", "--exclude-standard", "-z"], in: repo)
        let paths = data.split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        return paths.prefix(500).flatMap { path -> [FileDiff] in
            guard
                let out = try? run(
                    ["diff"] + diffFlags + ["--no-index", "--", "/dev/null", path],
                    in: repo, allowedExitCodes: [0, 1])
            else { return [] }
            return DiffParser.parse(out)
        }
    }
}
