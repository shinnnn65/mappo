import SwiftUI

@main
struct MappoApp: App {
    @StateObject private var model = WorkspaceModel()

    var body: some Scene {
        Window("Mappo", id: "browser") {
            Browser(model: model)
                .frame(minWidth: 970, minHeight: 560)
                .task { model.discover() }
        }
        .defaultSize(width: 1220, height: 790)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开目录…") { model.choose() }.keyboardShortcut("o")
                Button("重新扫描工作区") { model.discover() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.discovering)
            }
        }
    }
}

struct Browser: View {
    @ObservedObject var model: WorkspaceModel
    @State private var query = ""

    var filtered: [Workspace] {
        model.workspaces.filter { item in
            query.isEmpty || ([item.name] + item.sources + item.roots).contains {
                $0.localizedCaseInsensitiveContains(query)
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索工作区", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                    }
                }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    .padding(12)
                List(selection: Binding(get: { model.current?.id }, set: { id in
                    if let choice = model.workspaces.first(where: { $0.id == id }) { model.open(choice) }
                })) {
                    let items = filtered
                    workspaceSection("多目录", items.filter { $0.roots.count > 1 })
                    workspaceSection("单目录", items.filter { $0.roots.count == 1 })
                }
                .listStyle(.sidebar)
                if let error = model.discoveryError {
                    Text(error).font(.caption).foregroundStyle(.orange).padding(8)
                }
                Divider()
                HStack {
                    Button(action: model.choose) { Label("打开目录", systemImage: "folder.badge.plus") }
                    Spacer()
                    if model.discovering { ProgressView().controlSize(.small) }
                    else {
                        Button(action: model.discover) { Image(systemName: "arrow.clockwise") }
                            .help("重新扫描本机工作区")
                    }
                }.buttonStyle(.borderless).padding(14)
            }.navigationSplitViewColumnWidth(min: 190, ideal: 225, max: 340)
        } content: {
            VStack(spacing: 0) {
                Picker("浏览", selection: $model.mode) {
                    Text("文件").tag(BrowserMode.files)
                    Text("变更 \(model.count)").tag(BrowserMode.changes)
                }.pickerStyle(.segmented).labelsHidden().padding(12)
                Divider()
                if model.mode == .files {
                    FileOutline(roots: model.roots, version: model.treeVersion,
                                changedRoots: model.changedRoots) { model.show(.file($0)) }
                } else {
                    changes
                }
                Divider()
                HStack {
                    Image(systemName: model.monitoring ? "waveform.path.ecg" : "pause.circle")
                    Text(model.monitoring ? "监听中" : "手动刷新")
                    Spacer()
                    if let elapsed = model.elapsed {
                        Text("\(Int(elapsed)) ms").monospacedDigit().help("本轮 Git 状态读取耗时")
                    } else if !model.pending.isEmpty {
                        ProgressView().controlSize(.small)
                    }
                }.font(.caption).foregroundStyle(.secondary).padding(12)
            }.navigationSplitViewColumnWidth(min: 210, ideal: 263, max: 480)
        } detail: {
            if let selected = model.selection {
                PreviewPane(model: model, selected: selected)
            } else if let workspace = model.current {
                Overview(model: model, workspace: workspace)
            } else if model.discovering {
                ProgressView("正在读取本机工作区…")
            } else {
                ContentUnavailableView {
                    Label("选择工作区", systemImage: "folder")
                } actions: {
                    Button("打开目录…", action: model.choose)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(model.current?.name ?? "Mappo")
        .navigationSubtitle(model.current?.sources.joined(separator: " · ") ?? "")
        .toolbar {
            Button { model.show(nil) } label: {
                Label("工作区概览", systemImage: "square.grid.2x2")
            }.disabled(model.selection == nil)
            Button(action: model.refreshAll) {
                Label("刷新文件和变更", systemImage: "arrow.clockwise")
            }.keyboardShortcut("r").disabled(model.current == nil)
        }
    }

    @ViewBuilder
    private func workspaceSection(_ title: String, _ items: [Workspace]) -> some View {
        if !items.isEmpty {
            Section("\(title) · \(items.count)") {
                ForEach(items) { item in
                    HStack {
                        Image(systemName: item.roots.count > 1 ? "square.stack.3d.up" : "folder")
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).lineLimit(1).truncationMode(.middle)
                            Text(item.sources.joined(separator: " · ")).font(.caption)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        if item.roots.count > 1 {
                            Text("\(item.roots.count)").font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4).tag(item.id).help(item.roots.joined(separator: "\n"))
                }
            }
        }
    }

    private var changes: some View {
        List {
            ForEach(model.repositories, id: \.root) { state in
                if !state.changes.isEmpty || state.partial || state.error != nil {
                    Section((state.root as NSString).lastPathComponent) {
                        if state.partial || state.error != nil {
                            Text(state.label).foregroundStyle(.orange)
                        }
                        ForEach(ChangeGroup.allCases, id: \.self) { group in
                            let files = state.changes.filter { $0.group == group }
                            if !files.isEmpty {
                                Text(group.rawValue).font(.caption).foregroundStyle(.secondary)
                                ForEach(files, id: \.self) { change in
                                    Button { model.show(.change(change)) } label: {
                                        HStack {
                                            Text(change.status).font(.system(.caption, design: .monospaced).bold())
                                                .foregroundStyle(change.status == "D" ? .red : Color.accentColor)
                                            Text(change.path).lineLimit(1).truncationMode(.middle)
                                            Spacer(minLength: 0)
                                        }.padding(5).contentShape(Rectangle())
                                        .background(model.selection == .change(change)
                                            ? Color.accentColor.opacity(0.14) : .clear,
                                            in: RoundedRectangle(cornerRadius: 5))
                                    }.buttonStyle(.plain).help(change.path)
                                }
                            }
                        }
                    }
                }
            }
        }.listStyle(.sidebar).overlay {
            if model.count == 0 && model.repositories.allSatisfy({ $0.error == nil && !$0.partial }) {
                if !model.pending.isEmpty { ProgressView() }
                else { Text("暂无变更").foregroundStyle(.secondary) }
            }
        }
    }
}

struct Overview: View {
    @ObservedObject var model: WorkspaceModel
    let workspace: Workspace

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.title2).foregroundStyle(.tint)
                    Text(workspace.name).font(.title2.bold()).lineLimit(1)
                    Spacer()
                }
                HStack(spacing: 20) {
                    Label("\(workspace.roots.count) 个目录", systemImage: "folder")
                    Label("\(model.repositories.filter { !$0.branch.isEmpty }.count) 棵工作树",
                          systemImage: "arrow.triangle.branch")
                    Button { model.mode = .changes } label: {
                        Label("\(model.count) 项变更", systemImage: "plus.forwardslash.minus")
                    }.buttonStyle(.borderless)
                }.foregroundStyle(.secondary)
                Divider()
                ForEach(workspace.roots, id: \.self) { path in
                    let state = model.states[path]
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill").font(.title3).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 4) {
                            Text((path as NSString).lastPathComponent).fontWeight(.medium)
                            if let state, !state.branch.isEmpty {
                                Label(state.branch, systemImage: "arrow.triangle.branch")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if model.pending.contains(path) {
                            ProgressView().controlSize(.small)
                        } else if let state {
                            Text(state.label)
                                .foregroundStyle(state.error != nil || state.partial ? Color.orange :
                                    (state.changes.isEmpty ? Color.secondary : Color.accentColor))
                            Text("\(Int(state.elapsed)) ms").font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
                        }
                    }.frame(minHeight: 34).help(path)
                    Divider()
                }
            }.padding(24)
        }
    }
}

struct PreviewPane: View {
    @ObservedObject var model: WorkspaceModel
    let selected: Selection

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { model.show(nil) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless).help("返回概览")
                Text(selected.name).fontWeight(.medium).lineLimit(1).help(selected.path)
                if case .change(let change) = selected {
                    Text(change.group.rawValue).foregroundStyle(.secondary)
                }
                Spacer()
                if let ms = model.previewMS {
                    Text("\(Int(ms)) ms").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.padding(14)
            Divider()
            if let preview = model.preview {
                CodeTable(document: preview, version: model.previewVersion)
                if preview.truncated {
                    Text("预览已截断").font(.caption).foregroundStyle(.secondary).padding(8)
                }
            } else {
                Spacer()
                if let error = model.previewError { Text(error).foregroundStyle(.secondary) }
                else { ProgressView() }
                Spacer()
            }
        }
    }
}
