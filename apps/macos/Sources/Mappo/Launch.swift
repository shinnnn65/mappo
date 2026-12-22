import CryptoKit
import SwiftUI

func copyText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

enum Agent: String, CaseIterable, Codable {
    case cursor, codex, antigravity

    var name: String { rawValue.capitalized }

    var bundleID: String {
        switch self {
        case .cursor: return "com.todesktop.230313mzl4w4u92"
        case .codex: return "com.openai.codex"
        case .antigravity: return "com.google.antigravity"
        }
    }

    func application(editor: Bool) -> URL? {
        let id = editor && self == .antigravity ? "com.google.antigravity-ide" : bundleID
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }

    var editorName: String { self == .antigravity ? "Antigravity IDE" : name }

    static func makeIcon(for agent: Agent, size: CGFloat = 18) -> NSImage? {
        guard let app = agent.application(editor: false) ?? agent.application(editor: true) else { return nil }
        let source = NSWorkspace.shared.icon(forFile: app.path)
        guard let sized = source.copy() as? NSImage else { return source }
        // Lock the point size so AppKit Menu/PopUp labels match SwiftUI Button sizing.
        sized.size = NSSize(width: size, height: size)
        return sized
    }

    static let icons: [Agent: NSImage] = {
        var result: [Agent: NSImage] = [:]
        for agent in Agent.allCases {
            if let image = makeIcon(for: agent, size: 18) {
                result[agent] = image
            }
        }
        return result
    }()

    @ViewBuilder var icon: some View {
        if let image = Self.icons[self] {
            Image(nsImage: image)
                .interpolation(.high)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed")
                .frame(width: 18, height: 18)
        }
    }
}

enum OpenTarget {
    case paths([String], workspaceFile: String? = nil, name: String? = nil)
    case thread(String)
    case application

    private static func sanitizedWorkspaceName(_ raw: String?) -> String {
        let base = (raw ?? "")
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let clipped = String(base.prefix(80))
        return clipped.isEmpty ? "workspace" : clipped
    }

    private static func matchingWorkspaceFile(_ candidate: String?, for normalizedPaths: [String]) -> URL? {
        guard let candidate, candidate.hasSuffix(".code-workspace") else { return nil }
        let url = URL(fileURLWithPath: candidate)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir),
              !isDir.boolValue,
              let attrs = try? FileManager.default.attributesOfItem(atPath: candidate),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let folders = json["folders"] as? [[String: Any]] else {
            return nil
        }
        let parent = url.deletingLastPathComponent()
        var resolved: [String] = []
        for folder in folders {
            if let uriString = folder["uri"] as? String {
                if let uri = URL(string: uriString), uri.isFileURL {
                    resolved.append(localPath(uri.resolvingSymlinksInPath().path))
                } else {
                    return nil
                }
            } else if let relPath = folder["path"] as? String {
                let target = relPath.hasPrefix("/")
                    ? URL(fileURLWithPath: relPath)
                    : parent.appendingPathComponent(relPath)
                resolved.append(localPath(target.resolvingSymlinksInPath().path))
            } else {
                return nil
            }
        }
        return resolved == normalizedPaths ? url : nil
    }

    func urls() throws -> [URL] {
        switch self {
        case .application: return []
        case .thread(let id):
            guard UUID(uuidString: id) != nil,
                  let url = URL(string: "codex://threads/" + id) else { throw ReadError("会话标识不可用") }
            return [url]
        case .paths(let paths, let workspaceFile, let name):
            guard !paths.isEmpty else { throw ReadError("没有可打开的路径") }
            for path in paths where !FileManager.default.fileExists(atPath: path) {
                throw ReadError("路径已失联\n" + path)
            }
            if paths.count == 1 { return [URL(fileURLWithPath: paths[0])] }
            let normalized = paths.map { localPath(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) }
            if let existing = Self.matchingWorkspaceFile(workspaceFile, for: normalized) {
                return [existing]
            }
            let config = ["folders": paths.map { ["path": $0] }]
            let data = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])
            let support = try FileManager.default.url(for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            let folder = support.appendingPathComponent("Mappo/Workspaces/\(digest.prefix(16))", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Reuse an identical file. Preserve edits made by an external editor.
            let baseName = Self.sanitizedWorkspaceName(name)
            for suffix in 0..<100 {
                let stem = suffix == 0 ? baseName : "\(baseName)-\(suffix)"
                let file = folder.appendingPathComponent(stem + ".code-workspace")
                if let attributes = try? FileManager.default.attributesOfItem(atPath: file.path) {
                    if attributes[.type] as? FileAttributeType == .typeRegular,
                       attributes[.size] as? Int == data.count, (try? Data(contentsOf: file)) == data {
                        return [file]
                    }
                    continue
                }
                try data.write(to: file, options: .withoutOverwriting)
                return [file]
            }
            throw ReadError("无法创建工作区文件")
        }
    }
}

