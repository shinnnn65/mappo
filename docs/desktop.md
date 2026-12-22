# 桌面构建与性能验证

桌面主线位于 `apps/desktop/`。Swift 原型归档在分支 `swift` 和标签 `swift-prototype`。macOS 用户首次打开新版时可直接导入旧工作区和偏好。产品验收见[桌面规格](../specs/desktop.md)。

## 本地构建

从仓库根目录执行。准备 Python 3.9+、Git、Node.js 22、npm、Rust、Cargo、rustfmt 与目标平台的 Tauri 2 开发环境。macOS 使用 Xcode 命令行工具和系统 WebView，发现和会话需要可执行的 `python3`。确保 Cargo 在 PATH 中。以下命令使用本地依赖缓存，首次安装 npm 依赖时执行第一行。

```sh
npm --prefix apps/desktop ci --offline --no-audit --no-fund
python3 -B scripts/check.py desktop
CARGO_NET_OFFLINE=true npm --prefix apps/desktop run desktop -- --bundles app
open "apps/desktop/src-tauri/target/release/bundle/macos/Mappo Desktop.app"
```

后两行用于 macOS 本地签名构建与启动。其他平台使用 `npm --prefix apps/desktop run desktop` 生成对应安装包。检查脚本先调用 `prepare:desktop`，完成类型检查和前端构建，生成图标、发现桥及 zipapp，再运行界面与 Rust 测试。更新依赖时同步锁文件。缓存缺失时按项目授权准备依赖，检查脚本自身只使用离线模式。

## 性能复测

常规检查使用临时样本。下面的基准会读取本机目录，按需单独运行。

```sh
cargo test --offline --locked --release --features tauri/custom-protocol --manifest-path apps/desktop/src-tauri/Cargo.toml workspace_benchmark -- --ignored --nocapture
```

macOS 默认选取发现结果中目录最多的工作区。也可通过环境变量 `MAPPO_BENCH_ROOTS` 指定本机目录列表，按系统 PATH 分隔符连接绝对路径。基准预热两轮，再采样 30 轮，记录各目录首层枚举、全部 Git 状态和轮换查看已跟踪文件补丁的中位数与 P95。没有已跟踪变更时，Diff 显示缺样。输出仅包含计数和耗时。

桌面性能目标以 10 个根目录为基准。目录首层枚举、全部 Git 状态和单文件 Diff 的中位数分别控制在 10、500 和 50 ms 以内。发布构建还需单独观察窗口启动、点击至补丁可见、持续空闲 CPU，目标分别为 1.5 秒、100 ms 和 1% 以内。

## 迁移时的 macOS 基线

Apple Silicon 上先后运行 Rust 发布版和 Swift 优化版。两版均选取 10 个根目录的工作区，包含 13 棵可读工作树、2 条失联登记和 13 项已跟踪变更。两组各采样 30 轮，其他读取错误和截断均为零。

| 操作 | Rust 中位数 / P95 | Swift 中位数 / P95 |
| --- | ---: | ---: |
| 根目录首层枚举 | 0.35 / 0.56 ms | 3.04 / 4.19 ms |
| 全部 Git 状态 | 402.66 / 416.82 ms | 365.01 / 406.06 ms |
| 已跟踪文件 Diff | 44.04 / 45.63 ms | 31.35 / 35.79 ms |

Swift 使用两路目录读取，与三路 Git 读取并发进行。Rust 使用三路并行枚举，完成后再测三路 Git 读取。数据反映两版当前实现及调度差异。表中计时截止到本地数据返回。

在额外加入计时逻辑的 Tauri 发布构建中，从 Rust 主函数进入到界面连续两次动画帧回调约 0.64 秒，首次自动发现 118 个工作区并显示首个 Diff 约 3.18 秒，均为单次观测。模拟点击切换文件，等待新补丁节点挂载并再经过一帧，预热两次后的 30 个样本中位数 66 ms，P95 为 82 ms。另验证了 J 键切换、概览、目录切换、Markdown、设置和真实会话正文。

macOS 应用包通过本地签名校验并启动。按主进程与同期启动的三个 WebKit 进程累计 CPU 时间估算，首次 20 秒采样平均占用约 2.94%，随后 30 秒静置采样的累计时间在 0.01 秒精度下无变化。两次采样差异较大，持续空闲占用仍需复测。Windows 和 Linux 运行情况仍待验证。
