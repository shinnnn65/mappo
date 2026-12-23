<p align="center">
  <img src="apps/web/icons/mappo.svg" alt="Mappo" width="64" height="64">
</p>

<h1 align="center">Mappo</h1>

<p align="center">
  <strong>macOS Coding Agent 与 IDE 本地工作区地图、跨 Agent 会话交接、一键启动器与安全空间瘦身工具。</strong>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-first-111111?style=flat-square" alt="macOS">
  <img src="https://img.shields.io/badge/Python-3.9%2B%20纯标准库-3776AB?style=flat-square" alt="Python 3.9+">
  <img src="https://img.shields.io/badge/零依赖-单文件%20.pyz-1D8348?style=flat-square" alt="零依赖">
  <img src="https://img.shields.io/badge/License-MIT-0071E3?style=flat-square" alt="MIT License">
</p>

---

**Mappo** 在 macOS 上统一盘点本机 Coding Agent、编辑器和扩展使用过的所有项目工作区。提供轻快的本地 Web UI、面向 AI Agent 的 `--json` CLI、按项目内最近活跃工具一键打开，以及面向沉睡依赖产物、同仓库多副本与临时沙箱的**废纸篓安全清理**。

<p align="center">
  <img src="docs/screenshots/projects-overview.png" alt="Mappo 项目总览与多工具启动器" width="100%">
</p>

## 为什么做 Mappo？

高频使用多个 AI 编程工具后，项目很快会散落在 **5～8 个 Agent/IDE**、多份本地 clone、Git worktree 与临时沙箱里：

- **一张跨工具的本机项目地图**：统一聚合 Codex、Cursor、Claude Code、Antigravity（桌面端 / IDE / CLI）、CodeBuddy CN、WorkBuddy、DeepSeek Harness、VS Code、Trae 及编辑器扩展，按每个项目真实的 `last_activity` 将最近活跃的工具排在最前面。
- **只读跨 Agent 会话交接**：按需读取 **Codex、Antigravity、Cursor、CodeBuddy、DeepSeek Harness** 的本地会话，直接粘贴 `codex://threads/...`、`codex resume ...`、`conversation://...` 或 `<agent>:<id>` 即可生成去噪后的 Markdown / JSON 上下文（原生摘要、最近对话、改动文件与实时 Git 状态），不修改任何第三方工具数据库。
- **安全瘦身，绝不 `rm -rf`**：按需扫描可 100% 重建的依赖与构建产物（`node_modules`、`.venv`、`target`、`.next`、带清单守卫的 `dist`/`build`），自动聚合同一 Git 远端的多份本地副本，删除整目录前现场做一次 Git 安全兜底检查，所有清理均移入 **macOS 废纸篓**（可在访达还原）。
- **零依赖单文件 CLI + Agent Skills**：仅依赖 Python 3.9+ 标准库，可打包为单文件 `mappo.pyz`，并自带 [`skills/mappo/SKILL.md`](skills/mappo/SKILL.md)（以及配套项目价值体检 Skill [`skills/project-value-audit/SKILL.md`](skills/project-value-audit/SKILL.md)），让任意 Coding Agent 都能查询你的本机工作区并无缝接续其他 Agent 的会话。

---

## 界面预览

<table>
  <thead>
    <tr>
      <th width="30%" align="left">功能</th>
      <th width="70%" align="left">界面截图</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top">
        <strong>右侧宽版抽屉与折叠启动栏</strong><br><br>
        折叠头像式多工具启动器、独立的终端 / 访达 / 仓库入口，以及最近跨工具会话快捷交接。
      </td>
      <td>
        <img src="docs/screenshots/project-drawer.png" alt="Mappo 右侧宽版抽屉与折叠启动栏" width="100%">
      </td>
    </tr>
    <tr>
      <td valign="top">
        <strong>跨 Agent 会话交接</strong><br><br>
        按需读取 Codex / Antigravity / Cursor / CodeBuddy / DeepSeek Harness 会话，支持按工具筛选与一键复制上下文或短指令。
      </td>
      <td>
        <img src="docs/screenshots/session-handoff.png" alt="Mappo 跨 Agent 会话交接" width="100%">
      </td>
    </tr>
    <tr>
      <td valign="top">
        <strong>整理与空间瘦身</strong><br><br>
        流式体检可重建依赖、同仓库多副本与临时沙箱，全部可还原移入 macOS 废纸篓。
      </td>
      <td>
        <img src="docs/screenshots/organize-hygiene.png" alt="Mappo 整理与空间瘦身" width="100%">
      </td>
    </tr>
  </tbody>
