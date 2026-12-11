# OptimusDiff

<img src="Resources/AppIcon.png" width="96" alt="OptimusDiff icon">

OptimusDiff (`opdiff` on the command line).

A small native macOS app for reviewing the diff between two branches before opening a pull request, like GitHub's "Comparing changes" page, but local. It can also ask [Claude Code](https://docs.claude.com/en/docs/claude-code/overview) to point out the lines that deserve your attention.

Requires macOS 14+ and Xcode / Command Line Tools.

<p align="center">
  <a href="docs/screenshot-2.png"><img src="docs/screenshot-2.png" width="49%" alt="OptimusDiff showing a commit's changes: file tree on the left, syntax-highlighted unified diff on the right"></a>
  <a href="docs/screenshot-1.png"><img src="docs/screenshot-1.png" width="49%" alt="A README.md diff in the Rendered Markdown view, with the added list item highlighted"></a>
  <br>
  <sub><i>Left: a commit's changes with syntax highlighting. Right: a Markdown file in the Rendered view. Click to enlarge.</i></sub>
</p>

## Why

OptimusDiff exists to make it as easy as possible to review your own changes before opening a pull request. Run `opdiff` in a repository and you see everything the branch changes (committed, uncommitted and untracked) in one window, the way the pull request will look.

There are plenty of similar tools: git GUIs, IDE diff views, `git difftool` setups and dedicated diff apps. None of them were as quick and simple to use as I wanted. This one is built around my own workflow, but if it fits yours too, feel free to use it.

## Features

**Comparing**
- Pick **base** and **compare** branches (searchable; you can also type any ref: tag, SHA, `HEAD~3`)
- Or switch to **Commits** mode to compare two commits on one branch: pick the base commit first, then the compare picker lists only the commits after it
- Or switch to **Single Commit** mode to see what one commit changed. It opens on the branch's latest commit, and H / L or the arrows step to older and newer commits. You can also click a commit in the commit list to jump to it
- GitHub semantics: shows what `compare` adds since it diverged from `base` (`base...compare`)
- **Committed + uncommitted** (the default): adds staged, unstaged and untracked work when `compare` is the checked-out branch. Useful for reviewing what an AI agent just did before committing
- **Committed only** or **Uncommitted only**, from the same menu in the toolbar. Uncommitted only shows just the work since the last commit (the working tree against `HEAD`), handy when you're adding to a branch and only want to see what changed since you last committed
- **Refreshes automatically** when files in the repository change or branches move (ignores files in `.gitignore`)
- **Hide whitespace changes** (`git diff -w`)

**Reading the diff**
- All changed files in one scroll with sticky headers, plus a collapsible folder tree
- Unified or split view, "Viewed" checkboxes, commit list, renames/binary/new/deleted files
- Syntax highlighting for ~190 languages (GitHub light/dark themes), done lazily as files scroll into view
- **Word-level highlighting** of what changed inside a modified line
- **Rendered Markdown**: switch a `.md` file from Source to Rendered to read it as a document (headings, lists, tables, code blocks…) with added and removed blocks, list items and table rows highlighted, and changed words marked. The ± button hides the change colouring to read the file plainly. Anything not supported yet is shown as its Markdown source. Settings can open Markdown files rendered by default
- **More context** / **Full file** buttons on each file
- **Find in diff** (⌘F) across every file
- Keyboard navigation between changes and comments (see below)
- Select lines (click, shift-click) to copy them, copy them as a diff or as a `path:line` reference
- **Open in editor** at the right line: VS Code, Cursor, Zed, Sublime Text, IntelliJ IDEA, Xcode, the default app, or a custom command (Settings, ⌘,)

**Claude review** (optional)
- **Ask Claude** sends the diff to Claude Code, which returns a summary and comments on specific lines (important / attention / info). Comments show inline in the diff and in a side panel; click one to jump to it
- **Preview Prompt…** shows the full prompt and lets you edit it before sending
- **Ask about lines**: select lines and press **A** (or right-click) to ask Claude a question; the answer appears under the lines
- **Resolve** comments as you go, and hide resolved ones
- Reviews and questions are saved per comparison in `~/Library/Application Support/OptimusDiff`, and flagged when the diff has changed since

