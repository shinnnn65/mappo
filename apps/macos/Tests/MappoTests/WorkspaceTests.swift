import XCTest
@testable import Mappo

final class WorkspaceTests: XCTestCase {
    func testDiffLineNumbersAndCounts() throws {
        let patch = """
        diff --git a/demo b/demo
        --- a/demo
        +++ b/demo
        @@ -3,2 +3,3 @@
         context
        -old
        +new
        +++
        @@ -20 +21 @@
        -last
        +end
        """
        let preview = try Preview(Output(data: Data(patch.utf8)), diff: true)
        XCTAssertEqual(preview.inserted, 3)
        XCTAssertEqual(preview.removed, 2)
        XCTAssertEqual(preview.rows.compactMap(\.before), [3, 4, 20])
        XCTAssertEqual(preview.rows.compactMap(\.after), [3, 4, 5, 21])
        XCTAssertEqual(try Preview(Output(), diff: true, added: true).inserted, 0)
    }

    @MainActor
    func testSessionBoundariesAndDrafts() throws {
        let id = UUID().uuidString
        let item = SessionHeader(id: "sample", agent: .codex, nativeID: id, variant: "",
            title: "Sample", roots: ["/example/shop/src"], updated: "", branch: nil)
        XCTAssertTrue(item.matches("/example/shop"))
        XCTAssertFalse(item.matches("/example/sh"))
        XCTAssertEqual(try item.thread?.urls().first?.absoluteString, "codex://threads/" + id)
        XCTAssertThrowsError(try OpenTarget.thread("../invalid").urls())
        let chats = Conversations()
        chats.draft(for: "sample").text = "one"
        chats.reset()
        XCTAssertEqual(chats.draft(for: "second").text, "")
        XCTAssertEqual(chats.draft(for: "sample").text, "one")
    }

