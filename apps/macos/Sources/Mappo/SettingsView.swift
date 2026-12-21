import AppKit
import SwiftUI

struct SettingsSidebar: View {
    @ObservedObject var model: WorkspaceModel
    @Binding var searchText: String
    @FocusState private var searchFocused: Bool

    private var filteredSections: [SettingsSection] {
        SettingsSection.allCases.filter { $0.matches(searchText) }
    }

    var body: some View {
        let visible = filteredSections
        VStack(alignment: .leading, spacing: 0) {
            Button(action: model.closeSettings) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 13, weight: .medium))
                    Text("返回应用")
                        .font(.system(size: 13.5, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(HoverRowButtonStyle())
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .keyboardShortcut("[", modifiers: .command)
            .help("返回应用 (Esc)")

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                TextField("搜索", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($searchFocused)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清空搜索")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.quaternary.opacity(0.75), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(SettingsGroup.allCases, id: \.self) { group in
                        let items = visible.filter { $0.group == group }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(group.rawValue)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 3)

                                ForEach(items) { section in
                                    SettingsNavRow(
                                        section: section,
                                        selected: model.settingsSection == section
                                    ) {
                                        model.settingsSection = section
                                    }
                                }
                            }
                        }
                    }

                    if visible.isEmpty {
                        Text("未找到匹配的设置项")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: visible) {
            if let first = visible.first, !visible.contains(model.settingsSection) {
                model.settingsSection = first
            }
        }
    }
}

private struct SettingsNavRow: View {
    let section: SettingsSection
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .frame(width: 18, alignment: .center)
                Text(section.title)
                    .font(.system(size: 13.5, weight: selected ? .medium : .regular))
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 31)
            .background(
                selected
                    ? Color.primary.opacity(0.11)
                    : hovered ? Color.primary.opacity(0.06) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct HoverRowButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? Color.primary.opacity(0.11)
                    : hovered ? Color.primary.opacity(0.06) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .onHover { hovered = $0 }
    }
}

struct SettingsDetailView: View {
    @ObservedObject var model: WorkspaceModel
    @AppStorage(PrefKey.appearance) private var appearance = "系统"
    @AppStorage(PrefKey.defaultAgent) private var defaultAgent = Agent.cursor.rawValue
    @AppStorage(PrefKey.defaultBrowserMode) private var defaultBrowserMode = BrowserMode.changes.rawValue
    @AppStorage(PrefKey.restoreLastWorkspace) private var restoreLastWorkspace = true
    @AppStorage(PrefKey.watchChanges) private var watchChanges = true
    @AppStorage(PrefKey.chatFontSize) private var chatFontSize = 14.0
    @State private var confirmingReset = false
    @State private var pendingRemove: Workspace?
    @State private var notice: String?

    var body: some View {
        let section = model.settingsSection
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.system(size: 26, weight: .semibold))
                    Text(section.subtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }

                if let notice {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(notice)
                            .font(.system(size: 12.5))
                        Spacer()
                        Button("关闭") { self.notice = nil }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                }

