import SwiftUI

struct Overview: View {
    @ObservedObject var model: WorkspaceModel
    let workspace: Workspace
    @State private var filtered = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("工作区概览").font(.title.bold())
                        HStack {
                            Text("\(workspace.roots.count) 个目录 · \(model.groups.count) 个仓库")
                            Button("\(model.count) 项变更") { model.switchTo(.changes) }.buttonStyle(.link)
                        }.foregroundStyle(.secondary)
                        if !workspace.sources.isEmpty || workspace.workspaceFile != nil {
                            HStack(spacing: 6) {
                                Text("来源")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(workspace.sources, id: \.self) { source in
                                    Text(source)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                }
                                if let file = workspace.workspaceFile {
                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file)])
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "doc")
                                                .font(.system(size: 10))
                                            Text((file as NSString).lastPathComponent)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        .font(.caption)
                                        .foregroundStyle(Palette.accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Palette.accent.opacity(0.10), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .help(file)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    Spacer()
                    Picker("范围", selection: $filtered) {
                        Text("全部目录").tag(false)
                        Text("仅看变更").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
                    GridRow {
                        Text("目录").frame(maxWidth: .infinity, alignment: .leading)
                        Text("当前分支").frame(maxWidth: .infinity, alignment: .leading)
                        Text("仓库变更").frame(width: 100, alignment: .leading)
                        Text("工作树").frame(width: 70)
                        Text("打开").frame(width: 60)
                    }.foregroundStyle(.secondary).font(.caption).frame(height: 38)
                    ForEach(workspace.roots, id: \.self) { path in
                        let state = model.states[path]
                        let repo = state.flatMap { model.repository(for: $0) }
                        if !filtered || (repo?.count ?? 0) > 0 {
                            Divider()
                            GridRow {
                                Button { model.browse(path) } label: {
                                    Label(model.displayName(path), systemImage: "folder")
                                        .lineLimit(1).truncationMode(.middle)
                                }.buttonStyle(.plain).help(path)
                                if let state, !state.branch.isEmpty {
                                    BranchLabel(state: state, compact: true)
                                } else {
                                    Text(state?.label ?? "读取中…").foregroundStyle(.secondary)
                                }
                                if let repo {
                                    if let first = repo.trees.flatMap(\.orderedChanges).first {
                                        Button("\(repo.count) 项\(repo.incomplete ? " · 部分" : "")") {
                                            model.select(first)
                                        }.buttonStyle(.link)
                                    } else {
                                        Text(repo.incomplete ? "部分结果" : "干净")
                                            .foregroundStyle(repo.incomplete ? Color.orange : .secondary)
                                    }
                                    TreeMenu(model: model, repo: repo)
                                } else {
                                    Text("—")
                                    Text("—")
                                }
                                LaunchMenu(model: model, roots: [path], scope: .directory)
                            }.frame(height: 48)
                        }
                    }
                }.padding(.horizontal, 15)
                    .background(Palette.rail, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                if filtered && model.count == 0 { Text("当前没有可显示的变更").foregroundStyle(.secondary) }
            }.padding(26)
        }
    }
}

private extension ChangeGroup {
    var comparison: String {
        switch self {
        case .staged: return "HEAD → 索引"
        case .unstaged: return "索引 → 工作文件"
        case .conflict: return "合并冲突"
        case .untracked: return "新增文件"
        }
    }
}

struct PreviewPane: View {
    @State private var sourceFile: Selection?
    @ObservedObject var model: WorkspaceModel

