import XCTest
@testable import Mappo

final class ReaderTests: XCTestCase {
    func testMarkdownBlocksAndInlineStyles() throws {
        let document = MarkdownDocument("""
        ## 进度

        > 1. 保留**加粗**文字
        > 2. 下一步

        ```swift
        let sample = "**literal**"
        ```
        """)
        XCTAssertEqual(document.blocks.first?.heading, 2)
        let quoted = document.blocks.filter(\.quoted)
        XCTAssertEqual(quoted.compactMap(\.marker), ["1.", "2."])
        let first = try XCTUnwrap(quoted.first)
        XCTAssertEqual(String(first.text.characters), "保留加粗文字")
        XCTAssertTrue(first.text.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        let code = try XCTUnwrap(document.blocks.last)
        XCTAssertTrue(code.code)
        XCTAssertTrue(String(code.text.characters).contains("**literal**"))
        XCTAssertTrue(Selection.file("/demo/README.MD").isMarkdown)
        XCTAssertFalse(Selection.file("/demo/main.swift").isMarkdown)
    }

    func testMarkdownTablesWithMissingCells() throws {
        let document = MarkdownDocument("""
        | A | B |
        |---|---|
        |   | 2 |

        | C | D |
        |---|---|
        | 3 | 4 |
        """)
        XCTAssertEqual(document.blocks.count, 2)
        let row = try XCTUnwrap(document.blocks.first?.table.last)
        XCTAssertEqual(row.map { String($0.characters) }, ["", "2"])
    }

    func testGroupedStatusAndRename() {
        let input = "## topic...origin/topic [ahead 1]\0RM new name\0old name\0UU merge\0?? 新增\n行\0"
        let state = Git.parse(Output(data: Data(input.utf8)), root: "/sample")
        XCTAssertEqual(state.branch, "topic")
        XCTAssertEqual(state.changes.map(\.group), [.staged, .unstaged, .conflict, .untracked])
        XCTAssertEqual(state.changes.first?.original, "old name")
        XCTAssertNil(state.changes[1].original)
        XCTAssertEqual(state.changes.last?.path, "新增\n行")
        XCTAssertFalse(state.partial)
    }

    func testLimitsAndBinaryPreview() throws {
        let partial = Output(data: Data(" M a\0R  b\0incompl".utf8), truncated: true)
        let state = Git.parse(partial, root: "/sample")
        XCTAssertTrue(state.partial)
        XCTAssertEqual(state.changes.map(\.path), ["a"])
        let many = String(repeating: "MM item\0", count: 300)
        let limited = Git.parse(Output(data: Data(many.utf8)), root: "/sample")
        XCTAssertEqual(limited.changes.count, 500)
        XCTAssertTrue(limited.partial)
        XCTAssertThrowsError(try Preview(Output(data: Data([0, 1])), diff: false))
        let long = Output(data: Data(repeating: 65, count: 5000))
        let preview = try Preview(long, diff: false)
        XCTAssertTrue(preview.truncated)
        let windows = try Preview(Output(data: Data("a\r\n\r\nb".utf8)), diff: false)
        XCTAssertEqual(windows.lines, ["a", "", "b"])
    }
}
