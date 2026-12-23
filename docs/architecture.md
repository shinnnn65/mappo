# Mappo 工程架构

工作区、变更、会话的行为定义见[工作区规格](../specs/workspace.md)和[桌面规格](../specs/desktop.md)。[开发入口](../AGENTS.md)列出各模块的检查命令。

## 顶层布局

```text
mappo/
├── mappo                       # 根目录可执行入口（保持 ./mappo 直接运行）
├── pyproject.toml              # Python 包配置、命令行入口与 ruff 规则
├── apps/
│   ├── desktop/                # Vue 工作台、Rust 本地能力和 Python 发现桥
│   ├── cli/
│   │   └── main.py             # CLI 独立启动入口
│   └── web/                    # Web 前端应用（mappo web 托管的静态资源）
│       ├── index.html
│       ├── app.css
│       ├── app.js
│       ├── css/                # 拆分样式模块（如抽屉与会话面板 drawer.css）
│       ├── js/                 # 拆分前端模块（detail-drawer.js、sessions-panel.js）
│       └── icons/              # 品牌图标（mappo.svg）与各 Agent/编辑器图标
├── src/
│   └── mappo/
│       ├── __init__.py         # 版本常量 APP_VERSION
│       ├── __main__.py         # 支持 python3 -m mappo
│       ├── cli.py              # CLI 参数解析与命令分发
│       ├── core/               # 领域模型、只读 IO/SQLite 工具与扫描聚合引擎
│       ├── providers/          # 各 Agent、编辑器、扩展及文件系统只读适配器
│       ├── sessions/           # 按需只读跨 Agent 会话解析与上下文交接（不入库正文）
│       ├── storage/            # 每用户 SQLite 本地索引、手工关联与元数据
│       ├── query/              # 列表检索、时间解析与组合过滤
│       └── host/               # 本地 HTTP 服务、API 安全校验与前端资源加载
├── scripts/
│   ├── check.py                # 文档、核心、桌面端的本地检查
│   └── build_release.py        # 构建单文件发行包 dist/mappo.pyz
├── tests/                      # 脱敏样本与 Web/打包单元测试
├── specs/                      # 产品约束、验收场景、对应测试
├── docs/                       # 架构、构建、性能与视觉参考
└── dist/                       # 单文件发行产物
```

## 分层与依赖方向

| 层级 | 目录 | 职责 |
| --- | --- | --- |
| 桌面界面 | `apps/desktop/src/` | Vue 3 管理选择、导航和渲染，`bridge.ts` 定义本地 IPC 操作与返回类型。 |
| 桌面主进程 | `apps/desktop/src-tauri/src/` | Tauri 2 在后台执行 Rust 操作，管理工作区、监听、系统 Git、文件预览和 GUI 启动。 |
| 桌面发现桥 | `apps/desktop/bridge/discover.py` | macOS 按需调用 Python 核心发现原生工作区、列出会话和读取正文。 |
| 应用壳 | `apps/cli/`、`apps/web/` | CLI 与浏览器前端入口。`apps/web/` 直接加载原生静态资源。 |
| 命令层 | `src/mappo/cli.py` | 解析子命令与过滤参数，调用核心、索引、查询与本地 HTTP 服务。 |
| 本地托管层 | `src/mappo/host/` | 绑定 `127.0.0.1` 提供只读与变更 API、Host/Origin/Token 校验，以及源码/zipapp 双模式静态资源加载。 |
| 存储与查询层 | `src/mappo/storage/`、`src/mappo/query/` | 维护 `~/.local/state/mappo/index.sqlite` 快照、历史项目、收藏/标签/隐藏状态，以及统一的列表过滤与排序逻辑。 |
| 核心与适配器层 | `src/mappo/core/`、`src/mappo/providers/`、`src/mappo/sessions/` | 负责路径规范化、诊断原因码分类、只读 JSON/SQLite 读取、按工具拆分的只读工作区发现适配器，以及按需读取的跨 Agent 会话与交接导出（会话正文不写入 `index.sqlite`）。 |

依赖保持单向流动。`apps/cli` 与 `cli` 依赖 `host`、`storage`、`query` 和 `core`，`core/engine` 调度 `providers`，各 `providers` 仅依赖 `core` 与 `providers/registry`，`apps/web` 通过本机 HTTP API 与 `host` 通信。

## 桌面请求与数据归属

