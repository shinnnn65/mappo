import Foundation

/// Release probe for a local machine. Only report counts and timings.
@main
struct WorkspaceBench {
    static func report(_ label: String, _ values: [Double]) {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return }
        let p95 = Int(ceil(Double(sorted.count) * 0.95)) - 1
        let median = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        print(label, sorted.count, String(format: "median %.2f ms, p95 %.2f ms", median, sorted[p95]))
    }

    @MainActor
    static func main() async throws {
        let started = uptime()
        let available = try await Task.detached { try Workspace.discover(Operation()) }.value
        guard let workspace = available.max(by: { $0.roots.count < $1.roots.count }) else {
            throw ReadError("没有可测的本地工作区")
        }
        print("discovery", available.count, "workspaces,", workspace.roots.count,
              "roots,", Int(uptime() - started), "ms")
        let model = WorkspaceModel()
        let folders = ReadQueue(2)
        var listings: [Double] = []
        var statuses: [Double] = []
        var previews: [Double] = []
        var errors = 0
        var missing = Set<String>()
        for turn in 0..<32 {
            let start = uptime()
            model.open(workspace)
            var remaining = workspace.roots.count
            var listingTime = 0.0
            for root in workspace.roots {
                folders.submit({ try FileEntry(path: root, directory: true).children($0) }) { result in
                    if case .failure = result { errors += 1 }
                    remaining -= 1
                    if remaining == 0 { listingTime = uptime() - start }
                }
            }
            while remaining > 0 || model.elapsed == nil {
                try await Task.sleep(for: .milliseconds(1))
            }
            let repositories = model.repositories
            missing.formUnion(repositories.filter(\.missingWorktree).map(\.root))
            errors += model.states.values.filter { !$0.missingWorktree && ($0.error != nil || $0.partial) }.count
            let changes = repositories.flatMap(\.changes).filter { $0.group != .untracked }
            if turn == 0 {
                print("git roots", repositories.filter { !$0.branch.isEmpty }.count,
                      "changes", model.count, "tracked changes", changes.count)
            }
            if turn >= 2 {
                listings.append(listingTime)
                statuses.append(model.elapsed!)
            }
            if !changes.isEmpty {
                model.show(.change(changes[turn % changes.count]))
                while model.previewMS == nil { try await Task.sleep(for: .milliseconds(1)) }
                if model.previewError != nil { errors += 1 }
                else if turn >= 2 { previews.append(model.previewMS!) }
            }
        }
        model.open(nil)
        report("list roots", listings)
        report("git status", statuses)
        report("tracked diff", previews)
        print("missing registered worktrees", missing.count)
        print("other errors or partial results", errors)
        if errors > 0 { throw ReadError("存在未完成的读取") }
    }
}
