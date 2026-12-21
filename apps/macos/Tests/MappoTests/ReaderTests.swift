import XCTest
@testable import Mappo

final class ReaderTests: XCTestCase {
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
