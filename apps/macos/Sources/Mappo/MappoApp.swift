import SwiftUI

@main
struct MappoApp: App {
    @StateObject private var model = WorkspaceModel(defaults: .standard)
    @AppStorage("appearance") private var appearance = "系统"

    private var scheme: ColorScheme? {
        switch appearance {
        case "浅色": return .light
        case "深色": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        Window("Mappo", id: "browser") {
            Browser(model: model)
                .frame(minWidth: 970, minHeight: 560)
                .preferredColorScheme(scheme)
                .task { model.discover() }
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1350, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开目录…") { model.choose() }.keyboardShortcut("o")
                Button("重新扫描工作区") { model.discover() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.discovering)
            }
            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    model.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("导航") {
                ForEach(Array(BrowserMode.allCases.enumerated()), id: \.offset) { index, mode in
                    Button(mode.rawValue) {
                        model.closeSettings()
                        model.switchTo(mode)
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
                Divider()
                Button("上一项变更") { model.step(-1) }.keyboardShortcut("k", modifiers: [])
                    .disabled(model.showingSettings || model.mode != .changes)
                Button("下一项变更") { model.step(1) }.keyboardShortcut("j", modifiers: [])
                    .disabled(model.showingSettings || model.mode != .changes)
            }
        }
    }
}

struct Browser: View {
    @ObservedObject var model: WorkspaceModel
    @State private var query = ""
    @State private var settingsSearch = ""
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var lastColumns = NavigationSplitViewVisibility.all
    private enum Focus { case search, changes }
    @FocusState private var focus: Focus?
    @StateObject private var chats = Conversations()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Group {
                if model.showingSettings {
                    SettingsSidebar(model: model, searchText: $settingsSearch)
                } else {
                    sidebar
                }
            }
            .navigationSplitViewColumnWidth(
                min: model.showingSettings ? 228 : 220,
                ideal: model.showingSettings ? 248 : 246,
                max: 320
            )
        } detail: {
            Group {
                if model.showingSettings {
                    SettingsDetailView(model: model)
                } else {
                    workspaceDetail
                }
            }
            .background(Palette.canvas)
        }
        .background(ToolbarTrailingAligner(enabled: !model.showingSettings))
        .onChange(of: model.showingSettings) { _, showing in
            if showing {
                lastColumns = columns
                columns = .all
            } else {
                settingsSearch = ""
                columns = lastColumns
            }
        }
        .onKeyPress(.escape) {
            guard model.showingSettings, model.editing == nil else { return .ignored }
            if !settingsSearch.isEmpty {
                settingsSearch = ""
            } else {
                model.closeSettings()
            }
            return .handled
        }
        .onChange(of: model.mode) {
            if !model.showingSettings && model.mode == .changes { focus = .changes }
        }
        .onChange(of: model.selection) {
            if !model.showingSettings && model.mode == .changes && model.selection != nil { focus = .changes }
        }
        .onChange(of: model.current?.id) {
            if !model.showingSettings && model.mode == .changes { focus = .changes }
            chats.reset()
            if model.mode == .sessions { chats.load(model.sessionPaths) }
        }
        .onChange(of: phase) {
            if phase == .active && model.current != nil {
                model.refreshAll()
                if model.mode == .sessions { chats.load(model.sessionPaths, force: true) }
            }
        }
        .sheet(item: $model.editing) { item in
            WorkspaceEditor(model: model, workspace: item)
        }
        .alert("无法打开", isPresented: Binding(get: { model.launchError != nil },
            set: { if !$0 { model.launchError = nil } })) {
            Button("知道了") { model.launchError = nil }
        } message: { Text(model.launchError ?? "") }
    }

