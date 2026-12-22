import Foundation
import Darwin

struct ReadError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Output {
    var data = Data()
    var truncated = false
}

/// Blocking reads live only on bounded queues. Each operation owns at most one child.
final class ReadQueue {
    private let queue = OperationQueue()

    init(_ width: Int) {
        queue.maxConcurrentOperationCount = width
        queue.qualityOfService = .userInitiated
    }

    func cancel() { queue.cancelAllOperations() }

    @discardableResult
    func submit<T>(_ work: @escaping (Operation) throws -> T,
                   done: @escaping @MainActor (Result<T, Error>) -> Void) -> Operation {
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation] in
            guard let operation, !operation.isCancelled else { return }
            let result = Result { try work(operation) }
            DispatchQueue.main.async {
                if !operation.isCancelled { done(result) }
            }
        }
        queue.addOperation(operation)
        return operation
    }
}

extension Operation {
    func runTool(_ path: String, _ arguments: [String], limit: Int,
                 timeout: TimeInterval = 5, allowEmptyMatch: Bool = false) throws -> Output {
        guard !isCancelled else { throw CancellationError() }
        let child = Process()
        child.executableURL = URL(fileURLWithPath: path)
        child.arguments = arguments
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_ALLOW_PROTOCOL"] = ""
        environment["GIT_NO_LAZY_FETCH"] = "1"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["LC_ALL"] = "C"
        child.environment = environment
        let pipe = Pipe()
        child.standardOutput = pipe
        child.standardError = FileHandle.nullDevice
        child.standardInput = FileHandle.nullDevice
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        try child.run()
        defer {
            // Normal EOF already checked terminationStatus. Only wait for a forced stop.
            if child.isRunning {
                kill(child.processIdentifier, SIGKILL)
                child.waitUntilExit()
            }
        }
        var output = Output()
        var buffer = [UInt8](repeating: 0, count: 32768)
        var descriptor = pollfd(fd: pipe.fileHandleForReading.fileDescriptor,
                                events: Int16(POLLIN), revents: 0)
        while !isCancelled {
            if ProcessInfo.processInfo.systemUptime > deadline {
                throw ReadError("读取超时，请重试")
            }
            let ready = poll(&descriptor, 1, 40)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw ReadError("无法读取进程输出") }
            let count = read(descriptor.fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw ReadError("无法读取进程输出") }
            if count == 0 {
                if child.isRunning {
                    usleep(500)
                    continue
                }
                if child.terminationStatus == 0 ||
                    (allowEmptyMatch && child.terminationStatus == 1 && output.data.isEmpty) {
                    return output
                }
                throw ReadError("读取失败，请检查目录权限和本机开发工具")
            }
            let remaining = limit - output.data.count
            output.data.append(buffer, count: min(count, remaining))
            if count > remaining {
                output.truncated = true
                return output
            }
        }
        throw CancellationError()
    }
}

// Foundation may shorten /private/var when resolving a URL, then expand it
// again when enumerating children. Keep one spelling for Git and O_NOFOLLOW_ANY.
func localPath(_ path: String) -> String {
    for alias in ["/var", "/tmp", "/etc"] where path == alias || path.hasPrefix(alias + "/") {
        return "/private" + path
    }
    return path
}

struct Workspace: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var roots: [String]
    let sources: [String]
    var workspaceFile: String? = nil

    static func helper<T: Decodable>(_ operation: Operation, _ args: [String]) throws -> T {
        let script = Bundle.main.url(forResource: "discover", withExtension: "py")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("discover.py")
        let output = try operation.runTool("/usr/bin/python3", ["-IB", script.path] + args,
                                           limit: 8 * 1024 * 1024, timeout: 45)
        guard !output.truncated else { throw ReadError("数据超过读取上限") }
        return try JSONDecoder().decode(T.self, from: output.data)
    }

    static func discover(_ operation: Operation) throws -> [Workspace] {
        let items: [Workspace] = try helper(operation, [])
        return items.map { item in
            var workspace = item
            workspace.roots = item.roots.map(localPath)
            return workspace
        }
    }
}

struct FileEntry {
    let path: String
    let directory: Bool
    var name: String { (path as NSString).lastPathComponent }