                switch section {
                case .general: generalContent
                case .appearance: appearanceContent
                case .shortcuts: shortcutsContent
                case .workspaces: workspacesContent
                case .storage: storageContent
                case .about: aboutContent
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.top, 36)
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Palette.canvas)
        .onChange(of: model.settingsSection) {
            notice = nil
        }
        .alert("重置应用偏好", isPresented: $confirmingReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) {
                model.resetPreferences()
                showNotice("已恢复默认应用偏好，已保存的工作区保持不变")
            }
        } message: {
            Text("外观、默认应用、启动选项与监听设置将恢复为默认值，不会删除任何工作区或磁盘文件。")
        }
        .alert("移除已保存工作区", isPresented: Binding(
            get: { pendingRemove != nil },
            set: { if !$0 { pendingRemove = nil } }
        )) {
            Button("取消", role: .cancel) { pendingRemove = nil }
            Button("移除", role: .destructive) {
                if let item = pendingRemove {
                    model.removeSaved(item.id)
                    showNotice("已从已保存列表移除「\(item.name)」，磁盘目录未受影响")
                }
                pendingRemove = nil
            }
        } message: {
            if let item = pendingRemove {
                Text("仅从 Mappo 的已保存列表中移除「\(item.name)」，不会删除或修改任何本地文件。")
            }
        }
    }

    private func showNotice(_ text: String) {
        notice = text
    }

    private var generalContent: some View {
        VStack(alignment: .leading, spacing: 26) {
            settingsGroup("打开与启动") {
                settingsRow(
                    "默认打开应用",
                    description: "新建会话草稿时默认选中的编辑器或 Agent"
                ) {
                    Picker("默认打开应用", selection: $defaultAgent) {
                        ForEach(Agent.allCases, id: \.self) { agent in
                            Text(agent.editorName).tag(agent.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                settingsRow(
                    "启动时恢复上次工作区",
                    description: "打开 Mappo 时自动定位到上一次浏览的工作区",
                    showTopDivider: true
                ) {
                    Toggle("启动时恢复上次工作区", isOn: $restoreLastWorkspace)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                settingsRow(
                    "新工作区默认视图",
                    description: "首次打开某工作区时默认进入的标签页",
                    showTopDivider: true
                ) {
                    Picker("新工作区默认视图", selection: $defaultBrowserMode) {
                        ForEach(BrowserMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
            }

            settingsGroup("变更检测") {
                settingsRow(
                    "自动监听文件变更",
                    description: "关闭后仅在点击刷新或切换回窗口时更新 Git 状态"
                ) {
                    Toggle("自动监听文件变更", isOn: Binding(
                        get: { watchChanges },
                        set: { value in
                            watchChanges = value
                            model.setWatchChanges(value)
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
        }
    }

    private var appearanceContent: some View {
        VStack(alignment: .leading, spacing: 26) {
            settingsGroup("主题与排版") {
                settingsRow(
                    "外观模式",
                    description: "跟随 macOS 外观设置，或固定为浅色、深色模式"
                ) {
                    Picker("外观模式", selection: $appearance) {
                        Text("跟随系统").tag("系统")
                        Text("浅色").tag("浅色")
                        Text("深色").tag("深色")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                settingsRow(
                    "对话正文字号",
                    description: "调整会话详情中消息与 Markdown 正文的显示大小",
                    showTopDivider: true
                ) {
                    Picker("对话正文字号", selection: $chatFontSize) {
                        Text("紧凑 (13)").tag(13.0)
                        Text("标准 (14)").tag(14.0)
                        Text("宽松 (15)").tag(15.0)
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
            }
        }
    }

    private var shortcutsContent: some View {
        let items: [(String, String, String)] = [
            ("工作区搜索", "聚焦左侧工作区搜索框", "⌘K"),
            ("打开目录", "选择本地文件夹并创建或打开工作区", "⌘O"),
            ("重新扫描", "重新探测本机 Agent 与编辑器的工作区记录", "⌘⇧R"),
            ("刷新当前工作区", "立即更新 Git 变更与当前视图内容", "⌘R"),
            ("切换一级视图", "在变更、会话、概览、文件之间切换", "⌘1 – ⌘4"),
            ("后退 / 前进", "在浏览历史或设置页返回", "⌘[ / ⌘]"),
            ("上一项 / 下一项变更", "在变更视图中快速浏览 Diff", "K / J"),
            ("复制并打开草稿", "在会话输入框内复制内容并唤起对应应用", "⌘↩"),
            ("打开设置", "进入全屏设置页面", "⌘,"),
            ("返回应用", "关闭设置页面并恢复之前的浏览位置", "Esc"),
        ]
        return settingsGroup("常用快捷键") {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                settingsRow(item.0, description: item.1, showTopDivider: index > 0) {
                    Text(item.2)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    private var workspacesContent: some View {
        VStack(alignment: .leading, spacing: 26) {
            settingsGroup("目录扫描") {
                settingsRow(
                    "本机工作区概览",
                    description: "已保存 \(model.savedCount) 个，自动探测到 \(model.detectedCount) 个"
                ) {
                    HStack(spacing: 8) {
                        Button("选择目录…", action: model.choose)
                            .buttonStyle(.bordered)
                        Button {
                            model.discover()
                            showNotice("已触发重新扫描本机工作区")
                        } label: {
                            if model.discovering {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("重新扫描")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.discovering)
                    }
                }
            }

            settingsGroup("已保存的工作区") {
                if model.saved.isEmpty {
                    HStack {
                        Text("还没有手动保存的工作区。可通过「选择目录…」或在工作区右键菜单导入。")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.vertical, 14)
                } else {
                    ForEach(Array(model.saved.enumerated()), id: \.element.id) { index, item in
                        VStack(spacing: 0) {
                            if index > 0 { Divider() }
                            HStack(spacing: 12) {
                                Image(systemName: item.roots.count > 1 ? "square.stack.3d.up" : "folder")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .lineLimit(1)
                                    Text("\(item.roots.count) 个目录 · \(item.roots.first ?? "")")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 12)
                                Button("打开") {
                                    model.open(item)
                                    model.closeSettings()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button("编辑") {
                                    model.editing = item
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button("移除") {
                                    pendingRemove = item
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                                .font(.system(size: 12.5))
                            }
                            .padding(.vertical, 12)
                        }
                    }
                }
            }
        }
    }

    private var storageContent: some View {
        let workspacesDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Mappo/Workspaces", isDirectory: true)
        return VStack(alignment: .leading, spacing: 26) {
            settingsGroup("本地只读边界") {
                settingsRow(
                    "纯本地运行",
                    description: "不发起外网请求或遥测上报，所有 Agent 会话均按需只读解析且不落盘保存正文"
                ) {
                    Text("已启用")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                }
            }

            settingsGroup("配置与状态") {
                settingsRow(
                    "多目录工作区配置目录",
                    description: workspacesDir?.path ?? "~/Library/Application Support/Mappo/Workspaces"
                ) {
                    Button("在访达中显示") {
                        guard let dir = workspacesDir else { return }
                        if FileManager.default.fileExists(atPath: dir.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([dir])
                        } else {
                            showNotice("尚未生成多目录工作区配置文件")
                        }
                    }
                    .buttonStyle(.bordered)
                }

                settingsRow(
                    "清除上次工作区记录",
                    description: "下次启动将回到工作区列表中的首项",
                    showTopDivider: true
                ) {
                    Button("清除") {
                        model.clearLastWorkspace()
                        showNotice("已清除上次打开的工作区记录")
                    }
                    .buttonStyle(.bordered)
                }

                settingsRow(
                    "重置应用偏好",
                    description: "将外观、默认应用和监听选项恢复为默认值",
                    showTopDivider: true
                ) {
                    Button("重置…", role: .destructive) {
                        confirmingReset = true
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var aboutContent: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return settingsGroup("应用信息") {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Mappo")
                        .font(.system(size: 16, weight: .semibold))
                    Text("版本 \(version) (\(build))")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
            }
            .padding(.vertical, 14)

            settingsRow(
                "定位",
                description: "本机多工具 Coding Agent 工作区与会话浏览器",
                showTopDivider: true
            ) {
                EmptyView()
            }

            settingsRow(
                "数据策略",
                description: "只读、WAL 安全访问本地 SQLite，无第三方依赖",
                showTopDivider: true
            ) {
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.bottom, 10)
            Divider()
            content()
            Divider()
        }
    }

    private func settingsRow<Control: View>(
        _ title: String,
        description: String,
        showTopDivider: Bool = false,
        @ViewBuilder control: () -> Control
    ) -> some View {
        VStack(spacing: 0) {
            if showTopDivider {
                Divider()
            }
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                    Text(description)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                control()
            }
            .padding(.vertical, 14)
        }
    }
}
