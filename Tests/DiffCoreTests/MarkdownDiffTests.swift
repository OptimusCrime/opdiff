import Foundation
import XCTest

@testable import DiffCore

final class MarkdownDiffTests: XCTestCase {
    private func diff(_ old: String?, _ new: String?) -> [MarkdownBlock] {
        MarkdownDiff.diff(old: old, new: new).blocks
    }

    private func paragraph(_ s: String) -> MarkdownBlock.Kind {
        .paragraph(MarkdownText([.text(s)]))
    }

    func testUnchangedDocument() {
        let source = "# Title\n\nText\n\n- a\n- b\n"
        let b = diff(source, source)
        XCTAssertEqual(b, MarkdownParser.parse(source).blocks)
        XCTAssertTrue(b.allSatisfy { $0.change == .unchanged })
    }

    func testRewrappedParagraphIsUnchanged() {
        let b = diff("one two\nthree\n", "one\ntwo three\n")
        XCTAssertEqual(b.map(\.change), [.unchanged])
        XCTAssertEqual(b.first?.lines, 1...2)
    }

    func testAddedFileAndDeletedFile() {
        let added = diff(nil, "# A\n\nB\n")
        XCTAssertEqual(added.map(\.change), [.added, .added])
        let removed = diff("# A\n\nB\n", nil)
        XCTAssertEqual(removed.map(\.change), [.removed, .removed])
        XCTAssertEqual(diff(nil, nil), [])
    }

    func testAddedAndRemovedParagraph() {
        let b = diff("One\n\nTwo\n\nThree\n", "One\n\nThree\n\nFour\n")
        XCTAssertEqual(b.map(\.kind), [paragraph("One"), paragraph("Two"), paragraph("Three"), paragraph("Four")])
        XCTAssertEqual(b.map(\.change), [.unchanged, .removed, .unchanged, .added])
        XCTAssertEqual(b[1].lines, 3...3)  // old file line
        XCTAssertEqual(b[3].lines, 5...5)  // new file line
    }

    func testModifiedParagraphGetsWordEmphasis() {
        let b = diff("Intro\n\nThe quick brown fox.\n", "Intro\n\nThe quick red fox.\n")
        XCTAssertEqual(b.map(\.change), [.unchanged, .removed, .added])
        guard case .paragraph(let old) = b[1].kind, case .paragraph(let new) = b[2].kind else {
            return XCTFail("not paragraphs")
        }
        XCTAssertEqual(old.emphasis, [10..<15])  // "brown"
        XCTAssertEqual(new.emphasis, [10..<13])  // "red"
    }

    func testModifiedHeadingLevelAndText() {
        let b = diff("# Getting started\n", "## Getting started quickly\n")
        XCTAssertEqual(b.map(\.change), [.removed, .added])
        guard case .heading(1, let old) = b[0].kind, case .heading(2, let new) = b[1].kind else {
            return XCTFail("not headings")
        }
        XCTAssertEqual(old.emphasis, [])
        XCTAssertEqual(new.emphasis, [15..<23])  // " quickly"
    }

    func testUnrelatedParagraphHasNoEmphasis() {
        let b = diff("Completely different.\n", "Nothing alike here at all!\n")
        XCTAssertEqual(b.map(\.change), [.removed, .added])
        guard case .paragraph(let new) = b[1].kind else { return XCTFail("not a paragraph") }
        XCTAssertEqual(new.emphasis, [])
    }

    func testInsertedParagraphBeforeModifiedOnePairsBySimilarity() {
        let b = diff("The quick brown fox.\n", "Something new.\n\nThe quick red fox.\n")
        XCTAssertEqual(b.map(\.change), [.added, .removed, .added])
        XCTAssertEqual(b[0].kind, paragraph("Something new."))
        guard case .paragraph(let new) = b[2].kind else { return XCTFail("not a paragraph") }
        XCTAssertEqual(new.emphasis, [10..<13])
    }