    func children(_ operation: Operation) throws -> [FileEntry] {
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
        var items: [FileEntry] = []
        for url in urls {
            if operation.isCancelled { throw CancellationError() }
            if [".git", ".DS_Store"].contains(url.lastPathComponent) { continue }
            let values = try? url.resourceValues(forKeys: keys)
            let folder = values?.isDirectory == true && values?.isSymbolicLink != true
            items.append(FileEntry(path: url.path, directory: folder))
        }
        return items.sorted {
            if $0.directory != $1.directory { return $0.directory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func preview() throws -> Output {
        let fd = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw ReadError("无法打开此文件或路径包含符号链接") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw ReadError("仅预览普通文件")
        }
        let limit = 192 * 1024
        var bytes = [UInt8](repeating: 0, count: limit + 1)
        let count = read(fd, &bytes, bytes.count)
        guard count >= 0 else { throw ReadError("文件读取失败") }
        return Output(data: Data(bytes.prefix(min(count, limit))), truncated: count > limit)
    }
}

struct Preview {
    let lines: [String]
    let truncated: Bool
    let diff: Bool
    let rows: [PatchRow]
    var markdown: MarkdownDocument?
    let inserted: Int
    let removed: Int

    init(_ output: Output, diff: Bool, added: Bool = false) throws {
        guard !output.data.contains(0) else { throw ReadError("二进制文件无法预览") }
        let text: String
        if let decoded = String(data: output.data, encoding: .utf8) {
            text = decoded
        } else if output.truncated {
            text = String(decoding: output.data, as: UTF8.self)
        } else {
            throw ReadError("暂时仅支持 UTF-8 文本")
        }
        self.diff = diff
        var clipped = output.truncated
        let rows = text.split(maxSplits: 4001, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let visible = text.isEmpty || (rows.last?.isEmpty == true && text.last?.isNewline == true) ? rows.dropLast() : rows[...]
        if visible.count > 4000 { clipped = true }
        // Use the visible hunk header for ordinary single-file patches.
        // Preserve mode changes, renames and binary or combined patches.
        var content = visible.prefix(4000)
        if diff && !added, let hunk = content.firstIndex(where: { $0.hasPrefix("@@ ") }),
           content[..<hunk].allSatisfy({ line in
               ["diff --git ", "index ", "--- ", "+++ "].contains { line.hasPrefix($0) }
           }) {
            content = content[hunk...]
        }
        lines = content.map { row in
            let prefix = added ? "+" : ""
            if row.utf8.count > 4096 {
                clipped = true
                return prefix + String(row.prefix(1024)) + "…"
            }
            return prefix + row
        }
        self.rows = PatchRow.map(lines, diff: diff, added: added)
        inserted = self.rows.filter { $0.kind == .addition }.count
        removed = self.rows.filter { $0.kind == .deletion }.count
        truncated = clipped
    }
}

struct PatchRow {
    enum Kind { case context, addition, deletion, header }
    var before: Int?
    var after: Int?
    var kind: Kind = .context

    static func map(_ lines: [String], diff: Bool, added: Bool) -> [PatchRow] {
        var old = 0, new = 1
        var inHunk = added
        return lines.enumerated().map { index, line in
            guard diff else { return PatchRow(after: index + 1) }
            if line.hasPrefix("@@ ") {
                let parts = line.split(separator: " ")
                func number(_ part: Substring) -> Int? {
                    Int(part.dropFirst().prefix(while: \.isNumber))
                }
                if parts.count > 2, let left = number(parts[1]), let right = number(parts[2]) {
                    old = left
                    new = right
                    inHunk = true
                }
                return PatchRow(kind: .header)
            }
            guard inHunk else { return PatchRow(kind: .header) }
            switch line.first {
            case "+":
                defer { new += 1 }
                return PatchRow(after: new, kind: .addition)
            case "-":
                defer { old += 1 }
                return PatchRow(before: old, kind: .deletion)
            case " ":
                defer { old += 1; new += 1 }
                return PatchRow(before: old, after: new)
            default: return PatchRow(kind: .header)
            }
        }
    }
}