extension WorkspaceModel {
    func launch(_ agent: Agent, target: OpenTarget) {
        let editor: Bool
        if case .paths = target { editor = true } else { editor = false }
        guard let app = agent.application(editor: editor) else {
            launchError = "未找到 " + (editor ? agent.editorName : agent.name)
            return
        }
        Task {
            do {
                let urls = try await Task.detached { try target.urls() }.value
                let config = NSWorkspace.OpenConfiguration()
                if urls.isEmpty {
                    _ = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
                } else {
                    _ = try await NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: config)
                }
            } catch { launchError = error.localizedDescription }
        }
    }
}

struct LaunchMenu: View {
    @ObservedObject var model: WorkspaceModel
    let roots: [String]
    enum Scope: String { case workspace = "打开工作区", directory = "打开目录", file = "打开文件" }
    var scope: Scope = .workspace
    var workspaceFile: String? = nil
    var workspaceName: String? = nil
    var compact = false
    var showApps = true

    var body: some View {
        Menu {
            if scope == .workspace { Text("工作区 · \(roots.count) 个目录") }
            if roots.count == 1 { Text(roots[0]) }
            if showApps {
                ForEach(Agent.allCases, id: \.self) { agent in
                    if agent == .codex && roots.count > 1 {
                        Menu {
                            ForEach(roots, id: \.self) { path in
                                Button(path) { model.launch(agent, target: .paths([path])) }
                            }
                        } label: {
                            Label { Text("Codex · 选择目录") } icon: { agent.icon }
                        }
                    } else if scope != .file || agent != .codex {
                        Button {
                            let target: OpenTarget = scope == .workspace
                                ? .paths(roots, workspaceFile: workspaceFile, name: workspaceName)
                                : .paths(roots)
                            model.launch(agent, target: target)
                        } label: {
                            Label { Text(agent.editorName) } icon: { agent.icon }
                        }
                    }
                }
                Divider()
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(roots.map { URL(fileURLWithPath: $0) })
            } label: {
                Label("在访达中显示", systemImage: "folder")
            }
            Button {
                copyText(roots.joined(separator: "\n"))
            } label: {
                Label("复制路径", systemImage: "doc.on.doc")
            }
            if scope == .workspace, let current = model.current, !showApps {
                Divider()
                Button {
                    model.editing = current
                } label: {
                    Label(model.saved.contains(current) ? "编辑工作区…" : "保存为工作区…", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            if !showApps {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
                    .accessibilityLabel("更多工作区操作")
            } else if scope == .workspace && !compact {
                Label(scope.rawValue, systemImage: "arrow.up.right.square")
            } else {
                Image(systemName: "arrow.up.right.square").accessibilityLabel(scope.rawValue)
            }
        }
        .menuIndicator(showApps ? .automatic : .hidden)
        .fixedSize()
        .help(!showApps ? "更多工作区操作" : scope.rawValue)
    }
}
