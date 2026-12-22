import AppKit
import SwiftUI

enum SettingsGroup: String, CaseIterable {
    case app = "应用"
    case data = "数据与隐私"
    case other = "其他"
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case appearance
    case shortcuts
    case workspaces
    case storage
    case about

    var id: String { rawValue }

    var group: SettingsGroup {
        switch self {
        case .general, .appearance, .shortcuts: return .app
        case .workspaces, .storage: return .data
        case .about: return .other
        }
    }

    var title: String {
        switch self {
        case .general: return "常规"
        case .appearance: return "外观"
        case .shortcuts: return "键盘快捷键"
        case .workspaces: return "工作区"
        case .storage: return "隐私与存储"
        case .about: return "关于"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "设置默认应用、启动方式与文件监听偏好"
        case .appearance: return "调整窗口主题与会话阅读字号"
        case .shortcuts: return "浏览应用内可用的键盘快捷操作"
        case .workspaces: return "管理已保存的工作区与本地目录扫描"
        case .storage: return "查看本地数据边界与配置存储位置"
        case .about: return "查看 Mappo 版本与架构说明"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "sun.max"
        case .shortcuts: return "keyboard"
        case .workspaces: return "folder"
        case .storage: return "lock.shield"
        case .about: return "info.circle"
        }
    }

    var keywords: [String] {
        switch self {
        case .general:
            return ["常规", "默认", "打开", "应用", "启动", "恢复", "工作区", "视图", "监听", "刷新", "agent", "cursor", "codex", "antigravity"]
        case .appearance:
            return ["外观", "主题", "深色", "浅色", "跟随系统", "字号", "字体", "对话", "阅读", "appearance", "theme"]
        case .shortcuts:
            return ["键盘", "快捷键", "搜索", "后退", "前进", "刷新", "设置", "shortcut"]
        case .workspaces:
            return ["工作区", "目录", "已保存", "扫描", "导入", "编辑", "移除", "workspace"]
        case .storage:
            return ["隐私", "存储", "数据", "缓存", "只读", "本地", "配置", "重置", "清除", "privacy"]
        case .about:
            return ["关于", "版本", "mappo", "说明", "about"]
        }
    }

    func matches(_ query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return keywords.contains { $0.localizedCaseInsensitiveContains(trimmed) }
            || title.localizedCaseInsensitiveContains(trimmed)
            || subtitle.localizedCaseInsensitiveContains(trimmed)
    }
}

enum PrefKey {
    static let appearance = "appearance"
    static let defaultAgent = "defaultAgent"
    static let defaultBrowserMode = "defaultBrowserMode"
    static let restoreLastWorkspace = "restoreLastWorkspace"
    static let watchChanges = "watchChanges"
    static let chatFontSize = "chatFontSize"
    static let lastWorkspace = "lastWorkspace"
}

enum BrowserMode: String, CaseIterable {
    case changes = "变更"
    case sessions = "会话"
    case overview = "概览"
    case files = "文件"
}