1. [workbench.ts](../apps/desktop/src/workbench.ts) 管理工作区切换、监听事件合并和导航历史。[bridge.ts](../apps/desktop/src/bridge.ts) 调用单个 Tauri 命令 `desktop`。[main.rs](../apps/desktop/src-tauri/src/main.rs) 以工作区 ID 查找已登记目录、Git 快照和会话头，统一分派到后台线程。
2. `library.rs` 用临时文件替换应用配置目录下的 `workspaces.json`。首次启动且文件缺失时，macOS 读取旧偏好文件并导入。界面偏好由 WebView 的本地存储维护。CLI 和 Web 的 `index.sqlite` 独立维护。
3. `git.rs` 按 Git 公共目录分组，用至多三个并行任务读取状态。只对选中的变更取补丁。`files.rs` 用相对目录句柄访问文件。`watch.rs` 推送文件事件，普通写入刷新受影响工作树，Git 元数据变化触发重新发现。工作区代次与预览请求序号隔离过期结果。
4. `prepare.mjs` 将发现桥与 `scripts/build_release.py` 生成的 zipapp 放进应用资源。源码基准直接用仓库的 `src/`，应用用同目录的 `mappo.pyz`。桌面端通过进程标准输出读取 JSON，无需启动 Web 服务。
5. `sessions.rs` 核对选中会话日志的文件身份与修改时间，变化时由 Python 解析新增消息和受限图片。用户在设置启用 `bridge/hooks.py` 后，事件通过本机 Unix 数据报进入桌面内存。Codex 接力由 `codex.rs` 经 App Server 恢复同一线程，校验目录、轮次并处理增量、审批及中断。
6. `launch.rs` 处理外部 GUI 和多目录工作区文件。工作区恢复、会话正文和目标选择的边界见[桌面规格](../specs/desktop.md)。构建及性能测量见[桌面开发](desktop.md)。

### 会话数据如何进入界面

- 列表仅加载会话头。状态以应用、变体、原生会话 ID 定位，按已知目录和工作树匹配工作区。Hooks、日志回读和本机续聊共用 [workbench.ts](../apps/desktop/src/workbench.ts) 的状态与过期规则。状态事件不携带正文。
- [Hooks 接收器](../apps/desktop/bridge/hooks.py) 通过本机 Unix 数据报通知界面。在 `~/.config/mappo/hooks-state.json` 原子写入至多 64 个会话的末次状态及每个监听项最近接收时间，文件权限为 0600。重启或漏收时回读，活跃状态 15 分钟、终态 2 分钟后失效，下次读写清除。每项接收时间独立于状态过期，关闭对应集成时一起清除。设置页按实际配置逐项匹配自有命令，不展示其他工具的命令。
- Cursor 打开会话时按 ID 查询元数据，再查找当前目录及其他工作区中的同 ID 日志。数据库回退仅按键读取旧消息头或首尾索引块和对应消息。后台仅在选中会话变化后有限补读，恢复可见时重新核对。
- DeepSeek Harness 会话来自 `~/.dsh/sessions` 的版本化 JSONL 日志（当前 v4 默认 zstd 压缩）。会话头从 `session_projcache` 投影缓存取得，正文按需解压并只保留来源为 `user` 的人类消息与 assistant 文本；桌面端以压缩日志的 inode、mtime 与大小组成游标。DSH 没有用户 Hooks；桌面活动状态改为读取其投影缓存（`turnBoundary.openTurnStartSeq`、`userQuestions.questions.active`）推导 running / waitingInput / completed，最近 2 分钟内有效。
- 选中会话后，[desktop.py](../src/mappo/sessions/desktop.py) 把不同来源转换成 [FeedMessage](../apps/desktop/src/bridge.ts)。文件记录用文件身份和字节位置定位，历史库用行号，纯快照只在当前窗口内编号。能读取时保留原生轮次、消息标识和回复阶段。游标可附带当前轮次，让下一次追加继承同一轮。
- [turns.ts](../apps/desktop/src/turns.ts) 处理发送、流式增量、审批及停止。可见时按帧合并增量，完整消息覆盖同一条的增量。[feed.ts](../apps/desktop/src/feed.ts) 按轮次和消息标识对齐历史，缺标识时仅在发送前的记录之后顺序匹配。[useConversation.ts](../apps/desktop/src/useConversation.ts) 隔离不同选择的异步结果，写入尚未完成时临时保留当前页的回复。
- [Sessions.vue](../apps/desktop/src/Sessions.vue) 组合 [会话列表](../apps/desktop/src/SessionList.vue)、[信息流](../apps/desktop/src/ConversationFeed.vue) 和 [输入组件](../apps/desktop/src/ChatComposer.vue)。详情头负责复制上下文菜单、打开原会话等会话级动作；输入组件只接收能力、状态和草稿并发出发送、审批、中断和占用后接力事件。新增来源须分别核实打开原会话和直接发送能力，不能从可读历史推断写入权限。

## Web 资源双模式加载

- **源码运行模式** `mappo.host.assets.load_asset` 直接读取仓库顶层 `apps/web/`，修改页面或样式后刷新浏览器即可生效，无需构建步骤。
- **单文件发行模式** `scripts/build_release.py` 将 `src/mappo/` 与 `apps/web/` 打包进 `dist/mappo.pyz`（资源位于归档内 `mappo/_web_assets/`），运行时通过 `pkgutil.get_data` 直接从归档内读取，复制到仓库外部目录仍可独立运行 `mappo web`。

## 新增 Agent 适配器方式

1. 在 `src/mappo/providers/registry.py` 的 `PRODUCTS`（以及需要时的 `EDITORS`、`EXTENSIONS` 或 `LIMITS`）登记工具标识与本地数据位置。
2. 在 `src/mappo/providers/` 新增或更新对应只读适配器模块，通过 `Inventory.add` 写入记录并保留来源与活动时间证据。
3. 在 `src/mappo/providers/__init__.py` 导出并在 `src/mappo/core/engine.py` 接入调度。
4. 在 `tests/test_scanner.py` 添加脱敏临时目录测试用例。