    @MainActor
    private func waitForScan(_ model: WorkspaceModel) async throws {
        let deadline = uptime() + 10000
        while model.elapsed == nil || !model.pending.isEmpty {
            if uptime() > deadline { throw ReadError("工作树读取超时") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    func testWorkspaceTreesAndNavigation() async throws {
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent("MappoTests-" + UUID().uuidString)
        try manager.createDirectory(at: temp, withIntermediateDirectories: false)
        defer {
            if temp.deletingLastPathComponent().path == manager.temporaryDirectory.path,
               temp.lastPathComponent.hasPrefix("MappoTests-"),
               (try? temp.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
                try? manager.trashItem(at: temp, resultingItemURL: nil)
            }
        }
        let base = localPath(temp.path)
        let main = base + "/main"
        let linked = base + "/other tree"
        let child = main + "/src"
        try manager.createDirectory(atPath: child, withIntermediateDirectories: true)
        func git(_ args: String...) throws {
            let options = ["-C", main, "-c", "user.name=Sample", "-c", "user.email=test@example.invalid",
                           "-c", "commit.gpgSign=false", "-c", "core.hooksPath=/dev/null"]
            _ = try Operation().runTool("/usr/bin/git", options + args, limit: 8192)
        }
        try git("init", "-b", "topic")
        let file = child + "/a.txt"
        try "base\n".write(toFile: file, atomically: true, encoding: .utf8)
        try git("add", ".")
        try git("commit", "-m", "sample")
        try git("worktree", "add", "--detach", linked)
        try "index\n".write(toFile: file, atomically: true, encoding: .utf8)
        try git("add", ".")
        try "working\n".write(toFile: file, atomically: true, encoding: .utf8)
        try "linked\n".write(toFile: linked + "/src/a.txt", atomically: true, encoding: .utf8)
        let suite = "MappoTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = WorkspaceModel(defaults: defaults)
        let workspace = Workspace(id: "sample", name: "Sample", roots: [main, child], sources: [])
        model.save(workspace)
        defer { model.open(nil) }
        try await waitForScan(model)
        XCTAssertEqual(WorkspaceModel(defaults: defaults).saved, [workspace])
        XCTAssertEqual(model.groups.count, 1)
        XCTAssertEqual(model.groups.first?.members.count, 1)
        XCTAssertEqual(model.groups.first?.others.first?.root, linked)
        XCTAssertTrue(model.states[linked]?.branch.hasPrefix("分离 HEAD") == true)
        XCTAssertEqual(model.changes.map(\.group), [.unstaged, .staged, .unstaged])
        let last = try XCTUnwrap(model.changes.last)
        model.select(last)
        model.switchTo(.files)
        XCTAssertEqual(model.fileRoot, linked)
        XCTAssertEqual(model.selection, .file(linked + "/src/a.txt"))
        model.back()
        XCTAssertEqual(model.selection, .change(last))
        model.related(linked)
        XCTAssertEqual(model.sessionRoot, linked)
        model.back()
        try manager.moveItem(atPath: linked, toPath: base + "/moved")
        model.refreshAll()
        try await waitForScan(model)
        XCTAssertTrue(model.states[linked]?.missingWorktree == true)
        XCTAssertTrue(model.incomplete)
        XCTAssertEqual(model.count, 2)
        XCTAssertEqual(model.selection?.path, file)
        try git("worktree", "prune", "--expire=now")
        model.refreshAll()
        try await waitForScan(model)
        XCTAssertFalse(model.incomplete)
        XCTAssertNil(model.states[linked])
        XCTAssertEqual(model.repositories.count, 1)
    }

    func testOpenTargetWorkspaceFileReuseAndReadableName() throws {
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent("MappoTests-" + UUID().uuidString)
        try manager.createDirectory(at: temp, withIntermediateDirectories: false)
        defer {
            if temp.deletingLastPathComponent().path == manager.temporaryDirectory.path,
               temp.lastPathComponent.hasPrefix("MappoTests-"),
               (try? temp.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
                try? manager.trashItem(at: temp, resultingItemURL: nil)
            }
        }
        let dirA = temp.appendingPathComponent("alpha")
        let dirB = temp.appendingPathComponent("beta")
        try manager.createDirectory(at: dirA, withIntermediateDirectories: true)
        try manager.createDirectory(at: dirB, withIntermediateDirectories: true)
        let roots = [localPath(dirA.path), localPath(dirB.path)]

        let matching = temp.appendingPathComponent("sample.code-workspace")
        let matchingData = try JSONSerialization.data(
            withJSONObject: ["folders": roots.map { ["path": $0] }]
        )
        try matchingData.write(to: matching)
        let reused = try OpenTarget.paths(roots, workspaceFile: matching.path, name: "ignored").urls()
        XCTAssertEqual(reused.first?.path, matching.path)

        let mismatched = temp.appendingPathComponent("stale.code-workspace")
        let mismatchedData = try JSONSerialization.data(
            withJSONObject: ["folders": [["path": roots[0]]]]
        )
        try mismatchedData.write(to: mismatched)
        let generated = try OpenTarget.paths(roots, workspaceFile: mismatched.path, name: "demo/app:one").urls()
        let generatedURL = try XCTUnwrap(generated.first)
        defer { try? manager.trashItem(at: generatedURL.deletingLastPathComponent(), resultingItemURL: nil) }
        XCTAssertEqual(generatedURL.lastPathComponent, "demo-app-one.code-workspace")
        XCTAssertTrue(generatedURL.path.contains("/Mappo/Workspaces/"))
        XCTAssertEqual(generatedURL.deletingLastPathComponent().lastPathComponent.count, 16)
    }

    @MainActor
    func testRemoveMissingWorktreeOnlyRemovesTarget() async throws {
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent("MappoTests-" + UUID().uuidString)
        try manager.createDirectory(at: temp, withIntermediateDirectories: false)
        defer {
            if temp.deletingLastPathComponent().path == manager.temporaryDirectory.path,
               temp.lastPathComponent.hasPrefix("MappoTests-"),
               (try? temp.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false {
                try? manager.trashItem(at: temp, resultingItemURL: nil)
            }
        }
        let base = localPath(temp.path)
        let main = base + "/main"
        let wt1 = base + "/wt-one"
        let wt2 = base + "/wt-two"
        try manager.createDirectory(atPath: main, withIntermediateDirectories: true)
        func git(_ args: String...) throws {
            let options = ["-C", main, "-c", "user.name=Sample", "-c", "user.email=test@example.invalid",
                           "-c", "commit.gpgSign=false", "-c", "core.hooksPath=/dev/null"]
            _ = try Operation().runTool("/usr/bin/git", options + args, limit: 8192)
        }
        try git("init", "-b", "main")
        try "base\n".write(toFile: main + "/a.txt", atomically: true, encoding: .utf8)
        try git("add", ".")
        try git("commit", "-m", "init")
        try git("worktree", "add", "--detach", wt1)
        try git("worktree", "add", "--detach", wt2)

        // Refuse to remove a worktree whose directory still exists.
        XCTAssertThrowsError(try Git.removeMissingWorktree(Operation(), repoRoot: main, missingPath: wt1))

        try manager.moveItem(atPath: wt1, toPath: base + "/moved-one")
        try manager.moveItem(atPath: wt2, toPath: base + "/moved-two")

        let model = WorkspaceModel()
        let workspace = Workspace(id: "sample", name: "Sample", roots: [main], sources: [])
        model.open(workspace)
        defer { model.open(nil) }
        try await waitForScan(model)

        let targetState = try XCTUnwrap(model.states[wt1])
        XCTAssertTrue(targetState.missingWorktree)
        XCTAssertTrue(model.states[wt2]?.missingWorktree == true)

        model.removeMissingWorktree(targetState)
        let deadline = uptime() + 10000
        while model.states[wt1] != nil {
            if uptime() > deadline { throw ReadError("失联工作树移除超时") }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await waitForScan(model)
        XCTAssertNil(model.states[wt1])
        XCTAssertNotNil(model.states[wt2])
        XCTAssertTrue(model.states[wt2]?.missingWorktree == true)
    }
}