enum Selection: Hashable {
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

struct Repository: Identifiable {
    let id: String
    var members: [GitState]
    var others: [GitState]
    var trees: [GitState] { members + others }
    var count: Int { trees.reduce(0) { $0 + $1.changes.count } }
    var incomplete: Bool { trees.contains { $0.error != nil || $0.partial } }
}

struct Location: Equatable {
    var mode: BrowserMode = .changes
    var fileRoot = ""
    var item: Selection?
    var sessionRoot: String?
}

final class ScrollPositions {
    var offsets: [Selection: CGPoint] = [:]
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
    @Published private(set) var mode: BrowserMode = .changes
    @Published private(set) var fileRoot = ""
    @Published private(set) var sessionRoot: String?
    @Published private(set) var groups: [Repository] = []
    @Published private(set) var changes: [Change] = []
    var incomplete: Bool { states.values.contains { $0.error != nil || $0.partial } }
    @Published private(set) var previous: [Location] = []
    @Published private(set) var next: [Location] = []
    @Published var collapsed = Set<String>()
    @Published var launchError: String?
    @Published var editing: Workspace?
    @Published var showingSettings = false
    @Published var settingsSection: SettingsSection = .general
    let scrollPositions = ScrollPositions()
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
    private var detected: [Workspace] = []
    private var linked: [String: String] = [:]
    private var positions: [String: Location] = [:]
    private var lastChange: Change?
    private let defaults: UserDefaults?
    @Published private(set) var saved: [Workspace] = []

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: "workspaces"),
           let items = try? JSONDecoder().decode([Workspace].self, from: data) {
            saved = items.filter { !$0.roots.isEmpty && $0.roots.allSatisfy { $0.hasPrefix("/") } }
            workspaces = saved
        }
    }
    private var workspaceVersion = 0
    private var selectionVersion = 0

    var roots: [String] { current?.roots ?? [] }

    var repositories: [GitState] { groups.flatMap(\.trees) }
    var count: Int { changes.count }
    var allPaths: [String] { roots + linked.keys.sorted() }
    var sessionPaths: [String] {
        Array(Set(roots + repositories.filter { $0.error == nil }.map(\.root))).sorted()
    }
    var location: Location {
        Location(mode: mode, fileRoot: fileRoot, item: selection, sessionRoot: sessionRoot)
    }

    func tree(at path: String) -> GitState? {
        if let state = states[path] { return state }
        return repositories.filter { path == $0.root || path.hasPrefix($0.root + "/") }
            .max { $0.root.count < $1.root.count }
    }

    func repository(for state: GitState) -> Repository? {
        groups.first { $0.id == state.commonDir }
    }

    func isLinked(_ root: String) -> Bool { linked[root] != nil }

    var savedCount: Int { saved.count }
    var detectedCount: Int { detected.count }
    var defaultAgent: Agent {
        defaults?.string(forKey: PrefKey.defaultAgent).flatMap(Agent.init(rawValue:)) ?? .cursor
    }
    private var defaultBrowserMode: BrowserMode {
        defaults?.string(forKey: PrefKey.defaultBrowserMode).flatMap(BrowserMode.init(rawValue:)) ?? .changes
    }
    private var restoreLastWorkspace: Bool {
        defaults?.object(forKey: PrefKey.restoreLastWorkspace) as? Bool ?? true
    }
    private var watchChanges: Bool {
        defaults?.object(forKey: PrefKey.watchChanges) as? Bool ?? true
    }

    func openSettings(_ section: SettingsSection? = nil) {
        if let section { settingsSection = section }
        showingSettings = true
    }

    func closeSettings() {
        showingSettings = false
    }

    func setWatchChanges(_ enabled: Bool) {
        defaults?.set(enabled, forKey: PrefKey.watchChanges)
        updateWatcher()
    }

    func removeSaved(_ id: String) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        let removed = saved.remove(at: index)
        defaults?.set(try? JSONEncoder().encode(saved), forKey: "workspaces")
        workspaces = saved + detected
        if current?.id == removed.id {
            open(workspaces.first)
        }
    }

    func clearLastWorkspace() {
        defaults?.removeObject(forKey: PrefKey.lastWorkspace)
    }

    func resetPreferences() {
        for key in [PrefKey.appearance, PrefKey.defaultAgent, PrefKey.defaultBrowserMode,
                    PrefKey.restoreLastWorkspace, PrefKey.watchChanges, PrefKey.chatFontSize] {
            defaults?.removeObject(forKey: key)
        }
        updateWatcher()
    }

    func discover() {
        guard !discovering else { return }
        discovering = true
        discoveryError = nil
        scanner.submit(Workspace.discover) { [weak self] result in
            guard let self else { return }
            self.discovering = false
            do {
                let results = try result.get()
                self.detected = results
                self.workspaces = self.saved + results
                let last = self.restoreLastWorkspace ? self.defaults?.string(forKey: PrefKey.lastWorkspace) : nil
                let id = self.current?.id ?? last
                let target = self.workspaces.first { $0.id == id } ?? self.workspaces.first
                self.open(target)
            } catch {
                self.discoveryError = "扫描失败，可重新扫描或选择本地目录"
                if self.current == nil { self.open(self.saved.first) }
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
        let paths = panel.urls.map { localPath($0.resolvingSymlinksInPath().path) }
        if let existing = workspaces.first(where: { $0.roots == paths }) {
            open(existing)
            return
        }
        editing = Workspace(id: UUID().uuidString, name: first.lastPathComponent,
                            roots: NSOrderedSet(array: paths).array as? [String] ?? paths, sources: ["已保存"])
    }

    func save(_ item: Workspace) {
        var workspace = item
        var seen = Set<String>()
        workspace.roots = item.roots.map(localPath).filter { seen.insert($0).inserted }
        guard !workspace.roots.isEmpty else { return }
        saved.removeAll { $0.id == workspace.id }
        saved.insert(workspace, at: 0)
        defaults?.set(try? JSONEncoder().encode(saved), forKey: "workspaces")
        workspaces = saved + detected
        editing = nil
        open(workspace)
    }

    func open(_ workspace: Workspace?) {
        if let current { positions[current.id] = location }
        let restored = workspace.flatMap { positions[$0.id] }
        previous = []
        next = []
        collapsed = []
        groups = []
        changes = []
        linked = [:]
        lastChange = nil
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
        if let workspace { defaults?.set(workspace.id, forKey: PrefKey.lastWorkspace) }
        mode = restored?.mode ?? defaultBrowserMode
        fileRoot = roots.first ?? ""
        sessionRoot = nil
        show(nil)
        initialScan = true
        restoreAfterScan = restored
        updateWatcher()
        refreshAll()
    }

    func refreshAll() {
        changedRoots = Set(allPaths)
        treeVersion += 1
        refresh(changedRoots)
    }

    private func updateWatcher() {
        guard watchChanges else {
            watcher = nil
            watched.removeAll()
            monitoring = false
            return
        }
        let paths = Set(roots + repositories.flatMap(\.watchPaths))
        guard paths != watched else { return }
        watched = paths
        watcher = paths.isEmpty ? nil : FolderWatcher(paths: Array(paths)) { [weak self] paths in
            self?.invalidate(paths)
        }
        monitoring = watcher != nil
    }

    private func invalidate(_ paths: [String]?) {
        for root in allPaths {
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

    private func refresh(_ targets: Set<String>, continuing: Bool = false) {
        if pending.isEmpty && !continuing {
            start = uptime()
            elapsed = nil
        }
        dirty.formUnion(pending.intersection(targets))
        let ready = targets.subtracting(pending)
        dirty.subtract(ready)
        pending.formUnion(ready)
        let version = workspaceVersion
        for path in ready {
            let expected = linked[path]
            statusQueue.submit({ Git.status($0, path: path, discoverTrees: expected == nil,
                                            expectedCommonDir: expected) }) { [weak self] result in
                guard let self, version == self.workspaceVersion else { return }
                self.pending.remove(path)
                if case .success(let state) = result { self.states[path] = state }
                if self.dirty.contains(path), self.burstStart == nil {
                    self.refresh([path])
                }
                if self.pending.isEmpty { self.finishScan() }
            }
        }
    }

    private var restoreAfterScan: Location?
    private var initialScan = true

    private func finishScan() {
        var members: [Repository] = []
        var seen = Set<String>()
        for path in roots {
            guard let tree = states[path], seen.insert(tree.root).inserted,
                  !tree.commonDir.isEmpty else { continue }
            if let i = members.firstIndex(where: { $0.id == tree.commonDir }) {
                members[i].members.append(tree)
            } else {
                members.append(Repository(id: tree.commonDir, members: [tree], others: []))
            }
        }
        seen.formUnion(roots)
        var wanted: [String: String] = [:]
        for i in members.indices {
            let common = members[i].id
            for path in members[i].members.flatMap(\.linkedRoots) where seen.insert(path).inserted {
                wanted[path] = common
                if let state = states[path], linked[path] == common {
                    members[i].others.append(state)
                }
            }
        }
        let missing = Set(wanted.keys.filter { linked[$0] != wanted[$0] || states[$0] == nil })
        for path in linked.keys where wanted[path] == nil && !roots.contains(path) { states[path] = nil }
        linked = wanted
        dirty.formIntersection(allPaths)
        groups = members
        changes = repositories.flatMap(\.orderedChanges)
        if !missing.isEmpty {
            refresh(missing, continuing: true)
            return
        }
        elapsed = uptime() - start
        if initialScan {
            initialScan = false
            collapsed.formUnion(groups.filter { $0.count == 0 && !$0.incomplete }.map(\.id))
        }
        if let sessionRoot, !sessionPaths.contains(sessionRoot) { self.sessionRoot = nil }
        updateWatcher()
        if let target = restoreAfterScan {
            restoreAfterScan = nil
            restore(target)
        } else {
            if !allPaths.contains(fileRoot) && !repositories.contains(where: { $0.root == fileRoot }) {
                fileRoot = roots.first ?? ""
                if mode == .files { show(nil) }
            }
            if let selection {
                if case .change(let change) = selection, !changes.contains(change) {
                    show(nil)
                } else if changedRoots.contains(where: { selection.path.hasPrefix($0 + "/") ||
                                tree(at: $0)?.root == tree(at: selection.path)?.root }) {
                    show(selection)
                }
            }
            if mode == .changes, selection == nil, let first = changes.first {
                show(.change(first))
            }
        }
    }

    private func remember() {
        if previous.last != location { previous.append(location) }
        if previous.count > 100 { previous.removeFirst() }
        next = []
        restoreAfterScan = nil
    }

    private func restore(_ target: Location) {
        mode = target.mode
        sessionRoot = target.sessionRoot.flatMap { sessionPaths.contains($0) ? $0 : nil }
        fileRoot = sessionPaths.contains(target.fileRoot) ? target.fileRoot : roots.first ?? ""
        if case .change(let change) = target.item, changes.contains(change) {
            show(.change(change))
        } else if case .file(let path) = target.item, path.hasPrefix(fileRoot + "/") {
            show(.file(path))
        } else {
            show(mode == .changes ? changes.first.map(Selection.change) : nil)
        }
    }

    func back() {
        guard let target = previous.popLast() else { return }
        next.append(location)
        restore(target)
    }

    func forward() {
        guard let target = next.popLast() else { return }
        previous.append(location)
        restore(target)
    }

    func switchTo(_ tab: BrowserMode) {
        guard mode != tab else { return }
        switch tab {
        case .changes:
            let matches = changes.filter { $0.root + "/" + $0.path == selection?.path }
            let preferred = lastChange.flatMap { changes.contains($0) ? $0 : nil }
            let item = preferred.flatMap { matches.contains($0) ? $0 : nil }
            select(item ?? matches.first ?? preferred ?? changes.first)
        case .files:
            if case .change(let change) = selection {
                browse(change.root, file: selection?.path)
            } else {
                browse(fileRoot, file: selection?.path)
            }
        case .sessions, .overview:
            remember()
            mode = tab
            sessionRoot = nil
        }
    }

    func select(_ change: Change?) {
        remember()
        mode = .changes
        show(change.map(Selection.change))
    }

    func step(_ delta: Int) {
        guard !showingSettings, mode == .changes, editing == nil,
              !(NSApp?.keyWindow?.firstResponder is NSTextView) else { return }
        let current = changes.firstIndex { selection == .change($0) } ?? -1
        let index = current + delta
        if changes.indices.contains(index) { select(changes[index]) }
    }

    func browse(_ root: String, file: String? = nil) {
        remember()
        fileRoot = root
        mode = .files
        show(file.map(Selection.file))
    }

    func inspect(_ state: GitState) {
        if let change = state.orderedChanges.first { select(change) }
        else { browse(state.root) }
    }

    func removeMissingWorktree(_ state: GitState) {
        guard state.missingWorktree,
              let repoRoot = repository(for: state)?.members.first(where: { $0.error == nil })?.root else {
            launchError = "未找到可用的主仓库目录，无法移除失联工作树记录"
            return
        }
        let target = state.root
        let version = workspaceVersion
        statusQueue.submit({ operation in
            try Git.removeMissingWorktree(operation, repoRoot: repoRoot, missingPath: target)
        }) { [weak self] result in
            guard let self, version == self.workspaceVersion else { return }
            switch result {
            case .success:
                self.refreshAll()
            case .failure(let error):
                self.launchError = error.localizedDescription
            }
        }
    }

    func filterSessions(_ root: String?) {
        remember()
        sessionRoot = root
    }

    func related(_ root: String) {
        remember()
        sessionRoot = root
        mode = .sessions
    }

    func show(_ item: Selection?) {
        if case .change(let change) = item {
            lastChange = change
            if selection != item, let tree = states[change.root] ?? tree(at: change.root) {
                collapsed.remove(tree.commonDir)
                collapsed.remove(tree.root)
                collapsed.remove(tree.root + "\0" + change.group.rawValue)
            }
        }
        selectionVersion += 1
        let version = selectionVersion
        previewQueue.cancel()
        if selection != item || item == nil {
            preview = nil
            selection = item
        }
        previewError = nil
        previewMS = nil
        guard let item else { return }
        let began = uptime()
        previewQueue.submit({ operation -> Preview in
            switch item {
            case .file(let path):
                let data = try FileEntry(path: path, directory: false).preview()
                var preview = try Preview(data, diff: false)
                if item.isMarkdown { preview.markdown = MarkdownDocument(preview.lines.joined(separator: "\n")) }
                return preview
            case .change(let change):
                return try change.preview(operation)
            }
        }) { [weak self] result in
            guard let self, version == self.selectionVersion else { return }
            self.previewMS = uptime() - began
            switch result {
            case .success(let document): self.preview = document
            case .failure(let error):
                self.preview = nil
                self.previewError = error.localizedDescription
            }
            self.previewVersion += 1
        }
    }
}