    func testListItemAddedInMiddle() {
        let b = diff("- a\n- b\n- c\n", "- a\n- b\n- new\n- c\n")
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b[0].change, .unchanged)
        guard case .list(let list) = b[0].kind else { return XCTFail("not a list") }
        XCTAssertEqual(list.items.map(\.change), [.unchanged, .unchanged, .added, .unchanged])
        XCTAssertEqual(list.items[2].blocks.first?.kind, paragraph("new"))
    }

    func testListItemRemovedAndModified() {
        let b = diff("- keep\n- drop me\n- buy milk\n", "- keep\n- buy oat milk\n")
        guard case .list(let list) = b.first?.kind else { return XCTFail("not a list") }
        XCTAssertEqual(b.first?.change, .unchanged)
        XCTAssertEqual(list.items.map(\.change), [.unchanged, .removed, .removed, .added])
        guard case .paragraph(let new) = list.items[3].blocks.first?.kind else { return XCTFail("no text") }
        XCTAssertEqual(new.plainText, "buy oat milk")
        XCTAssertEqual(new.emphasis, [4..<8])  // "oat "
    }

    func testNestedListChangeKeepsParentItem() {
        let b = diff("- parent\n  - x\n", "- parent\n  - x\n  - y\n")
        guard case .list(let list) = b.first?.kind else { return XCTFail("not a list") }
        XCTAssertEqual(list.items.map(\.change), [.unchanged])
        guard case .list(let nested) = list.items[0].blocks[1].kind else { return XCTFail("no nested list") }
        XCTAssertEqual(nested.items.map(\.change), [.unchanged, .added])
    }

    func testTaskToggledIsRemovedAndAdded() {
        let b = diff("- [ ] ship it\n", "- [x] ship it\n")
        guard case .list(let list) = b.first?.kind else { return XCTFail("not a list") }
        XCTAssertEqual(list.items.map(\.change), [.removed, .added])
        XCTAssertEqual(list.items.map(\.checkbox), [false, true])
    }

    func testOrderedAndBulletListsAreNotMerged() {
        let b = diff("- a\n", "1. a\n")
        XCTAssertEqual(b.map(\.change), [.removed, .added])
    }

    func testTableRowChanged() {
        let old = "| Name | Size |\n|---|--:|\n| foo | 10 |\n| bar | 20 |\n"
        let new = "| Name | Size |\n|---|--:|\n| foo | 10 |\n| bar | 25 |\n| baz | 30 |\n"
        let b = diff(old, new)
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b[0].change, .unchanged)
        guard case .table(let table) = b[0].kind else { return XCTFail("not a table") }
        XCTAssertEqual(table.rows.map(\.change), [.unchanged, .removed, .added, .added])
        XCTAssertEqual(table.rows[1].cells.map(\.emphasis), [[], [0..<2]])
        XCTAssertEqual(table.rows[2].cells.map(\.plainText), ["bar", "25"])
        XCTAssertEqual(table.rows[2].cells.map(\.emphasis), [[], [0..<2]])
    }

    func testTableHeaderChangeReplacesTable() {
        let b = diff("| A | B |\n|---|---|\n| 1 | 2 |\n", "| A | C |\n|---|---|\n| 1 | 2 |\n")
        XCTAssertEqual(b.map(\.change), [.removed, .added])
    }

    func testBlockQuoteChangeIsDiffedInside() {
        let b = diff("> Keep this.\n>\n> Old words here.\n", "> Keep this.\n>\n> New words here.\n")
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b[0].change, .unchanged)
        guard case .blockQuote(let inner) = b[0].kind else { return XCTFail("not a quote") }
        XCTAssertEqual(inner.map(\.change), [.unchanged, .removed, .added])
    }

    func testCodeBlockChangeIsRemovedAndAdded() {
        let b = diff("```\na\n```\n", "```\nb\n```\n")
        XCTAssertEqual(b.map(\.kind), [.codeBlock(language: nil, code: "a"), .codeBlock(language: nil, code: "b")])
        XCTAssertEqual(b.map(\.change), [.removed, .added])
    }

    func testStyleOnlyChangeIsAChange() {
        let b = diff("Make it bold.\n", "Make it **bold**.\n")
        XCTAssertEqual(b.map(\.change), [.removed, .added])
    }

    func testRemovedBlocksComeBeforeAddedInRun() {
        let b = diff("# A\n\n```\nx\n```\n\nEnd\n", "> quote\n\n---\n\nEnd\n")
        XCTAssertEqual(b.map(\.change), [.removed, .removed, .added, .added, .unchanged])
    }

    func testFrontMatterChange() {
        let b = diff("---\ntitle: A\n---\n\nText\n", "---\ntitle: B\n---\n\nText\n")
        XCTAssertEqual(b.map(\.change), [.removed, .added, .unchanged])
        XCTAssertEqual(b[1].kind, .raw("---\ntitle: B\n---"))
    }

    func testAlignmentOfLargeInputsFallsBack() {
        let a = (0..<3000).map { "k\($0)" }
        var b = a
        b.insert("new", at: 1500)
        let steps = MarkdownDiff.align(a, b)
        XCTAssertTrue(steps.contains(.changed(1500..<1500, 1500..<1501)))
    }

    func testNewSideReadsLikeTheNewDocument() {
        let old = "# A\n\nOne two three.\n\n```\ncode\n```\n\nFour five.\n\n## B\n\nSix.\n"
        let new = "# A!\n\nOne 2 three.\n\nInserted.\n\n## B\n\nSix.\n\nSeven.\n"
        let shown = diff(old, new).filter { $0.change != .removed }.map { block -> MarkdownBlock.Kind in
            switch block.kind {
            case .paragraph(let t): return .paragraph(MarkdownText(t.inlines))
            case .heading(let l, let t): return .heading(level: l, MarkdownText(t.inlines))
            default: return block.kind
            }
        }
        XCTAssertEqual(shown, MarkdownParser.parse(new).blocks.map(\.kind))
    }
}
