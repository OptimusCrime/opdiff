import Foundation
import XCTest

@testable import DiffCore

final class MarkdownPlainTests: XCTestCase {
    private func plain(_ old: String?, _ new: String?) -> MarkdownDocument {
        MarkdownDiff.diff(old: old, new: new).withoutChanges()
    }

    /// Every node unchanged and without word emphasis, at any depth.
    private func assertNoChanges(_ blocks: [MarkdownBlock], file: StaticString = #filePath, line: UInt = #line) {
        for block in blocks {
            XCTAssertEqual(block.change, .unchanged, file: file, line: line)
            switch block.kind {
            case .heading(_, let text), .paragraph(let text):
                XCTAssertTrue(text.emphasis.isEmpty, file: file, line: line)
            case .blockQuote(let children):
                assertNoChanges(children, file: file, line: line)
            case .list(let list):
                for item in list.items {
                    XCTAssertEqual(item.change, .unchanged, file: file, line: line)
                    assertNoChanges(item.blocks, file: file, line: line)
                }
            case .table(let table):
                for row in table.rows {
                    XCTAssertEqual(row.change, .unchanged, file: file, line: line)
                    XCTAssertTrue(row.cells.allSatisfy(\.emphasis.isEmpty), file: file, line: line)
                }
            default: break
            }
        }
    }

    func testModifiedDocumentShowsNewVersion() {
        let old = "# Title\n\nThe old text here.\n\n- a\n- b\n\n| x |\n|---|\n| 1 |\n| 2 |\n\n> quote one\n"
        let new = "# Title\n\nThe new text here.\n\n- a\n- c\n\n| x |\n|---|\n| 1 |\n| 3 |\n\n> quote two\n"
        let document = plain(old, new)
        XCTAssertEqual(document, MarkdownParser.parse(new))
        assertNoChanges(document.blocks)
    }

    func testAddedFileShowsWholeFile() {
        let new = "# A\n\nB\n\n- c\n"
        XCTAssertEqual(plain(nil, new), MarkdownParser.parse(new))
    }

    func testDeletedFileShowsOldVersion() {
        let old = "# A\n\nB\n"
        XCTAssertEqual(plain(old, nil), MarkdownParser.parse(old))
    }

    func testUnchangedDocumentIsUntouched() {
        let source = "# A\n\n1. one\n2. two\n"
        XCTAssertEqual(plain(source, source), MarkdownParser.parse(source))
    }

    func testEntirelyChanged() {
        XCTAssertTrue(MarkdownDiff.diff(old: nil, new: "# New\n\ntext\n").isEntirelyChanged)
        XCTAssertTrue(MarkdownDiff.diff(old: "# Gone\n", new: nil).isEntirelyChanged)
        XCTAssertTrue(MarkdownDiff.diff(old: "Old para.\n\n- a\n", new: "Something else.\n\n- b\n").isEntirelyChanged)
        XCTAssertFalse(MarkdownDiff.diff(old: "# T\n\nold\n", new: "# T\n\nnew\n").isEntirelyChanged)
        XCTAssertFalse(MarkdownDiff.diff(old: "- a\n- b\n", new: "- a\n- c\n").isEntirelyChanged)
        XCTAssertFalse(MarkdownDiff.diff(old: "", new: "").isEntirelyChanged)
    }
}
