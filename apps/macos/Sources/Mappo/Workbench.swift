import SwiftUI

enum Palette {
    static func adaptive(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }

    static let canvas = Color(nsColor: adaptive(0xFFFFFF, 0x191B20))
    static let rail = Color(nsColor: adaptive(0xF8F9FB, 0x1E2127))
    static let accent = Color(nsColor: adaptive(0x075ECB, 0x82B8FF))
    static let violet = Color(nsColor: adaptive(0x7440B9, 0xC6A5FF))
    static let selection = Color(nsColor: adaptive(0xDFEBFF, 0x243F66))
    static let plus = adaptive(0xE4F6EB, 0x17372C)
    static let minus = adaptive(0xFFEBEE, 0x40262E)
    static let hunk = adaptive(0xF1F5FB, 0x242D3E)
    static let green = adaptive(0x147345, 0x7BDFA7)
    static let red = adaptive(0xB13245, 0xFF95A1)
}

struct BranchLabel: View {
    let state: GitState
    var linked = false
    var compact = false

    var body: some View {
        let tint = state.branch.hasPrefix("分离 HEAD") ? Color.orange : linked ? Palette.violet : Palette.accent
        HStack(spacing: 5) {
            if !compact {
                Text(linked ? "工作树" : "当前分支").font(.caption)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            }
            Image(systemName: linked ? "point.3.connected.trianglepath.dotted" : "arrow.triangle.branch")
            Text(state.branch).font(.system(size: 12, weight: .medium, design: .monospaced))
                .lineLimit(1).truncationMode(.middle)
        }.foregroundStyle(tint).help(state.branch + "\n" + state.root)
            .contextMenu {
                Text(state.branch)
                Button("复制分支名") { copyText(state.branch) }
                Button("复制工作树路径") { copyText(state.root) }
            }
    }
}

struct TreeMenu: View {
    @ObservedObject var model: WorkspaceModel
    let repo: Repository
    var files = false

    var body: some View {
        Menu {
            ForEach(repo.trees, id: \.root) { state in
                let label = model.isLinked(state.root) ? "工作树" : "当前分支"
                Button {
                    if files { model.browse(state.root) } else { model.inspect(state) }
                } label: {
                    Text("\(label) · \(state.branch) · \(state.label)\n\(state.root)")
                }.disabled(state.error != nil)
            }
        } label: {
            Label("\(repo.trees.count)", systemImage: "square.stack.3d.up")
                .font(.caption.monospacedDigit())
        }.menuStyle(.borderlessButton).fixedSize().help("浏览已有工作树")
    }
}

struct Navigator: View {
    @ObservedObject var model: WorkspaceModel

    var body: some View {
        VStack(spacing: 0) {
            if model.mode == .files {
                fileSelector
                Divider()
                FileOutline(roots: [model.fileRoot], version: model.treeVersion,
                            changedRoots: model.changedRoots, selectedPath: model.selection?.path) { path in
                    model.browse(model.fileRoot, file: path)
                }
            } else {
                ChangeList(model: model)
            }
            Divider()
            HStack {
                Image(systemName: model.monitoring ? "waveform.path.ecg" : "pause.circle")
                Text(model.monitoring ? "监听中" : "手动刷新")
                Spacer()
                if !model.pending.isEmpty { ProgressView().controlSize(.small) }
                else if let ms = model.elapsed { Text("\(Int(ms)) ms").monospacedDigit().help("Git 状态耗时") }
            }.font(.caption).foregroundStyle(.secondary).padding(12)
        }.background(Palette.rail)
    }

    private var fileSelector: some View {
        VStack(alignment: .leading, spacing: 9) {
            Menu {
                ForEach(model.roots, id: \.self) { path in
                    Button {
                        model.browse(path)
                    } label: {
                        if model.fileRoot == path { Label(model.displayName(path), systemImage: "checkmark") }
                        else { Text(model.displayName(path)) }
                    }.help(path)
                }
            } label: {
                Label(model.displayName(model.fileRoot), systemImage: "folder")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.help(model.fileRoot)
            if let state = model.tree(at: model.fileRoot), let repo = model.repository(for: state) {
                HStack {
                    BranchLabel(state: state, linked: model.isLinked(state.root))
                    Spacer(minLength: 2)
                    TreeMenu(model: model, repo: repo, files: true)
                }
            }
        }.padding(12)
    }
}

extension WorkspaceModel {
    func displayName(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return roots.contains { $0 != path && ($0 as NSString).lastPathComponent == name } ? path : name
    }

