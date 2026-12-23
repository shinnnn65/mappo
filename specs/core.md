# 发现、会话与本地服务

CLI、Web、桌面发现桥共享 Python 核心。目录身份和桌面工作区的对应关系见[工作区规格](workspace.md)。所有外部数据源均按只读处理。验收使用临时目录、脱敏记录与本地 Git 仓库。

| 编号 | 场景 | 验收条件 | 回归入口 |
| --- | --- | --- | --- |
| SCAN-01 | 多款工具指向同一路径，一个原生工作区含多个根，另有损坏配置 | 目录聚合保留来源、活动时间与证据。区分原生登记、推断目录与托管沙箱。单个来源异常返回诊断，其他结果可用 | [扫描测试](../tests/test_scanner.py) 的多来源、multi-root 和权限用例 |
| SCAN-02 | 第三方 SQLite 正在写入或被锁定 | 统一调用 `mappo.core.io.query()`，只读、WAL 安全，不在工具目录新增 WAL/SHM 文件，忙时可重试 | `test_sqlite_busy_then_retry` |
| SESSION-01 | 列表查询、指定 ID 阅读、复制交接、刷新索引 | 列表只含元数据。按需读取正文，返回真实覆盖度与限制。正文、草稿不进入索引、工作区配置、日志或遥测 | [会话测试](../tests/test_sessions.py) 的列表、交接、CLI 与桌面桥 |
| SESSION-02 | 桌面会话 JSONL 窗口和图片 | 按选中的会话解析，单次最多读取文件尾部 24 MiB，最多 100 条、每条 12,000 字，内嵌附件传输共 10 MiB。增量依据文件身份、偏移与边界校验。相同日志记录的全量和增量读取使用相同标识，并保留可用的轮次、消息 ID 与回复阶段。桌面专用图片和游标只在内存传输 | [桌面会话测试](../tests/test_desktop_sessions.py) |
| SESSION-03 | Cursor 多根工作区、空白会话和分块历史 | 仅在无更新时间、无已知日志且元数据明确表明无消息时跳过空会话。打开时按 ID 查询，允许跨项目目录查找同 ID 的日志。缺少可读日志时兼容旧消息头与分块索引，按键读取首块及最后两块中的至多 80 个消息对象。未知格式或缺失回复不补造正文 | [Cursor 历史回归](../tests/test_desktop_sessions.py) |
| SESSION-04 | 读取 DeepSeek Harness 的 v4 会话 | 列表从 `~/.dsh/sessions` 的版本化 JSONL 与 `session_projcache` 取标题、目录与时间；正文按需解压，只保留 `source.kind=user` 的人类消息和 assistant 文本，忽略注入上下文、推理与工具调用。压缩日志优先用 Python 标准库/可选 zstd 模块或 `zstd` CLI 解码，缺失时返回 `meta_only` 与限制说明。桌面以压缩日志的 inode、mtime 与大小组成游标，未变化时复用；运行状态直接读取投影缓存的 `turnBoundary.openTurnStartSeq` 与 `userQuestions.questions.active`（最近 2 分钟有效），不使用 Hook 注入。 | [会话测试](../tests/test_sessions.py) 的 `test_dsh_session_list_and_handoff`，[桌面会话测试](../tests/test_desktop_sessions.py) 的 `test_dsh_window_keeps_messages_and_uses_file_cursor` |
| WEB-01 | 非本机 Host、异源或缺少令牌的变更请求，同时请求扫描 | 仅绑定 `127.0.0.1`。POST/PATCH/DELETE 统一执行 `_check_mutation_guard()`，校验 Host、Origin 和单次会话 X-Mappo-Token。重叠扫描合并 | `test_web_server_api_security_open_and_singleflight` |
| WEB-02 | 请求未登记或仓库归属变化的工作树 | 仅访问已登记、仍可用且 common dir 匹配的工作树。Git 补丁按文件取回，禁用外部 diff 和 textconv | `test_worktrees_are_discovered_and_opened_from_project_overview` |
| CLEAN-01 | 清理构建产物、项目目录、软链接或受保护路径 | 按目标类型执行 `validate_artifact_target` 或 `validate_project_trash_target`。拒绝越界、软链接、受保护目录及无法确认的产物。整目录先检查 Git 风险，最终只经 `move_to_trash` | `test_hygiene_scan_duplicates_git_safety_and_safe_trash` |
| DIST-01 | 从源码和独立 zipapp 分别打开 Web、加载新增静态资源 | 路由和资源在两种模式均可用，zipapp 可脱离源码目录运行 | [Web 与打包测试](../tests/test_web.py) 的 assets、zipapp 用例 |

新增工具的注册、调度和样本位置见[工程架构](../docs/architecture.md)。私有工具只由本机 `~/.config/mappo/custom_tools.json` 或 `MAPPO_CUSTOM_TOOLS` 提供。
