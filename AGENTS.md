# Mappo 开发入口

Mappo 在本机统一组织多目录工作区、审查各工作树的变更、阅读会话并回到原 GUI。桌面主线为 Tauri 2 + Rust + Vue 3。CLI、Web、Agent Skill 共用 Python 核心。项目以中文为主。

## 接手任务

1. 核对用户目标、当前分支与已有修改，运行 `git status --short --branch`、`git log -3 --oneline`。沿用户实际入口定位代码，保留其他人的工作。
2. 按表读取相关规格和[工程架构](docs/architecture.md)。用场景编号定位可观察行为、数据边界和验收方法。范围跨模块时跟到调用方和存储层。
3. 修复缺陷先复现，已有用例漏掉时补回归。新增或改变行为时，在对应规格中同步场景、预期和验证入口。重构沿用原验收条件。讨论稿和执行记录留在会话里。
4. 执行对应检查并走查受影响的实际入口。交付时给出变更、验证证据与尚未实测的场景。跨 Agent 接手时附分支、提交或未提交范围和复现命令。

## 任务路由

| 用户场景 | 规格 | 优先查看 | 检查范围 |
| --- | --- | --- | --- |
| 目录身份、导入、合并、偏好迁移 | [WS](specs/workspace.md) | `apps/desktop/bridge/`、`src-tauri/src/library.rs`、`src/workbench.ts` | desktop |
| 工作树、Diff、监听、文件、安全预览 | [GIT / FILE](specs/desktop.md) | 桌面 `git.rs`、`watch.rs`、`files.rs`、`Changes.vue`、`Preview.vue` | desktop |
| 导航、视觉、设置、会话接力和 GUI 启动 | [UI / CHAT / OPEN](specs/desktop.md) | 桌面 `src/`、`bridge.ts`、`src-tauri/src/main.rs`、`launch.rs` | desktop |
| 扫描、适配器、会话解析、跨端字段 | [SCAN / SESSION](specs/core.md) 和 [WS](specs/workspace.md) | `src/mappo/{core,providers,sessions}/`、桌面发现桥 | all |
| CLI、索引、Web、清理、单文件分发 | [WEB / CLEAN / DIST](specs/core.md) | `src/mappo/{cli.py,storage,host}/`、`apps/web/`、`scripts/build_release.py` | core |
| 文档与规格 | 以上对应场景 | 双语 README、`docs/`、`specs/`、`skills/mappo/SKILL.md` | docs |

## 工程约束

- `src/mappo/` 仅用 Python 3.9+ 标准库。`apps/web/` 使用原生 HTML、CSS、JS，无构建步骤，只通过本地 HTTP JSON 与 `host/web_server.py` 通信。同时支持 `./mappo` 和 `dist/mappo.pyz`。
- `core/` 与 `providers/` 禁止依赖 `host/` 或 `storage/`。Provider 业务依赖限于 `core/` 和 `providers/registry.py`。新增适配器按[注册步骤](docs/architecture.md)接入，并在 `tests/test_scanner.py` 添加临时样本。
- 桌面依赖限定在 `apps/desktop/`，同步 npm 与 Cargo 锁文件。界面经 `bridge.ts` 调用 Rust，在主进程核验目标、限制 IO 和子进程，异步返回时核对当前选择。交互与性能检查见[桌面开发](docs/desktop.md)。
- 第三方数据库统一走 `mappo.core.io.query()`，只读且 WAL 安全，禁止留下 WAL/SHM。会话正文按需加载，严禁写入 `index.sqlite` 或日志。应用和测试禁止外网请求及遥测。
- Web 仅监听 `127.0.0.1`，变更接口必须经 `_check_mutation_guard()` 校验 Host、Origin 与单次会话令牌。新增 Web 资源须注册路由、打入 `mappo/_web_assets/`，在 `tests/test_web.py` 验证源码和 zipapp 两种模式。
- 清理前按类型调用 `validate_artifact_target` 或 `validate_project_trash_target`，拒绝软链接、主目录、系统路径和白名单外目标。只允许 `move_to_trash`，严禁 `rm -rf`。
- 测试使用隔离临时目录与脱敏 fixture。代码、文档、测试和截图禁止出现内部工具、内网域名、个人用户名和专有仓库。私有工具只放本机 `~/.config/mappo/custom_tools.json` 或 `MAPPO_CUSTOM_TOOLS`。
- 命令、参数或支持工具变化时同步 [README](README.md)、[英文版](README.en.md) 和 [Mappo Skill](skills/mappo/SKILL.md)。

## 验证与交付

从仓库根目录运行 `python3 -B scripts/check.py <范围>`，省略范围执行全量。追加 `--plan` 可先查看命令。依赖准备和性能复测见[桌面开发](docs/desktop.md)。

| 范围 | 执行内容 |
| --- | --- |
| docs | Markdown 本地链接与截图路径 |
| core | docs、全量 Python 单测、Web JS 语法、构建并运行 zipapp |
| desktop | docs、全量 Python 单测、桌面类型检查与资源准备、Vue 回归、Rust 格式和离线测试 |
| all | core 和 desktop。跨端、共享资源、锁文件及验证脚本改动使用此范围 |

提交前检查 `git diff --cached --check` 和暂存文件，排除构建产物、本机数据库及无关改动。使用 `feat:`、`fix:`、`docs:`、`refactor:`、`test:` 等聚焦提交。按用户授权提交或推送，推送后核对远端引用。