</table>

---

## 支持的工具

| 工具 | 只读本地证据 | 一键打开 |
| --- | --- | --- |
| **Codex** | `state_*.sqlite`（`projects`、`project_roots`、`threads.cwd`），旧版回退桌面 JSON | `Codex.app` / `ChatGPT.app`（`com.openai.codex`） |
| **Cursor** | `workspaceStorage`、`recentlyOpenedPathsList`、多根工作区与编辑 `History` | `Cursor.app` / `cursor` |
| **Claude Code / Desktop** | `.claude.json` 项目登记与 `history.jsonl` | `Claude.app` |
| **Antigravity** | `~/.gemini/config/projects/*.json`、桌面/IDE/CLI 会话摘要库与 `Antigravity IDE` workspaceStorage | `Antigravity IDE.app` / `Antigravity.app` |
| **CodeBuddy CN / CLI** | `workspaceStorage`、最近列表、`codebuddy-sessions.vscdb` 与限长会话首尾事件 | `CodeBuddy CN.app` / `codebuddy` |
| **WorkBuddy** | `workbuddy.db`（`workspaces`、`sessions.cwd`）与桌面 `sessions.json` | `WorkBuddy.app` |
| **DeepSeek Harness** | `workspace.json` 工作区登记、会话投影缓存与 `sessions/*/session.v4.jsonl.zstd` 日志 | `DeepSeek Harness.app` |
| **VS Code / Trae / Trae CN** | `workspaceStorage`、`recentlyOpenedPathsList`、多根配置与编辑 `History` | `Visual Studio Code.app` / `Trae.app` / `Trae CN.app` |
| **编辑器扩展** | 读取宿主编辑器工作区数据库状态键（GitHub Copilot、Continue、Stagewise、CodeGeeX、Pencil） | 通过宿主编辑器 |
| **自定义本地工具** | 可选 `~/.config/mappo/custom_tools.json` 扩展私有/内部工具 | — |

---

## 快速开始

需要 **macOS** 与 **Python 3.9+**（纯标准库，无需 `pip install`）。

### 方式一：安装单文件 `mappo.pyz`