    func toggle(_ key: String) {
        if !collapsed.insert(key).inserted { collapsed.remove(key) }
    }
}

struct ChangeList: View {
    @ObservedObject var model: WorkspaceModel
    @State private var pendingRemove: GitState?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("全部目录").fontWeight(.semibold)
                Text("· \(model.groups.count) 个仓库").foregroundStyle(.secondary)
                if model.incomplete {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help("部分结果")
                }
                Spacer()
                let fold = model.groups.contains { !model.collapsed.contains($0.id) }
                Button(fold ? "全部折叠" : "全部展开") {
                    model.collapsed = fold ? Set(model.groups.map(\.id)) : []
                }.font(.caption).buttonStyle(.borderless)
            }.padding(.horizontal, 14).frame(height: 48)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(model.groups) { repo in
                            Section {
                                if !model.collapsed.contains(repo.id) {
                                    ForEach(repo.trees, id: \.root) { state in
                                        let isCurrent = !model.isLinked(state.root)
                                        if isCurrent || !state.changes.isEmpty || state.partial || state.error != nil {
                                            tree(state)
                                        }
                                    }
                                }
                            } header: { repositoryHeader(repo) }
                        }
                        ForEach(model.roots, id: \.self) { path in
                            if let error = model.states[path]?.error {
                                Text("\(model.displayName(path)) · \(error)").foregroundStyle(.orange).padding(8)
                            }
                        }
                    }.padding(.horizontal, 8).buttonStyle(.plain)
                }
                .onChange(of: model.selection, initial: true) {
                    if case .change(let change) = model.selection {
                        proxy.scrollTo(change, anchor: .center)
                    }
                }
            }
        }
        .alert(
            "移除失联工作树记录",
            isPresented: Binding(
                get: { pendingRemove != nil },
                set: { if !$0 { pendingRemove = nil } }
            )
        ) {
            Button("取消", role: .cancel) { pendingRemove = nil }
            Button("移除", role: .destructive) {
                if let target = pendingRemove {
                    model.removeMissingWorktree(target)
                }
                pendingRemove = nil
            }
        } message: {
            if let target = pendingRemove {
                Text("将从 Git 仓库中清理已不存在的工作树登记记录（不会删除磁盘文件）：\n\(target.root)")
            }
        }
    }

    private func repositoryHeader(_ repo: Repository) -> some View {
        let folded = model.collapsed.contains(repo.id)
        return HStack(spacing: 5) {
            Button { model.toggle(repo.id) } label: {
                HStack(spacing: 6) {
                    chevron(folded)
                    Text(model.displayName(repo.members[0].root)).fontWeight(.semibold)
                        .lineLimit(1).truncationMode(.middle)
                    if repo.count > 0 {
                        Text("\(repo.count)").font(.caption.monospacedDigit()).padding(.horizontal, 5)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    }
                    Spacer(minLength: 0)
                    if folded {
                        BranchLabel(state: repo.members[0], compact: true)
                    }
                }.contentShape(Rectangle())
            }.help(repo.members[0].root)
        }.frame(height: 36).padding(.horizontal, 4)
            .background(Palette.rail)
            .overlay(alignment: .top) { Divider() }
    }

    private func chevron(_ folded: Bool) -> some View {
        Image(systemName: folded ? "chevron.right" : "chevron.down")
            .font(.system(size: 10, weight: .medium)).frame(width: 12).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func tree(_ state: GitState) -> some View {
        if state.missingWorktree {
            HStack(spacing: 6) {
                Color.clear.frame(width: 12, height: 1)
                HStack(spacing: 5) {
                    Text("工作树")
                        .font(.caption)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                    Text(model.displayName(state.root))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(.orange)
                Spacer(minLength: 4)
                Text("已失联")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button {
                    pendingRemove = state
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("移除失联工作树记录")
                .accessibilityLabel("移除失联工作树记录")
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .frame(height: 29)
            .help(state.root)
            .contextMenu {
                Button("移除失联工作树记录", role: .destructive) { pendingRemove = state }
                Button("复制工作树路径") { copyText(state.root) }
            }
        } else if state.changes.isEmpty && state.error == nil && !state.partial {
            HStack(spacing: 6) {
                Color.clear.frame(width: 12, height: 1)
                BranchLabel(state: state, linked: model.isLinked(state.root))
                Spacer(minLength: 0)
                Text("0").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .frame(height: 29)
            .help(state.root)
        } else {
            let folded = model.collapsed.contains(state.root)
            Button { model.toggle(state.root) } label: {
                HStack(spacing: 6) {
                    chevron(folded)
                    if state.error == nil { BranchLabel(state: state, linked: model.isLinked(state.root)) }
                    else { Text(model.displayName(state.root)).lineLimit(1) }
                    Spacer(minLength: 0)
                    Text("\(state.changes.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.padding(.leading, 12).padding(.trailing, 10).frame(height: 29).contentShape(Rectangle())
            }.help(state.root)
            if state.partial || state.error != nil {
                HStack {
                    Text(state.label).foregroundStyle(.orange)
                    Button("重试") { model.refreshAll() }.buttonStyle(.link)
                }.font(.caption).padding(.leading, 28)
            }
            if !folded {
                ForEach(ChangeGroup.allCases, id: \.self) { group in
                    let files = state.changes.filter { $0.group == group }
                    if !files.isEmpty {
                        let key = state.root + "\0" + group.rawValue
                        Button { model.toggle(key) } label: {
                            HStack(spacing: 6) {
                                chevron(model.collapsed.contains(key))
                                Text("\(group.rawValue)  \(files.count)")
                            }.font(.caption).foregroundStyle(.secondary).frame(height: 24).padding(.leading, 24)
                        }
                        if !model.collapsed.contains(key) {
                            ForEach(files, id: \.self) { change in
                                ChangeRow(change: change, selected: model.selection == .change(change)) {
                                    model.select(change)
                                }.id(change)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ChangeRow: View {
    let change: Change
    let selected: Bool
    let select: () -> Void

    var body: some View {
        let path = change.path as NSString
        Button(action: select) {
            HStack(spacing: 7) {
                let ext = path.pathExtension.uppercased()
                if !ext.isEmpty && ext.count <= 4 {
                    Text(ext).font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.blue).frame(width: 25)
                } else {
                    Image(systemName: "doc.text").font(.caption).foregroundStyle(.blue).frame(width: 25)
                }
                Text(path.lastPathComponent).layoutPriority(1).truncationMode(.middle)
                Text(path.deletingLastPathComponent).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(change.group == .untracked ? "U" : change.status).font(.system(.caption, design: .monospaced).bold())
                    .foregroundStyle(change.group == .conflict || change.status == "D" ? .red : change.status == "M" ? .orange : .green)
                    .fixedSize()
            }.lineLimit(1).padding(.leading, 34).padding(.trailing, 10).frame(height: 27)
                .contentShape(Rectangle())
                .background(selected ? Palette.selection : .clear, in: RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain).help(change.path)
    }
}
