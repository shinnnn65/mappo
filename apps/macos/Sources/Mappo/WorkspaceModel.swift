import AppKit
import SwiftUI

enum BrowserMode: String, CaseIterable {
    case files = "文件"
    case changes = "变更"
}

enum Selection: Equatable {
    case file(String)
    case change(Change)

    var name: String {
        switch self {
        case .file(let path): return (path as NSString).lastPathComponent
        case .change(let change): return (change.path as NSString).lastPathComponent
        }
    }

    var path: String {
        switch self {
        case .file(let path): return path
        case .change(let change): return change.root + "/" + change.path
        }
    }
}

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published private(set) var workspaces: [Workspace] = []
    @Published private(set) var current: Workspace?
    @Published private(set) var discovering = false
    @Published private(set) var discoveryError: String?
    @Published private(set) var states: [String: GitState] = [:]
    @Published private(set) var pending = Set<String>()
    @Published private(set) var elapsed: Double?
    @Published private(set) var treeVersion = 0
    private(set) var changedRoots = Set<String>()
    @Published private(set) var monitoring = false
    @Published var mode: BrowserMode = .files
    @Published private(set) var selection: Selection?
    @Published private(set) var preview: Preview?
    @Published private(set) var previewError: String?
    @Published private(set) var previewMS: Double?
    @Published private(set) var previewVersion = 0

    private let scanner = ReadQueue(1)
    private let statusQueue = ReadQueue(3)
    private let previewQueue = ReadQueue(1)
    private var watcher: FolderWatcher?
    private var watched = Set<String>()
    private var dirty = Set<String>()
    private var debounce: Task<Void, Never>?
    private var burstStart: Double?
    private var start = 0.0
    private var temporary: [Workspace] = []
    private var workspaceVersion = 0
    private var selectionVersion = 0

    var roots: [String] { current?.roots ?? [] }

    var repositories: [GitState] {
        var seen = Set<String>()
        return roots.compactMap { states[$0] }.filter { seen.insert($0.root).inserted }
    }

    var count: Int { repositories.reduce(0) { $0 + $1.changes.count } }

    func discover() {
        guard !discovering else { return }
        discovering = true
        discoveryError = nil
        scanner.submit(Workspace.discover) { [weak self] result in
            guard let self else { return }
            self.discovering = false
            do {
                let results = try result.get()
                self.workspaces = self.temporary + results
                let previous = self.workspaces.first { $0.id == self.current?.id }
                self.open(previous ?? self.workspaces.first)
            } catch {
                self.discoveryError = "扫描失败，可重新扫描或选择本地目录"
            }
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "打开"
        guard panel.runModal() == .OK, let first = panel.urls.first else { return }
        let paths = panel.urls.map { $0.resolvingSymlinksInPath().path }
        if let existing = workspaces.first(where: { $0.roots == paths }) {
            open(existing)
            return
        }
        let added = Workspace(id: UUID().uuidString, name: first.lastPathComponent,
                              roots: paths, sources: ["本次打开"])
        temporary.insert(added, at: 0)
        workspaces.insert(added, at: 0)
        open(added)
    }

    func open(_ workspace: Workspace?) {
        workspaceVersion += 1
        statusQueue.cancel()
        debounce?.cancel()
        dirty.removeAll()
        burstStart = nil
        watcher = nil
        watched.removeAll()
        monitoring = false
        pending.removeAll()
        states.removeAll()
        current = workspace
        show(nil)
        updateWatcher()
        refreshAll()
    }

    func refreshAll() {
        changedRoots = Set(roots)
        treeVersion += 1
        refresh(changedRoots)
    }

    private func updateWatcher() {
        let paths = Set(roots + repositories.flatMap(\.watchPaths))
        guard paths != watched else { return }
        watched = paths
        watcher = paths.isEmpty ? nil : FolderWatcher(paths: Array(paths)) { [weak self] paths in
            self?.invalidate(paths)
        }
        monitoring = watcher != nil
    }

    private func invalidate(_ paths: [String]?) {
        for root in roots {
            let prefixes = [root] + (states[root]?.watchPaths ?? [])
            if paths?.contains(where: { event in
                prefixes.contains { event == $0 || event.hasPrefix($0 + "/") }
            }) ?? true {
                dirty.insert(root)
            }
        }
        guard !dirty.isEmpty else { return }
        let now = uptime()
        let first = burstStart ?? now
        burstStart = first
        debounce?.cancel()
        let delay = max(0, min(200, first + 1000 - now))
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard let self else { return }
            self.burstStart = nil
            self.changedRoots = self.dirty
            self.treeVersion += 1
            self.refresh(self.dirty)
        }
    }

    private func refresh(_ targets: Set<String>) {
        if pending.isEmpty {
            start = uptime()
            elapsed = nil
        }
        dirty.formUnion(pending.intersection(targets))
        let ready = targets.subtracting(pending)
        dirty.subtract(ready)
        pending.formUnion(ready)
        let version = workspaceVersion
        for path in roots where ready.contains(path) {
            statusQueue.submit({ Git.status($0, path: path) }) { [weak self] result in
                guard let self, version == self.workspaceVersion,
                      case .success(let state) = result else { return }
                self.pending.remove(path)
                self.states[path] = state
                if self.dirty.contains(path), self.burstStart == nil {
                    self.refresh([path])
                }
                if self.pending.isEmpty {
                    self.elapsed = uptime() - self.start
                    self.updateWatcher()
                }
                if !self.pending.contains(path), let selected = self.selection,
                   selected.path.hasPrefix(state.root + "/") {
                    if case .change(let change) = selected, !state.changes.contains(change) {
                        self.show(nil)
                    } else {
                        self.show(selected)
                    }
                }
            }
        }
    }

    func show(_ item: Selection?) {
        selectionVersion += 1
        let version = selectionVersion
        previewQueue.cancel()
        selection = item
        previewError = nil
        preview = nil
        previewMS = nil
        guard let item else { return }
        let began = uptime()
        previewQueue.submit({ operation -> Preview in
            switch item {
            case .file(let path):
                let data = try FileEntry(path: path, directory: false).preview()
                return try Preview(data, diff: false)
            case .change(let change):
                return try change.preview(operation)
            }
        }) { [weak self] result in
            guard let self, version == self.selectionVersion else { return }
            self.previewMS = uptime() - began
            switch result {
            case .success(let document): self.preview = document
            case .failure(let error): self.previewError = error.localizedDescription
            }
            self.previewVersion += 1
        }
    }
}