从 [GitHub Releases](https://github.com/shinnnn65/mappo/releases) 下载（或自行构建）：

```sh
mkdir -p ~/.local/bin
curl -fsSL https://github.com/shinnnn65/mappo/releases/latest/download/mappo.pyz -o ~/.local/bin/mappo
chmod 755 ~/.local/bin/mappo

mappo --version
mappo scan
mappo web
```

### 方式二：从源码运行

```sh
git clone https://github.com/shinnnn65/mappo.git
cd mappo
./mappo scan
./mappo web
```

随时打包单文件发行包：

```sh
python3 -B scripts/build_release.py dist/mappo.pyz
```

---

## 作为 Agent Skill 接入

仓库内置标准 Agent Skill 文件 [`skills/mappo/SKILL.md`](skills/mappo/SKILL.md)，可直接接入 **Claude Code**、**Codex**、**Cursor**、**Antigravity** 或个人 Agent Harness。

安装 `mappo` 并加载 Skill 后，Agent 即可安全响应这类请求：
- “总结我这周在 Codex、Cursor、Claude 里动过哪些项目” → `mappo projects --recent --since 7d --json`
- “本机 `edge-gateway` 放在哪几个目录，各自在什么分支？” → `mappo projects --name edge-gateway --json`
- “体检一下哪些沉睡项目的 `node_modules` 或沙箱最占硬盘” → `mappo hygiene --json`
- “用最近用过的工具打开 `mappo`” → `mappo open mappo`
- “接着 `codex://threads/01a2170d-...` 或 `cd '...' && codex resume ...` 往下做” → `mappo handoff "<ref>" --turns 6`

仓库另附可选配套 Skill [`skills/project-value-audit/SKILL.md`](skills/project-value-audit/SKILL.md)，可结合 `mappo projects` 与 `mappo hygiene` 对本地个人项目做去情绪化的多维价值审计。

该 Skill 默认严格**只读**，不会静默下载二进制，也不会执行 `rm -rf`。

---

## CLI 常用命令

CLI 查询默认按需扫描本机来源，无需打开 Web 页面。加 `--indexed` 会读取上次保存的快照。需要连续查询同一份新快照时，先运行 `mappo scan`，再用相同的 `--agent` 和 `--path` 范围查询。

```sh
# 扫描并刷新本地索引（~/.local/state/mappo/index.sqlite）
mappo scan
mappo scan --json

# 检索工具、项目与工作区
mappo agents
mappo projects --recent --since 7d
mappo projects --agent cursor --name gateway --json
mappo workspaces --agent codex --recent
mappo inspect <列表中的ID>

# 一键打开（默认 auto 优先选用该项目最近活跃的编辑器或桌面 Agent）
mappo open <项目ID或名称>
mappo open <项目ID或名称> --with cursor
mappo open <项目ID或名称> --with codex
mappo open <项目ID或名称> --with terminal
mappo open <项目ID或名称> --with remote
mappo open <项目ID或名称> --dry-run --json

# 跨 Agent 会话查询与只读交接（Codex / Antigravity / Cursor / CodeBuddy / DeepSeek Harness）
mappo sessions --limit 15
mappo sessions --project my-app --json
mappo handoff "codex://threads/01a2170d-4a3f-7893-80a8-73f1ab793f8a" --turns 6
mappo handoff "cd '/path/to/repo' && codex resume 01a2170d-..." --json
mappo handoff cursor:a67d881f | pbcopy

# 只读空间体检与多副本报告
mappo hygiene
mappo hygiene --json

# 本地元数据管理（与 Web UI 共用索引）
mappo star <项目ID>
mappo tag <项目ID> 核心 后端
mappo hide <项目ID>
mappo link <旧项目ID> <新项目ID>

# 查看权限受限或缺失来源诊断
mappo doctor

# 启动本地 Web UI（http://127.0.0.1:4318）
mappo web
mappo web --port 4318 --no-open
```

---

## 本地 Web UI（`mappo web`）

- **项目视图**：按「今天 / 近 7 天 / 近 30 天 / 30 天以上未动」时间分层展示，自动标出 `N 份副本` 与大体积依赖提示；右侧宽版弹出蒙版抽屉按「概览 / 会话交接 / 来源与关联」分层，顶部提供折叠头像式多工具启动栏与独立的终端/访达/仓库入口。
- **项目置顶**：点击本地项目名称旁的图钉，可在卡片、列表或详情中切换置顶。符合当前筛选条件的置顶项目集中显示在顶部，状态保存在本机索引中。
- **Git 工作树**：项目详情的「工作树」标签页列出本地仓库登记的工作树。选中工作树后抽屉会加宽，可按文件只读查看未暂存、已暂存和未跟踪改动。也可以复制工作树路径或在访达中打开。
- **最近活动**：取各工具可读的项目、编辑和会话活动时间中的最新值。Cursor 多根工作区的会话优先归属会话关联的仓库，缺少该信息时使用工作区的首个根目录。
- **自动刷新**：页面可见时每分钟重新扫描本机项目索引，切回页面时如已到期会立即扫描。也可以点击顶部刷新按钮或按 `R` 立即扫描。
- **跨 Agent 会话交接**：项目抽屉内按需加载该项目在 Codex、Antigravity、Cursor、CodeBuddy、DeepSeek Harness 下的最近会话，支持按工具筛选与一键「复制上下文」（Markdown 粘贴即续聊）或「复制指令」（一句话发给已装 Mappo Skill 的 Agent）。
- **Agent 视图**：区分 Coding Agent、编辑器与编辑器扩展（含宿主编辑器归属），折叠暂无记录的工具。
- **整理视图（Hygiene）**：后台渐进式扫描可重建依赖（`node_modules`、`.venv`、`target`、`.next`、带构建清单校验的 `dist`/`build`），聚合「同仓库多副本」与「临时沙箱」。移入废纸篓前按需跑一次 Git 安全检查（未提交改动、未跟踪文件、未推送提交、stash、无远端仓库、本地 `.env`），有风险时提供「改走仅清依赖」安全退路。
- **快捷键**：`/` 或 `Cmd+K` 搜索、`↑`/`↓` 选择、`Enter` 看详情、`E` 用默认工具打开、`T` 终端、`O` 访达、`S` 收藏、`R` 重新扫描、`Esc` 关闭。

---

## 隐私、安全与设计原则

- **纯本地零上报**：不连任何外部服务，仅以当前账号只读访问已知本地元数据，无需 `sudo` 或完全磁盘访问权限。
- **对话正文绝不入库**：`index.sqlite` 只存工作区路径与元数据；会话记录仅在你执行 `mappo handoff` 或在 Web UI 预览/复制时按需只读原文件。
- **SQLite WAL 只读安全**：不会在第三方应用目录里创建 `-wal`/`-shm` 副文件，遇数据库写入锁定自动重试。
- **仅限本机访问**：Web 服务仅绑定 `127.0.0.1`，所有变更接口严格校验 `Host`、`Origin` 与一次性会话令牌。
- **可还原的废纸篓清理**：白名单校验路径，拒绝符号链接、非依赖目录与系统/主目录，通过 macOS 原生废纸篓（`/usr/bin/trash`）移动而非 `rm -rf`。

---

## 自定义本地工具配置（可选）

如需在本机额外识别未内置的私有或内部扩展/工具，可在 `~/.config/mappo/custom_tools.json`（或环境变量 `MAPPO_CUSTOM_TOOLS`）添加：

```json
{
  "extensions": {
    "my-ext": {
      "name": "My Extension",
      "extension_id": "publisher.my-extension",
      "data_dir": ".my-extension"
    }
  },
  "products": {
    "my-agent": {
      "name": "My Agent",
      "data_dir": ".my-agent",
      "limit": "仅探测本地目录，暂未解析项目索引"
    }
  }
}
```

---

## 开发与测试

### 跨平台桌面工作台

桌面工作台使用 Tauri 2、Rust 和 Vue 3，位于 `apps/desktop/`。macOS 支持自动发现和会话读取，可在首次启动时导入 Swift 版的工作区和偏好。Windows 和 Linux 可从手动选择目录开始，尚待实机验证。

从侧栏导入、合并和保存多目录工作区。默认「变更」按仓库和工作树展示未提交的 Diff，用 J / K 切换。「会话」可按目录查看 Cursor、Codex、Antigravity 和 DeepSeek Harness 的本机历史，复制上下文或交给其他应用。DeepSeek Harness 的运行状态直接读取它自己的会话投影缓存（没有 Hooks 注入）。「概览」列出当前分支，「文件」每次浏览一个目录。Cursor 和 Antigravity IDE 可通过已有或新生成的工作区文件打开多个目录，Codex 从中选择一个目录。

会话详情可预览本地图片并跟随日志更新。macOS 的「设置 → 工作区」会列出 Mappo 可扫描的 Agent 及其会话、续聊与 Hooks 能力；「设置 → Agent Hooks」按应用添加或移除状态 Hooks，展开可查看配置路径、Mappo 监听的事件及最近接收时间。Codex 需要在原应用中审核信任。Hooks 仅传递状态元数据，正文按需读取本地记录。关闭集成或展开后选择「移除注入」都会从对应应用的配置文件中删除 Mappo 写入的条目（保留其他 Hooks）并清除本机状态快照和事件接收时间。

可直接对话的 Codex 会话显示对话框，通过本机 App Server 发送、查看增量回复、审批和中断。其他会话保留复制上下文和应用接力。请等原应用释放会话后再接力。若提示占用，可复制草稿并打开原会话，或在释放后重试。

### Agent 开发与验证

从 [AGENTS.md](AGENTS.md) 按任务找到[工作区](specs/workspace.md)、[桌面](specs/desktop.md)或[核心规格](specs/core.md)，依照其中的验收场景开发。工程分层见[架构](docs/architecture.md)，依赖、应用打包和性能验证见[桌面开发](docs/desktop.md)。

在仓库根目录运行以下命令。仅涉及文档、核心或桌面时可分别指定 `docs`、`core`、`desktop`。

```sh
python3 -B scripts/check.py --plan
python3 -B scripts/check.py
```

## 许可证

采用 [MIT License](LICENSE) 开源。个人自用起家，按需维护，欢迎提交 Bug 修复与只读工具适配器 PR。
