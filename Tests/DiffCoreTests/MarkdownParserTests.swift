import Foundation
import XCTest

@testable import DiffCore

final class MarkdownParserTests: XCTestCase {
    private func blocks(_ source: String) -> [MarkdownBlock] {
        MarkdownParser.parse(source).blocks
    }

    func testEmptyDocument() {
        XCTAssertEqual(blocks(""), [])
    }

    func testHeadingsAndParagraphs() {
        let b = blocks("# Title\n\nSome text\nwrapped.\n\nSetext\n------\n")
        XCTAssertEqual(
            b,
            [
                MarkdownBlock(.heading(level: 1, MarkdownText([.text("Title")])), lines: 1...1),
                MarkdownBlock(
                    .paragraph(MarkdownText([.text("Some text"), .softBreak, .text("wrapped.")])), lines: 3...4),
                MarkdownBlock(.heading(level: 2, MarkdownText([.text("Setext")])), lines: 6...7),
            ])
    }

    func testInlineStyling() throws {
        let b = blocks("A **bold** *it* `code` ~~gone~~ [link](https://x.y) ![alt text](img.png) end  \nnext")
        guard case .paragraph(let text) = b.first?.kind else { return XCTFail("not a paragraph") }
        XCTAssertEqual(
            text.inlines,
            [
                .text("A "), .strong([.text("bold")]), .text(" "), .emphasis([.text("it")]), .text(" "),
                .code("code"), .text(" "), .strikethrough([.text("gone")]), .text(" "),
                .link(destination: "https://x.y", [.text("link")]), .text(" "),
                .image(source: "img.png", alt: "alt text"), .text(" end"), .lineBreak, .text("next"),
            ])
        XCTAssertEqual(text.plainText, "A bold it code gone link alt text end\nnext")
    }

    func testNoSmartPunctuation() {
        let b = blocks("\"quoted\" -- dash")
        XCTAssertEqual(b.first?.kind, .paragraph(MarkdownText([.text("\"quoted\" -- dash")])))
    }

    func testInlineHTMLIsRaw() {
        let b = blocks("Press <kbd>Ctrl</kbd> now")
        guard case .paragraph(let text) = b.first?.kind else { return XCTFail("not a paragraph") }
        XCTAssertEqual(
            text.inlines, [.text("Press "), .raw("<kbd>"), .text("Ctrl"), .raw("</kbd>"), .text(" now")])
    }

    func testNestedAndOrderedLists() {
        let b = blocks("- one\n  - nested\n- two\n\n3. three\n4. four\n")
        XCTAssertEqual(b.count, 2)
        guard case .list(let bullets) = b[0].kind, case .list(let numbers) = b[1].kind else {
            return XCTFail("not lists")
        }
        XCTAssertFalse(bullets.ordered)
        XCTAssertEqual(bullets.items.count, 2)
        XCTAssertEqual(bullets.items[0].blocks.count, 2)
        guard case .list(let nested) = bullets.items[0].blocks[1].kind else { return XCTFail("no nested list") }
        XCTAssertEqual(nested.items.first?.blocks.first?.kind, .paragraph(MarkdownText([.text("nested")])))
        XCTAssertEqual(b[0].lines, 1...3)
        XCTAssertTrue(numbers.ordered)
        XCTAssertEqual(numbers.start, 3)
        XCTAssertEqual(numbers.items.count, 2)
    }

    func testTaskList() {
        let b = blocks("- [ ] todo\n- [x] done\n- plain\n")
        guard case .list(let list) = b.first?.kind else { return XCTFail("not a list") }
        XCTAssertEqual(list.items.map(\.checkbox), [false, true, nil])
        XCTAssertEqual(list.items[0].blocks.first?.kind, .paragraph(MarkdownText([.text("todo")])))
    }

    func testCodeBlocks() {
        let b = blocks("```swift\nlet x = 1\n```\n\n    indented\n")
        XCTAssertEqual(b[0], MarkdownBlock(.codeBlock(language: "swift", code: "let x = 1"), lines: 1...3))
        XCTAssertEqual(b[1].kind, .codeBlock(language: nil, code: "indented"))
    }

    func testTableWithAlignment() {
        let b = blocks("| A | B | C | D |\n|---|:--|:-:|--:|\n| 1 | **2** | 3 | 4 |\n| 5 |\n")
        guard case .table(let table) = b.first?.kind else { return XCTFail("not a table") }
        XCTAssertEqual(table.alignments, [.none, .left, .center, .right])
        XCTAssertEqual(table.header.map(\.plainText), ["A", "B", "C", "D"])
        XCTAssertEqual(table.rows.count, 2)
        XCTAssertEqual(table.rows[0].cells[1].inlines, [.strong([.text("2")])])
        XCTAssertEqual(table.rows[1].cells.count, 4)  // padded to the column count
        XCTAssertEqual(b.first?.lines, 1...4)
    }

    func testBlockQuoteAndThematicBreak() {
        let b = blocks("> # Quote\n> text\n\n---\n")
        XCTAssertEqual(
            b[0].kind,
            .blockQuote([
                MarkdownBlock(.heading(level: 1, MarkdownText([.text("Quote")])), lines: 1...1),
                MarkdownBlock(.paragraph(MarkdownText([.text("text")])), lines: 2...2),
            ]))
        XCTAssertEqual(b[1], MarkdownBlock(.thematicBreak, lines: 4...4))
    }

    func testHTMLBlockIsRaw() {
        let b = blocks("Intro\n\n<div align=\"center\">\n  <img src=\"x.png\">\n</div>\n\nAfter\n")
        XCTAssertEqual(b.count, 3)
        XCTAssertEqual(b[1], MarkdownBlock(.raw("<div align=\"center\">\n  <img src=\"x.png\">\n</div>"), lines: 3...5))
        XCTAssertEqual(b[2].lines, 7...7)
    }

    func testFrontMatterIsRaw() {
        let b = blocks("---\ntitle: Hello\ntags: [a]\n---\n\n# Heading\n")
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b[0], MarkdownBlock(.raw("---\ntitle: Hello\ntags: [a]\n---"), lines: 1...4))
        XCTAssertEqual(b[1], MarkdownBlock(.heading(level: 1, MarkdownText([.text("Heading")])), lines: 6...6))
    }

    func testThematicBreakAtTopWithoutClosingIsNotFrontMatter() {
        let b = blocks("---\n\nText\n")
        XCTAssertEqual(b.map(\.kind), [.thematicBreak, .paragraph(MarkdownText([.text("Text")]))])
    }

    func testWindowsLineEndings() {
        let b = blocks("# A\r\n\r\nText\r\n")
        XCTAssertEqual(
            b.map(\.kind), [.heading(level: 1, MarkdownText([.text("A")])), .paragraph(MarkdownText([.text("Text")]))])
    }
}