    private var workspaceDetail: some View {
        VStack(spacing: 0) {
            if let current = model.current {
                switch model.mode {
                case .changes, .files:
                    HSplitView {
                        Navigator(model: model)
                            .focusable(model.mode == .changes)
                            .focused($focus, equals: .changes)
                            .focusEffectDisabled()
                            .frame(minWidth: 260, idealWidth: 314, maxWidth: 460)
                        PreviewPane(model: model)
                            .frame(minWidth: 350, maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .overview: Overview(model: model, workspace: current)
                case .sessions:
                    SessionBrowser(model: model, chats: chats)
                }
            } else if model.discovering {
                ProgressView("正在读取本机工作区…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("选择工作区", systemImage: "folder")
                } actions: {
                    Button("打开目录…", action: model.choose)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { navigation }
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.flexible)
            }
            ToolbarItem(placement: .primaryAction) { actions }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("搜索工作区", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($focus, equals: .search)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("清空搜索")
                    } else {
                        Button {
                            columns = .all
                            focus = .search
                        } label: {
                            Text("⌘K")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut("k")
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(.quaternary.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))

                Menu {
                    Button("选择多个目录…", action: model.choose)
                    if let current = model.current {
                        Button(model.saved.contains(current) ? "编辑当前工作区…" : "从当前工作区导入…") {
                            model.editing = current
                        }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 26)
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("导入工作区")
                .accessibilityLabel("导入工作区")

                Group {
                    if model.discovering {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 26, height: 26)
                    } else {
                        Button(action: model.discover) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12.5, weight: .medium))
                                .frame(width: 26, height: 26)
                                .contentShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(HoverRowButtonStyle())
                        .help("重新扫描本机工作区")
                        .accessibilityLabel("重新扫描本机工作区")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 8)

            List(selection: Binding(get: { model.current?.id }, set: { id in
                if let item = model.workspaces.first(where: { $0.id == id }), id != model.current?.id {
                    model.open(item)
                }
            })) {
                let items = model.workspaces.filter { item in
                    query.isEmpty || ([item.name] + item.sources + item.roots).contains {
                        $0.localizedCaseInsensitiveContains(query)
                    }
                }
                let detected = items.filter { !model.saved.contains($0) }
                section("已保存", items.filter { model.saved.contains($0) })
                section("多目录", detected.filter { $0.roots.count > 1 })
                section("单目录", detected.filter { $0.roots.count == 1 })
            }.listStyle(.sidebar)
            if let error = model.discoveryError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(8)
            }
            Divider()
            Button {
                model.openSettings()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                    Text("设置")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(HoverRowButtonStyle())
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .help("设置 (⌘,)")
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Workspace]) -> some View {
        if !items.isEmpty {
            Section("\(title) · \(items.count)") {
                ForEach(items) { item in
                    HStack {
                        Image(systemName: item.roots.count > 1 ? "square.stack.3d.up" : "folder")
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 2)
                        Text("\(item.roots.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 28).tag(item.id)
                    .help((item.sources + item.roots).joined(separator: "\n"))
                    .contextMenu {
                        Button(model.saved.contains(item) ? "编辑工作区…" : "导入工作区…") { model.editing = item }
                        Button("复制目录列表") { copyText(item.roots.joined(separator: "\n")) }
                    }
                }
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 10) {
            Button(action: model.back) { Image(systemName: "chevron.left") }
                .disabled(model.previous.isEmpty).keyboardShortcut("[").help("后退")
            Button(action: model.forward) { Image(systemName: "chevron.right") }
                .disabled(model.next.isEmpty).keyboardShortcut("]").help("前进")
            Text(model.current?.name ?? "Mappo").font(.headline).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: 174, alignment: .leading)
                .help(model.current?.sources.joined(separator: " · ") ?? "")
            Picker("浏览", selection: Binding(get: { model.mode }, set: model.switchTo)) {
                ForEach(BrowserMode.allCases, id: \.self) { tab in
                    Text(tab == .changes ? "变更 \(model.count)\(model.incomplete ? "+" : "")" : tab.rawValue).tag(tab)
                }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 301).disabled(model.current == nil)
        }.buttonStyle(.borderless)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if let current = model.current {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        HStack(spacing: 2) {
                            ForEach(Agent.allCases, id: \.self) { agent in
                                if agent == .codex && current.roots.count > 1 {
                                    Menu {
                                        ForEach(current.roots, id: \.self) { root in
                                            Button(root) { model.launch(.codex, target: .paths([root])) }
                                        }
                                    } label: {
                                        agent.icon
                                            .frame(width: 28, height: 28)
                                            .contentShape(RoundedRectangle(cornerRadius: 7))
                                    }
                                    .menuStyle(.borderlessButton)
                                    .menuIndicator(.hidden)
                                    .fixedSize()
                                    .help("选择目录并用 Codex 打开")
                                    .accessibilityLabel("选择目录并用 Codex 打开")
                                } else {
                                    Button {
                                        model.launch(
                                            agent,
                                            target: .paths(
                                                current.roots,
                                                workspaceFile: current.workspaceFile,
                                                name: current.name
                                            )
                                        )
                                    } label: {
                                        agent.icon
                                            .frame(width: 28, height: 28)
                                            .contentShape(RoundedRectangle(cornerRadius: 7))
                                    }
                                    .buttonStyle(HoverRowButtonStyle())
                                    .help("用 \(agent.editorName) 打开 \(current.roots.count) 个目录")
                                    .accessibilityLabel("用 \(agent.editorName) 打开")
                                }
                            }
                        }
                        Divider().frame(height: 16).padding(.horizontal, 2)
                        LaunchMenu(
                            model: model,
                            roots: current.roots,
                            workspaceFile: current.workspaceFile,
                            workspaceName: current.name,
                            showApps: false
                        )
                    }.fixedSize()
                    LaunchMenu(
                        model: model,
                        roots: current.roots,
                        workspaceFile: current.workspaceFile,
                        workspaceName: current.name
                    )
                }
                Button {
                    model.refreshAll()
                    if model.mode == .sessions { chats.load(model.sessionPaths, force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13))
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(HoverRowButtonStyle())
                .keyboardShortcut("r")
                .help("刷新当前工作区")
                .accessibilityLabel("刷新当前工作区")
            }
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
    }
}

private struct ToolbarTrailingAligner: NSViewRepresentable {
    let enabled: Bool

    final class Coordinator {
        weak var insertedSpace: NSToolbarItem?

        func sync(_ view: NSView, enabled: Bool, retry: Bool = true) {
            guard let toolbar = view.window?.toolbar else { return }
            if !enabled {
                if let inserted = insertedSpace,
                   let idx = toolbar.items.firstIndex(where: { $0 === inserted }) {
                    toolbar.removeItem(at: idx)
                    insertedSpace = nil
                }
                return
            }
            let items = toolbar.items
            let anchor = items.lastIndex {
                $0.itemIdentifier.rawValue.contains("splitViewSeparator")
                    || $0.itemIdentifier.rawValue.contains("toggleSidebar")
            }
            let start = anchor.map { $0 + 1 } ?? 0
            guard start < items.count else { return }
            let trailing = items[start...]
            if trailing.contains(where: { $0.itemIdentifier == .flexibleSpace }) {
                return
            }
            let contentItems = trailing.filter { $0.itemIdentifier != .space }
            if contentItems.count >= 2, let lastIdx = items.indices.last {
                toolbar.insertItem(withItemIdentifier: .flexibleSpace, at: lastIdx)
                if lastIdx < toolbar.items.count,
                   toolbar.items[lastIdx].itemIdentifier == .flexibleSpace {
                    insertedSpace = toolbar.items[lastIdx]
                }
            } else if retry {
                DispatchQueue.main.async { [weak view] in
                    guard let view else { return }
                    self.sync(view, enabled: enabled, retry: false)
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            context.coordinator.sync(view, enabled: enabled)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            coordinator.sync(nsView, enabled: enabled)
        }
    }
}

struct WorkspaceEditor: View {
    @ObservedObject var model: WorkspaceModel
    @State var workspace: Workspace
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("工作区设置").font(.title2.bold())
            TextField("工作区名称", text: $workspace.name)
            List {
                ForEach(workspace.roots, id: \.self) { root in
                    HStack {
                        Image(systemName: "folder").foregroundStyle(.blue)
                        Text(root).truncationMode(.middle).lineLimit(1).help(root)
                        Spacer()
                        if workspace.roots.first == root {
                            Text("主目录").foregroundStyle(.secondary)
                        } else {
                            Button("设为主目录") {
                                workspace.roots.removeAll { $0 == root }
                                workspace.roots.insert(root, at: 0)
                            }
                        }
                        Button { workspace.roots.removeAll { $0 == root } } label: {
                            Image(systemName: "minus.circle")
                        }.help("从工作区移除")
                    }.buttonStyle(.borderless)
                }.onMove { workspace.roots.move(fromOffsets: $0, toOffset: $1) }
            }.frame(height: 246)
            HStack {
                Button("添加目录…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK {
                        for url in panel.urls {
                            let path = localPath(url.resolvingSymlinksInPath().path)
                            if !workspace.roots.contains(path) { workspace.roots.append(path) }
                        }
                    }
                }
                Menu("合并已有工作区") {
                    ForEach(model.workspaces) { other in
                        let additions = other.roots.filter { !workspace.roots.contains($0) }
                        if !additions.isEmpty {
                            Button("\(other.name) · \(other.sources.joined(separator: " / ")) · 添加 \(additions.count) 个目录") {
                                workspace.roots.append(contentsOf: additions)
                            }
                        }
                    }
                }.fixedSize()
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    let saved = model.saved.contains { $0.id == workspace.id }
                    model.save(Workspace(id: saved ? workspace.id : UUID().uuidString,
                                         name: workspace.name.trimmingCharacters(in: .whitespacesAndNewlines),
                                         roots: workspace.roots, sources: ["已保存"]))
                }
                .disabled(workspace.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || workspace.roots.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }.frame(width: 540).padding(22)
    }
}