The review runs your `claude` command (or a shell alias for it, set in the Ask Claude popover) through your login shell with read-only tools: `Read`, `Grep`, `Glob`, and Bash limited to `git diff`, `git show` and `git log`. It needs the [Claude Code CLI](https://docs.claude.com/en/docs/claude-code/overview) installed and logged in; everything else works without it.

## Install

### Download

Get `OptimusDiff-<version>.dmg` from the [latest release](https://github.com/OptimusCrime/opdiff/releases/latest), open it and drag **OptimusDiff** to **Applications**. It runs on macOS 14 or later, on Apple Silicon and Intel.

The app isn't signed with an Apple Developer ID, so macOS blocks the first launch. Either open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**, or clear the quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/OptimusDiff.app
```

To get the `opdiff` command (and `git opdiff`), link the launcher that ships inside the app onto your PATH:

```sh
mkdir -p ~/.local/bin
ln -sf /Applications/OptimusDiff.app/Contents/Resources/opdiff ~/.local/bin/opdiff
ln -sf opdiff ~/.local/bin/git-opdiff
```

### From source

```sh
make install            # builds OptimusDiff.app → /Applications, the opdiff command → ~/.local/bin
make install PREFIX=/usr/local/bin   # if ~/.local/bin isn't on your PATH
```

## Usage

From inside any repository:

```sh
opdiff                 # current branch vs. default base (origin/HEAD, else main/master)
opdiff main            # current branch vs. main
opdiff main feature/x  # feature/x vs. main
opdiff -c              # the last commit (opens in Single Commit mode)
opdiff -c 5            # the last 5 commits, as one diff (opens in Commits mode)
opdiff -u              # uncommitted changes only (since the last commit)
opdiff -C              # committed changes only
opdiff <sha1> <sha2>   # changes between two commits (opens in Commits mode)
```

| Option | Long form | Shows |
| --- | --- | --- |
| `-c [n]` | `--commit [n]` | The last `n` commits of the current branch (default 1) |
| `-u` | `--uncommitted` | Uncommitted changes only, also available as `--only-uncommitted` |
| `-C` | `--committed-only` | Committed changes only |

`git opdiff …` works too (installed as a `git-opdiff` link; git runs any `git-<name>` on your PATH as `git <name>`).

Claude Code (or any agent) can open it the same way. For example, ask *"open the diff against main in OptimusDiff"* and it will run `opdiff main`.

You can also launch the app directly and use **File → Open Repository… (⌘O)**, drop a folder on the window, or pick a recent repo.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| J / K | Next / previous change |
| N / P | Next / previous comment |
| V | Toggle "Viewed" and go to the next file |
| H / L | Older / newer commit (Single Commit mode) |
| O | Open the current line in your editor |
| A | Ask Claude about the selected lines |
| ⌘F, ⌘G, ⇧⌘G | Find in diff, next / previous match |
| ⇧⌘C, ⌥⇧⌘C | Copy selected lines, as a diff |
| ⌘O | Open repository |
| ⌘R | Refresh |
| ⇧⌘S | Swap base and compare |
| ⌥⌘W | Wrap long lines |
| ⌘, | Settings (editor, diff algorithm, line wrapping, auto-refresh) |

The single-letter shortcuts are also in the **Go** menu, and don't fire while you type in a text field.

## Development

```sh
swift run opdiff         # run from source (uses the current directory if it's a repo)
make build               # debug build
make test                # parser, git integration and review tests
make format              # format the code with swift-format (ships with Xcode / the Swift toolchain)
make lint                # check formatting without changing files
make check               # lint + build + test
make icon                # regenerate Resources/AppIcon.icns from scripts/make-icon.swift
make dmg VERSION=1.2.3   # universal app in build/OptimusDiff-1.2.3.dmg, as released
```

CI runs `make check` on every push and pull request. To release, push a version tag (`git tag v1.2.3 && git push origin v1.2.3`): the release workflow builds the DMG and publishes it as a GitHub release.

Code style is defined in `.swift-format` (4-space indent, 120 columns). Run `make format` before committing.

Code layout:

- `Sources/DiffCore`: no UI, unit tested
  - `Git/`: running git, repository info, comparisons
  - `Diff/`: diff models, parser, word-level diffs, search, navigation, copying
  - `Review/`: review/question prompts, running Claude, parsing its output, placing comments on lines
  - `Support/`: small helpers
- `Sources/OptimusDiff`: SwiftUI app (built as the `opdiff` binary)
  - `App/`: app entry point, main window, welcome screen, command-line options
  - `Model/`: `CompareModel`, the app state; each feature folder adds an extension to it
  - `Diff/`: the diff list, rows, file tree, syntax highlighting, selection/copying, more context
  - `Toolbar/`: branch and commit pickers
  - `Find/`, `Navigation/` (keyboard navigation, open in editor), `Review/`, `Questions/`, `AutoRefresh/`, `Settings/`
  - `Shared/`: small reusable views and helpers
- `scripts/`: `.app` and `.dmg` build scripts and the `opdiff` command-line launcher

Syntax highlighting is provided by [HighlighterSwift](https://github.com/smittytone/HighlighterSwift) (MIT), which bundles [highlight.js](https://highlightjs.org) (BSD-3-Clause).

## License

[MIT](LICENSE)
