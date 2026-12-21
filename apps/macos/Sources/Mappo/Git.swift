import Foundation

enum ChangeGroup: String, CaseIterable {
    case conflict = "冲突"
    case staged = "已暂存"
    case unstaged = "未暂存"
    case untracked = "未跟踪"
}

struct Change: Hashable {
    let root: String
    let path: String
    let original: String?
    let status: String
    let group: ChangeGroup

    func preview(_ operation: Operation) throws -> Preview {
        if group == .untracked {
            let file = FileEntry(path: root + "/" + path, directory: false)
            return try Preview(file.preview(), diff: true, added: true)
        }
        var args = ["diff", "--no-color", "--no-ext-diff", "--no-textconv",
                    "--ignore-submodules=all", "--find-renames", "--unified=3"]
        if group == .staged { args.append("--cached") }
        if group == .conflict { args.append("--cc") }
        args.append("--")
        if let original { args.append(original) }
        args.append(path)
        let result = try Git.read(operation, root: root, args: args, limit: 192 * 1024)
        guard !result.data.isEmpty else { throw ReadError("当前没有文本差异，请刷新变更") }
        return try Preview(result, diff: true)
    }
}

struct GitState {
    let root: String
    var branch: String
    var changes: [Change] = []
    var partial = false
    var error: String?
    var elapsed: Double = 0
    var watchPaths: [String] = []

    var label: String {
        if let error { return error }
        if partial { return "部分结果" }
        if branch.isEmpty { return "普通目录" }
        return changes.isEmpty ? "干净" : "\(changes.count) 项变更"
    }
}

enum Git {
    static func read(_ operation: Operation, root: String, args: [String], limit: Int) throws -> Output {
        var options = ["--no-pager", "--no-optional-locks", "--literal-pathspecs",
                       "-C", root, "-c", "core.fsmonitor=false"]
        // Match the read-only filter restrictions in core/git_changes.py.
        let keys = try operation.runTool("/usr/bin/git", options + [
            "config", "--null", "--name-only", "--get-regexp",
            #"^filter\..*\.(clean|process|required)$"#
        ], limit: 512 * 1024, allowEmptyMatch: true)
        guard !keys.truncated, let filters = String(data: keys.data, encoding: .utf8) else {
            throw ReadError("无法安全读取 Git 过滤器配置")
        }
        for key in Set(filters.split(separator: "\0")) {
            options += ["-c", String(key) + (key.hasSuffix(".required") ? "=false" : "=")]
        }
        return try operation.runTool("/usr/bin/git", options + args, limit: limit)
    }

    static func parse(_ output: Output, root: String) -> GitState {
        var result = GitState(root: root, branch: "HEAD", partial: output.truncated)
        var entries = output.data.split(separator: 0, omittingEmptySubsequences: false).dropLast().makeIterator()
        while let entry = entries.next() {
            if entry.starts(with: "## ".utf8) {
                let description = String(decoding: entry.dropFirst(3), as: UTF8.self)
                result.branch = description.components(separatedBy: "...").first ?? description
                continue
            }
            guard entry.count >= 4 else { result.partial = true; continue }
            let x = entry.first!
            let y = entry.dropFirst().first!
            let code = String(decoding: entry.prefix(2), as: UTF8.self)
            let renamed = code.contains("R") || code.contains("C")
            let old = renamed ? entries.next().flatMap { String(data: $0, encoding: .utf8) } : nil
            guard let name = String(data: entry.dropFirst(3), encoding: .utf8),
                  !renamed || old != nil else { result.partial = true; continue }
            func add(_ group: ChangeGroup, _ status: String) {
                guard result.changes.count < 500 else { result.partial = true; return }
                result.changes.append(Change(root: root, path: name,
                    original: ["R", "C"].contains(status) ? old : nil, status: status, group: group))
            }
            if code == "??" {
                add(.untracked, "?")
            } else if ["DD", "AU", "UD", "UA", "DU", "AA", "UU"].contains(code) {
                add(.conflict, "U")
            } else {
                if x != 32 { add(.staged, String(UnicodeScalar(x))) }
                if y != 32 { add(.unstaged, String(UnicodeScalar(y))) }
            }
            if result.partial && result.changes.count == 500 { break }
        }
        return result
    }

    static func root(for path: String) throws -> String? {
        var directory: ObjCBool = false
        let manager = FileManager.default
        guard manager.fileExists(atPath: path, isDirectory: &directory), directory.boolValue,
              manager.isReadableFile(atPath: path) else { throw ReadError("目录不可用") }
        var candidate = path
        while candidate != "/" && !candidate.isEmpty {
            if manager.fileExists(atPath: candidate + "/.git") { return candidate }
            candidate = (candidate as NSString).deletingLastPathComponent
        }
        return nil
    }

    static func status(_ operation: Operation, path: String) -> GitState {
        let start = uptime()
        var state: GitState
        do {
            guard let root = try root(for: path) else { return GitState(root: path, branch: "") }
            let output = try read(operation, root: root, args: [
                "status", "--porcelain=v1", "-z", "--branch", "--untracked-files=all",
                "--ignore-submodules=all", "--find-renames"
            ], limit: 512 * 1024)
            state = parse(output, root: root)
            state.watchPaths = [root]
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: root + "/.git", isDirectory: &isDir), !isDir.boolValue {
                let dirs = try operation.runTool("/usr/bin/git", ["-C", root, "rev-parse",
                    "--path-format=absolute", "--git-dir", "--git-common-dir"], limit: 16384)
                let paths = String(decoding: dirs.data, as: UTF8.self).split(separator: "\n")
                state.watchPaths += paths.filter { $0.hasPrefix("/") }.map(String.init)
            }
        } catch {
            state = GitState(root: path, branch: "", error: error.localizedDescription)
        }
        state.elapsed = uptime() - start
        return state
    }
}

func uptime() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }
