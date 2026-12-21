import SwiftUI

struct SessionHeader: Identifiable, Decodable, Equatable {
    let id: String
    let agent: Agent
    let nativeID, variant, title: String
    let roots: [String]
    let updated: String
    let branch: String?

    func matches(_ directory: String) -> Bool {
        roots.contains { $0 == directory || $0.hasPrefix(directory + "/") }
    }

    var thread: OpenTarget? {
        guard agent == .codex, UUID(uuidString: nativeID) != nil else { return nil }
        return .thread(nativeID)
    }
}

struct Transcript: Decodable {
    struct Message: Decodable {
        let role, text: String
        let document: MarkdownDocument

        private enum CodingKeys: CodingKey { case role, text }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            role = try values.decode(String.self, forKey: .role)
            text = try values.decode(String.self, forKey: .text)
            document = MarkdownDocument(text)
        }
    }
    let summary, limitations: String
    let clipped: Bool
    let messages: [Message]

    private enum CodingKeys: CodingKey { case summary, limitations, clipped, messages }
    var summaryDocument: MarkdownDocument?

    var context: String {
        ([summary] + messages.suffix(6).map { "[\($0.role)] \($0.text)" })
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

@Observable
final class SessionDraft {
    var text = ""
}

@MainActor
final class Conversations: ObservableObject {
    @Published private(set) var headers: [SessionHeader] = []
    @Published private(set) var selected: SessionHeader?
    @Published private(set) var detail: Transcript?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var readError: String?
    @Published private(set) var composing = false
    @Published var agent: Agent?
    @Published var query = ""
    @Published var destination = Agent.cursor
    @Published var newRoot = ""

    private var paths: [String] = []
    private var drafts: [String: SessionDraft] = [:]
    private let listQueue = ReadQueue(1)
    private let readQueue = ReadQueue(1)
    private var revision = 0
    private var readRevision = 0

    func reset() {
        revision += 1
        listQueue.cancel()
        paths = []
        agent = nil
        query = ""
        headers = []
        error = nil
        loading = false
        newRoot = ""
        select(nil)
    }

    func load(_ roots: [String], force: Bool = false) {
        guard !roots.isEmpty, force || paths != roots else { return }
        revision += 1
        let version = revision
        paths = roots
        listQueue.cancel()
        error = nil
        loading = true
        listQueue.submit({ op -> [SessionHeader] in
            try Workspace.helper(op, ["sessions"] + roots)
        }) { [weak self] result in
            guard let self, version == self.revision else { return }
            self.loading = false
            switch result {
            case .success(let items):
                self.headers = items
                if let selected = self.selected {
                    self.select(items.first { $0.id == selected.id })
                }
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
    }

    func select(_ item: SessionHeader?) {
        composing = false
        readQueue.cancel()
        readRevision += 1
        let version = readRevision
        if item?.id != selected?.id { detail = nil }
        selected = item
        readError = nil
        guard let item else { return }
        readQueue.submit({ op -> Transcript in
            var transcript: Transcript = try Workspace.helper(op, ["read", item.agent.rawValue, item.variant, item.nativeID])
            if transcript.messages.isEmpty { transcript.summaryDocument = MarkdownDocument(transcript.summary) }
            return transcript
        }) { [weak self] result in
            guard let self, version == self.readRevision else { return }
            switch result {
            case .success(let detail): self.detail = detail
            case .failure(let error):
                self.detail = nil
                self.readError = error.localizedDescription
            }
        }
    }

    func compose(in root: String, defaultAgent: Agent = .cursor) {
        select(nil)
        newRoot = root
        destination = defaultAgent
        composing = true
    }

    // Drafts survive tab and workspace switches only in this process.
    func draft(for key: String) -> SessionDraft {
        if let existing = drafts[key] { return existing }
        let draft = SessionDraft()
        drafts[key] = draft
        return draft
    }
}

struct SessionBrowser: View {
    @ObservedObject var model: WorkspaceModel
    @ObservedObject var chats: Conversations
    @State private var showingFilters = false

    private var filtered: [SessionHeader] {
        chats.headers.filter { item in
            (chats.agent == nil || item.agent == chats.agent)
                && (model.sessionRoot.map(item.matches) ?? true)
                && (chats.query.isEmpty || item.title.localizedCaseInsensitiveContains(chats.query))
        }
    }

    var body: some View {
        let items = filtered
        HSplitView {
            VStack(spacing: 0) {
                filters
                Divider()
                List(items, selection: Binding(get: { chats.selected?.id }, set: { id in
                    if let item = items.first(where: { $0.id == id }) { chats.select(item) }
                })) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            item.agent.icon
                            Text(item.agent.name).fontWeight(.medium)
                            Spacer()
                            Text(item.updated.prefix(10)).monospacedDigit().foregroundStyle(.secondary)
                        }.font(.caption)
                        Text(item.title).lineLimit(1).fontWeight(.medium)
                        Text(item.roots.map(model.displayName).joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }.padding(.vertical, 6).tag(item.id).help(item.title)
                }.listStyle(.plain).scrollContentBackground(.hidden)
                .overlay {
                    if items.isEmpty && !chats.loading {
                        Text(chats.error ?? "没有匹配的会话").foregroundStyle(.secondary).padding()
                    }
                }
                Divider()
                HStack {
                    Text("\(items.count) 条会话").foregroundStyle(.secondary)
                    Spacer()
                    if chats.loading { ProgressView().controlSize(.small) }
                    if chats.error != nil { Button("重试") { chats.load(model.sessionPaths, force: true) } }
                }.padding(12)
            }.frame(minWidth: 286, idealWidth: 326, maxWidth: 380)
                .background(Palette.rail)
            VStack(spacing: 0) {
                if let item = chats.selected {
                    ConversationView(model: model, chats: chats, item: item).id(item.id)
                } else if chats.composing {
                    newConversation
                } else {
                    ContentUnavailableView("选择会话", systemImage: "bubble.left.and.bubble.right")
                }
            }.frame(minWidth: 348, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: model.sessionPaths, initial: true) {
            chats.load(model.sessionPaths)
            if !model.sessionPaths.contains(chats.newRoot) { chats.newRoot = model.roots.first ?? "" }
        }
        .onChange(of: items.map(\.id), initial: true) {
            guard !chats.composing else { return }
            if !items.contains(where: { $0.id == chats.selected?.id }) { chats.select(items.first) }
        }
    }

    private var hasActiveFilter: Bool {
        chats.agent != nil || model.sessionRoot != nil
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("搜索会话", text: $chats.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                    if !chats.query.isEmpty {
                        Button {
                            chats.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("清空搜索")
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(.quaternary.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))

                Button {
                    showingFilters.toggle()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(hasActiveFilter ? Palette.accent : .secondary)
                            .frame(width: 28, height: 28)
                            .background(
                                hasActiveFilter ? Palette.accent.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7)
                            )
                        if hasActiveFilter {
                            Circle()
                                .fill(Palette.accent)
                                .frame(width: 6, height: 6)
                                .offset(x: -4, y: 4)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(HoverRowButtonStyle())
                .help("筛选会话")
                .accessibilityLabel("筛选会话")
                .popover(isPresented: $showingFilters, arrowEdge: .bottom) {
                    filterPopover
                }

                Button {
                    chats.compose(
                        in: model.sessionRoot ?? model.roots.first ?? "",
                        defaultAgent: model.defaultAgent
                    )
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(HoverRowButtonStyle())
                .help("新会话")
                .accessibilityLabel("新会话")
            }

            if hasActiveFilter {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let agent = chats.agent {
                            activeFilterChip(agent.name) {
                                chats.agent = nil
                            }
                        }
                        if let root = model.sessionRoot {
                            activeFilterChip(model.displayName(root)) {
                                model.filterSessions(nil)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func activeFilterChip(_ title: String, onClear: @escaping () -> Void) -> some View {
        Button(action: onClear) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(Palette.accent)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Palette.accent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .help("移除筛选：\(title)")
    }

    private var filterPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("应用")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    filterAgentChip(nil, title: "全部")
                    ForEach(Agent.allCases, id: \.self) { agent in
                        filterAgentChip(agent, title: agent.name)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("目录")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        filterRootRow(nil, title: "全部目录")
                        ForEach(model.sessionPaths, id: \.self) { path in
                            filterRootRow(path, title: model.displayName(path))
                                .help(path)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            if hasActiveFilter {
                Divider()
                HStack {
                    Spacer()
                    Button("重置筛选") {
                        chats.agent = nil
                        model.filterSessions(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.accent)
                }
            }
        }
        .padding(14)
        .frame(width: 296)
    }

    private func filterAgentChip(_ agent: Agent?, title: String) -> some View {
        let selected = chats.agent == agent
        return Button {
            chats.agent = agent
        } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? .white : .primary)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    selected ? Palette.accent : Color.primary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 7)
                )
        }
        .buttonStyle(.plain)
    }

    private func filterRootRow(_ path: String?, title: String) -> some View {
        let selected = model.sessionRoot == path
        return Button {
            model.filterSessions(path)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selected ? "checkmark" : (path == nil ? "tray.2" : "folder"))
                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.accent : .secondary)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 27)
            .background(selected ? Palette.accent.opacity(0.11) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private var newConversation: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新会话").font(.title2.bold())
            Picker("应用", selection: $chats.destination) {
                ForEach(Agent.allCases, id: \.self) { Text($0.editorName).tag($0) }
            }
            Picker("目录", selection: $chats.newRoot) {
                ForEach(model.sessionPaths, id: \.self) { Text($0).tag($0) }
            }
            Spacer()
            DraftBox(model: model, draft: chats.draft(for: "new:" + chats.newRoot),
                     agent: chats.destination, target: .paths([chats.newRoot]))
        }.conversationColumn().padding(.vertical, 20)
    }
}

private extension View {
    func conversationColumn() -> some View {
        frame(maxWidth: 800).padding(.horizontal, 20).frame(maxWidth: .infinity)
    }
}

private struct ConversationView: View {
    @State private var viewportWidth: CGFloat?
    @AppStorage(PrefKey.chatFontSize) private var chatFontSize = 14.0
    @ObservedObject var model: WorkspaceModel
    @ObservedObject var chats: Conversations
    let item: SessionHeader

    var body: some View {
        let path = model.sessionRoot ?? model.sessionPaths.filter(item.matches).max { $0.count < $1.count }
        let directory = path.map { OpenTarget.paths([$0]) }
        let target = item.thread ?? (item.agent == .cursor ? directory ?? .application : .application)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                item.agent.icon
                Text(item.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).help(item.title)
                Spacer()
                Button(item.thread == nil ? (item.agent == .cursor ? "用 Cursor 打开目录" : "打开 " + item.agent.name) : "打开原会话") {
                    model.launch(item.agent, target: target)
                }
                .fixedSize()
            }
            HStack {
                if let path {
                    Button(model.displayName(path)) { model.browse(path) }.buttonStyle(.link).help(path)
                    if let state = model.tree(at: path), !state.branch.isEmpty {
                        Button { model.inspect(state) } label: {
                            BranchLabel(state: state, linked: model.isLinked(state.root))
                        }.buttonStyle(.plain).help("查看工作树")
                    }
                }
                if let branch = item.branch, !branch.isEmpty {
                    Text("会话记录 · " + branch).foregroundStyle(.secondary).help(branch)
                }
            }.lineLimit(1).font(.caption)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
        Divider()
        if let detail = chats.detail {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if detail.clipped { Text("仅显示最近的会话内容，长消息已截断").foregroundStyle(.secondary) }
                    if !detail.limitations.isEmpty { Text(detail.limitations).foregroundStyle(.secondary) }
                    if let summary = detail.summaryDocument {
                        MarkdownMessage(document: summary, fontSize: CGFloat(chatFontSize))
                    }
                    ForEach(detail.messages.indices, id: \.self) { index in
                        let message = detail.messages[index]
                        let user = message.role == "user"
                        VStack(alignment: .leading, spacing: 6) {
                            if !user {
                                Text(item.agent.name).font(.caption.bold()).foregroundStyle(.secondary)
                            }
                            MarkdownMessage(document: message.document, fontSize: CGFloat(chatFontSize))
                        }
                        .padding(.horizontal, user ? 14 : 0)
                        .padding(.vertical, user ? 10 : 0)
                        .background(user ? Color.blue.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 13))
                        .frame(maxWidth: .infinity, alignment: user ? .trailing : .leading)
                    }
                }.textSelection(.enabled).padding(.vertical, 20).conversationColumn()
                    .background {
                        // A non-overlay macOS scrollbar reserves space inside the viewport.
                        GeometryReader { proxy in
                            Color.clear.onChange(of: proxy.size.width, initial: true) {
                                viewportWidth = proxy.size.width
                            }
                        }
                    }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).defaultScrollAnchor(.bottom)
        } else if let error = chats.readError {
            ContentUnavailableView {
                Label(error, systemImage: "bubble.left")
            } actions: { Button("重试") { chats.select(item) } }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        VStack(spacing: 14) {
            HStack {
                Button("复制上下文") { copyText(context) }
                    .help("复制标题、摘要和最近 6 条可读消息")
                if let path {
                    Menu("交给其他应用") {
                        ForEach(Agent.allCases.filter { $0 != item.agent }, id: \.self) { agent in
                            Button("复制上下文并打开 " + agent.editorName) {
                                copyText(context)
                                model.launch(agent, target: .paths([path]))
                            }
                        }
                    }.fixedSize()
                }
                Spacer()
            }.buttonStyle(.borderless)
            DraftBox(model: model, draft: chats.draft(for: item.id), agent: item.agent, target: target)
        }
        .conversationColumn()
        .frame(width: viewportWidth)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 16)
    }

    private var context: String { item.title + "\n\n" + (chats.detail?.context ?? "") }
}

private struct DraftBox: View {
    @ObservedObject var model: WorkspaceModel
    @Bindable var draft: SessionDraft
    let agent: Agent
    let target: OpenTarget

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("写下草稿…", text: $draft.text, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...6).font(.system(size: 14))
            HStack {
                Text("在 \(agent.name) 中粘贴并发送").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("复制并打开") {
                    copyText(draft.text)
                    model.launch(agent, target: target)
                }.disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
            }
        }.padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(.quaternary))
    }
}