    var body: some View {
        if let item = model.selection {
            VStack(alignment: .leading, spacing: 0) {
                header(item)
                Divider()
                if let preview = model.preview {
                    if let markdown = preview.markdown, sourceFile != item {
                        MarkdownFile(document: markdown).id(item)
                    } else {
                        CodeTable(document: preview, version: model.previewVersion,
                                  key: item, positions: model.scrollPositions)
                    }
                    if preview.truncated {
                        Text("预览已截断，统计仅含可见内容").font(.caption).foregroundStyle(.orange).padding(6)
                    }
                } else if let error = model.previewError {
                    ContentUnavailableView(error, systemImage: "doc.badge.ellipsis")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                Divider()
                HStack {
                    let path = model.tree(at: item.path)?.root ?? model.fileRoot
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    Button { model.related(path) } label: { Label("相关会话", systemImage: "bubble.left") }
                        .buttonStyle(.link)
                }.foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 37)
            }
        } else if model.mode == .files {
            ContentUnavailableView("选择文件", systemImage: "doc.text")
        } else if !model.pending.isEmpty {
            ProgressView("正在读取变更…")
        } else {
            let incomplete = model.incomplete
            let title = model.count > 0 ? "选择一项变更" : incomplete ? "部分目录未能完整读取" : "暂无变更"
            ContentUnavailableView(title, systemImage: incomplete ? "exclamationmark.triangle" : "doc.text.magnifyingglass")
        }
    }

    private func header(_ item: Selection) -> some View {
        let state = model.tree(at: item.path)
        let root = state?.root ?? model.fileRoot
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(model.displayName(root), systemImage: "folder").fontWeight(.semibold).lineLimit(1)
                if let state, let repo = model.repository(for: state) {
                    BranchLabel(state: state, linked: model.isLinked(root))
                    TreeMenu(model: model, repo: repo, files: model.mode == .files)
                    LaunchMenu(model: model, roots: [root], scope: .directory).menuStyle(.borderlessButton)
                }
                Spacer(minLength: 2)
                if case .change(let change) = item, let index = model.changes.firstIndex(of: change) {
                    Text("\(index + 1) / \(model.count)").monospacedDigit().foregroundStyle(.secondary)
                    Button { model.step(-1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0)
                    Button { model.step(1) } label: { Image(systemName: "chevron.down") }.disabled(index + 1 == model.count)
                }
            }.buttonStyle(.borderless)
            if model.isLinked(root), let state, let repo = model.repository(for: state) {
                HStack {
                    Text("当前分支")
                    Text(repo.members.map(\.branch).joined(separator: " · ")).monospaced()
                    Text(root).lineLimit(1).truncationMode(.middle).help(root)
                }.foregroundStyle(.secondary).font(.caption)
            }
            HStack {
                let relative = item.path.hasPrefix(root + "/") ? String(item.path.dropFirst(root.count + 1)) : item.path
                Text(relative).font(.system(.body, design: .monospaced).weight(.medium))
                    .lineLimit(1).truncationMode(.middle).help(item.path).textSelection(.enabled)
                Spacer(minLength: 0)
                if case .change(let change) = item {
                    Button("查看文件") { model.switchTo(.files) }.disabled(change.status == "D")
                } else {
                    if item.isMarkdown {
                        Picker("Markdown", selection: Binding(
                            get: { sourceFile == item },
                            set: { sourceFile = $0 ? item : nil }
                        )) {
                            Text("预览").tag(false)
                            Text("源码").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    let matches = model.changes.filter { $0.root + "/" + $0.path == item.path }
                    if matches.count == 1 {
                        Button("查看差异") { model.select(matches[0]) }
                    } else if matches.count > 1 {
                        Menu("查看差异") {
                            ForEach(matches, id: \.self) { change in
                                Button(change.group.rawValue) { model.select(change) }
                            }
                        }.fixedSize()
                    }
                }
                LaunchMenu(model: model, roots: [item.path], scope: .file)
            }
            if case .change(let change) = item {
                HStack {
                    Text(change.group.rawValue + " · " + change.group.comparison).foregroundStyle(.secondary)
                    if let preview = model.preview, change.group != .conflict {
                        Text("+\(preview.inserted)").foregroundStyle(Color(nsColor: Palette.green))
                        Text("−\(preview.removed)").foregroundStyle(Color(nsColor: Palette.red))
                    }
                }.font(.caption.monospacedDigit())
            }
        }.padding(16)
    }
}
