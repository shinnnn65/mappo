#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[cfg(test)]
mod bench;
mod codex;
mod files;
mod git;
mod launch;
mod library;
mod sessions;
mod watch;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    path::PathBuf,
    process::Command,
    sync::{Arc, Mutex},
};
use tauri::Manager;

#[derive(Default, Deserialize)]
#[serde(default)]
struct Input {
    op: String,
    cursor: String,
    roots: Vec<PathBuf>,
    name: String,
    agent: String,
    enabled: bool,
    workspace: String,
    root: PathBuf,
    path: String,
    group: String,
    id: String,
    zoom: Option<f64>,
}

#[derive(Deserialize, Serialize, Clone)]
struct Workspace {
    id: String,
    name: String,
    roots: Vec<PathBuf>,
    sources: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    activity: Option<String>,
    #[serde(rename = "workspaceFile")]
    workspace_file: Option<PathBuf>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    agents: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    meta: Option<Value>,
}

struct Snapshot {
    item: Workspace,
    generation: u64,
    trees: Arc<Vec<git::Tree>>,
    sessions: Vec<Value>,
}

#[derive(Default)]
struct Catalog {
    saved: Mutex<Option<Vec<Workspace>>>,
    granted: Mutex<HashSet<PathBuf>>,
    workspaces: Mutex<HashMap<String, Arc<Mutex<Snapshot>>>>,
}

impl Catalog {
    fn register(&self, workspace: &Workspace) {
        self.granted
            .lock()
            .unwrap()
            .extend(workspace.roots.iter().cloned());
        self.workspaces.lock().unwrap().insert(
            workspace.id.clone(),
            Arc::new(Mutex::new(Snapshot {
                item: workspace.clone(),
                generation: 0,
                trees: Arc::default(),
                sessions: vec![],
            })),
        );
    }
}

fn helper(app: &tauri::AppHandle, args: &[&str]) -> Result<Value, String> {
    if !cfg!(target_os = "macos") {
        return Err("自动发现与会话读取目前仅支持 macOS".into());
    }
    let script = app
        .path()
        .resource_dir()
        .map_err(|_| "无法定位资源")?
        .join("bridge/discover.py");
    let mut command = Command::new("python3");
    command.arg("-IB").arg(script).args(args);
    let (data, clipped) = git::output(command, 16 * 1024 * 1024, false)?;
    if clipped {
        return Err("扫描输出超出上限".into());
    }
    serde_json::from_slice(&data).map_err(|_| "无法解析本地扫描结果".into())
}

fn workspace_activity(app: &tauri::AppHandle, catalog: &Catalog) -> Result<Value, String> {
    if !cfg!(target_os = "macos") {
        return Ok(json!({"activity": {}, "statuses": []}));
    }
    let mut result = helper(app, &["live"])?;
    let times: HashMap<PathBuf, String> =
        serde_json::from_value(result["activity"].take()).map_err(|_| "会话时间不可用")?;
    result["activity"] = activity_by_workspace(catalog, &times);
    Ok(result)
}

fn activity_by_workspace(catalog: &Catalog, times: &HashMap<PathBuf, String>) -> Value {
    let mut owners: HashMap<PathBuf, Vec<String>> = HashMap::new();
    for (id, workspace) in catalog.workspaces.lock().unwrap().iter() {
        let snapshot = workspace.lock().unwrap();
        let trees = snapshot.trees.iter().filter(|tree| tree.error.is_empty());
        for path in snapshot
            .item
            .roots
            .iter()
            .chain(trees.map(|tree| &tree.root))
        {
            owners.entry(path.clone()).or_default().push(id.clone());
        }
    }
    // Only expose timestamps for known workspaces, matching the closest registered root.
    let mut latest: HashMap<&str, &str> = HashMap::new();
    for (path, stamp) in times {
        if let Some(ids) = path.ancestors().find_map(|root| owners.get(root)) {
            for id in ids {
                let entry = latest.entry(id).or_default();
                *entry = (*entry).max(stamp.as_str());
            }
        }
    }
    json!(latest)
}

fn execute(app: tauri::AppHandle, input: Input) -> Result<Value, String> {
    let catalog = app.state::<Catalog>();
    match input.op.as_str() {
        "generated" => {
            let dir = app
                .path()
                .data_dir()
                .map_err(|_| "无法定位配置")?
                .join("Mappo/Workspaces");
            if !dir.is_dir() {
                return Err("尚未生成多目录工作区配置文件".into());
            }
            return launch::reveal(&[dir]);
        }
        "link" => {
            let url = tauri::Url::parse(&input.path).map_err(|_| "链接不可用")?;
            if !matches!(url.scheme(), "http" | "https") {
                return Err("仅支持网页链接".into());
            }
            #[cfg(target_os = "macos")]
            let mut cmd = Command::new("/usr/bin/open");
            #[cfg(target_os = "linux")]
            let mut cmd = Command::new("xdg-open");
            #[cfg(windows)]
            let mut cmd = Command::new("explorer.exe");
            cmd.arg(url.as_str())
                .spawn()
                .map_err(|_| "无法打开浏览器")?;
            return Ok(Value::Null);
        }
        "library" | "save" | "forget" | "clearSaved" => {
            return library::update(&app, &catalog, input)
        }
        "settings" => {
            return launch::reveal(&[app.path().app_config_dir().map_err(|_| "配置目录不可用")?])
        }
        "copy" => {
            arboard::Clipboard::new()
                .and_then(|mut clipboard| clipboard.set_text(input.name))
                .map_err(|_| "无法写入剪贴板")?;
            return Ok(Value::Null);
        }
        "zoom" => {
            let raw = input.zoom.unwrap_or(1.0);
            let scale = if raw.is_finite() {
                (raw.clamp(0.8, 1.5) * 10.0).round() / 10.0
            } else {
                1.0
            };
            if let Some(window) = app.get_webview_window("main") {
                window.set_zoom(scale).map_err(|_| "缩放设置失败")?;
            }
            return Ok(json!(scale));
        }
        "watch" if !input.enabled => {
            return Ok(json!(app.state::<watch::Monitor>().set(
                app.clone(),
                String::new(),
                vec![]
            )?))
        }
        "canSend" => return Ok(json!(codex::available())),
        "hookStatus" | "configureHook" => {
            return app.state::<sessions::Monitor>().configure(&app, &input)
        }
        "activity" => return workspace_activity(&app, &catalog),
        "discover" => {
            if !cfg!(target_os = "macos") {
                return Ok(json!([]));
            }
            let workspaces: Vec<Workspace> =
                serde_json::from_value(helper(&app, &[])?).map_err(|_| "工作区信息不完整")?;
            for workspace in &workspaces {
                catalog.register(workspace);
            }
            return Ok(json!(workspaces));
        }
        "choose" => {
            let Some(roots) = rfd::FileDialog::new().pick_folders() else {
                return Ok(Value::Null);
            };
            let roots: Vec<_> = roots
                .into_iter()
                .filter_map(|p| p.canonicalize().ok())
                .collect();
            catalog
                .granted
                .lock()
                .unwrap()
                .extend(roots.iter().cloned());
            return Ok(json!(roots));
        }
        _ => {}
    }

    let workspace = catalog
        .workspaces
        .lock()
        .unwrap()
        .get(&input.workspace)
        .cloned()
        .ok_or("请重新选择工作区")?;
    let (item, trees) = {
        let snapshot = workspace.lock().unwrap();
        (snapshot.item.clone(), snapshot.trees.clone())
    };
    let mut paths = item.roots.clone();
    for tree in trees.iter().filter(|t| t.error.is_empty()) {
        if !paths.contains(&tree.root) {
            paths.push(tree.root.clone());
        }
    }
    if !input.root.as_os_str().is_empty() && !item.roots.contains(&input.root) {
        let tree = trees
            .iter()
            .find(|t| t.root == input.root && t.error.is_empty())
            .ok_or("工作树不可用")?;
        if git::common_dir(&tree.root)? != tree.repo {
            return Err("工作树已变化，请刷新".into());
        }
    }
    match input.op.as_str() {
        "watch" => {
            paths.extend(
                trees
                    .iter()
                    .filter(|t| !t.repo.as_os_str().is_empty())
                    .map(|t| t.repo.clone()),
            );
            Ok(json!(app.state::<watch::Monitor>().set(
                app.clone(),
                input.workspace,
                paths
            )?))
        }
        "remove" => {
            git::remove_missing(&trees, std::path::Path::new(&input.path))?;
            Ok(Value::Null)
        }
        "launch" => {
            let session = if input.id.is_empty() {
                None
            } else {
                Some(
                    workspace
                        .lock()
                        .unwrap()
                        .sessions
                        .iter()
                        .find(|s| s["id"] == input.id)
                        .cloned()
                        .ok_or("会话已过期")?,
                )
            };
            launch::open(&app, &item, &input, session)
        }
        "reveal" => {
            if input.id == "source" {
                return launch::reveal(&[item.workspace_file.ok_or("没有工作区文件")?]);
            }
            if input.root.as_os_str().is_empty() {
                return launch::reveal(&item.roots);
            }
            let target = if input.path.is_empty() {
                input.root
            } else {
                files::target(&input.root, &input.path)?
            };
            launch::reveal(&[target])
        }
        "status" => {
            let ticket = {
                let mut state = workspace.lock().unwrap();
                state.generation += 1;
                state.generation
            };
            let trees = git::refresh(
                &item.roots,
                &trees,
                &input.roots,
                app.state::<rayon::ThreadPool>().inner(),
            );
            let result = json!(trees);
            let mut state = workspace.lock().unwrap();
            if state.generation == ticket {
                state.trees = Arc::new(trees);
            }
            Ok(result)
        }
        "diff" => {
            let trees = workspace.lock().unwrap().trees.clone();
            let tree = trees
                .iter()
                .find(|t| t.root == input.root && t.error.is_empty())
                .ok_or("工作树已变化，请刷新")?;
            let change = tree
                .changes
                .iter()
                .find(|c| c.path == input.path && c.group == input.group)
                .ok_or("变更已过期，请刷新")?;
            Ok(json!(git::diff(tree, change)?))
        }
        "list" | "file" => {
            if !paths.contains(&input.root) {
                return Err("目录不在工作区".into());
            }
            if input.op == "list" {
                Ok(json!(files::list(&input.root, &input.path)?))
            } else {
                Ok(json!(files::read(&input.root, &input.path)?))
            }
        }
        "sessions" => {
            let mut args = vec!["sessions"];
            args.extend(paths.iter().filter_map(|p| p.to_str()));
            let result = helper(&app, &args)?;
            workspace.lock().unwrap().sessions = result.as_array().ok_or("会话列表不可用")?.clone();
            Ok(result)
        }
        "read" | "follow" | "sendTurn" | "interruptTurn" | "approveTurn" => {
            let session = workspace
                .lock()
                .unwrap()
                .sessions
                .iter()
                .find(|s| s["id"] == input.id)
                .cloned()
                .ok_or("会话不可用")?;
            if matches!(
                input.op.as_str(),
                "sendTurn" | "interruptTurn" | "approveTurn"
            ) {
                return app
                    .state::<codex::Turns>()
                    .handle(&app, &input, &session, &paths);
            }
            app.state::<sessions::Monitor>()
                .read(&app, &session, &input)
        }
        _ => Err("未知操作".into()),
    }
}

#[tauri::command]
async fn desktop(app: tauri::AppHandle, input: Input) -> Result<Value, String> {
    tauri::async_runtime::spawn_blocking(move || execute(app, input))
        .await
        .map_err(|_| "本地任务中断".to_owned())?
}

#[cfg(target_os = "macos")]
fn menu(app: &tauri::AppHandle) -> tauri::Result<tauri::menu::Menu<tauri::Wry>> {
    use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
    let menu = Menu::default(app)?;
    let items = menu.items()?;
    if let Some(application) = items.first().and_then(|item| item.as_submenu()) {
        application.insert(
            &MenuItem::with_id(app, "settings", "设置…", true, Some("Cmd+Comma"))?,
            1,
        )?;
    }
    if let Some(file) = items.get(1).and_then(|item| item.as_submenu()) {
        file.insert(
            &MenuItem::with_id(app, "open", "打开目录…", true, Some("Cmd+O"))?,
            0,
        )?;
        file.insert(
            &MenuItem::with_id(app, "scan", "重新扫描工作区", true, Some("Cmd+Shift+R"))?,
            1,
        )?;
    }
    if let Some(view) = items.get(3).and_then(|item| item.as_submenu()) {
        view.insert(&PredefinedMenuItem::separator(app)?, 0)?;
        view.insert(
            &MenuItem::with_id(app, "zoomReset", "实际大小", true, Some("Cmd+0"))?,
            0,
        )?;
        view.insert(
            &MenuItem::with_id(app, "zoomOut", "缩小", true, Some("Cmd+Minus"))?,
            0,
        )?;
        view.insert(
            &MenuItem::with_id(app, "zoomIn", "放大", true, Some("Cmd+Equal"))?,
            0,
        )?;
    }
    let nav = Submenu::new(app, "导航", true)?;
    for (id, title, key) in [
        ("changes", "变更", "Cmd+1"),
        ("sessions", "会话", "Cmd+2"),
        ("overview", "概览", "Cmd+3"),
        ("files", "文件", "Cmd+4"),
        ("search", "搜索工作区", "Cmd+K"),
        ("refresh", "刷新当前工作区", "Cmd+R"),
    ] {
        nav.append(&MenuItem::with_id(app, id, title, true, Some(key))?)?;
    }
    nav.append(&MenuItem::with_id(
        app,
        "previous",
        "上一项变更",
        true,
        None::<&str>,
    )?)?;
    nav.append(&MenuItem::with_id(
        app,
        "next",
        "下一项变更",
        true,
        None::<&str>,
    )?)?;
    menu.insert(&nav, 4)?;
    Ok(menu)
}

fn main() {
    let pool = rayon::ThreadPoolBuilder::new()
        .num_threads(3)
        .build()
        .expect("Git 线程池初始化失败");
    let builder = tauri::Builder::default();
    #[cfg(target_os = "macos")]
    let builder = builder.menu(menu).on_menu_event(|app, event| {
        use tauri::Emitter;
        let _ = app.emit("menu-action", event.id().as_ref());
    });
    builder
        .manage(Catalog::default())
        .manage(pool)
        .manage(sessions::Monitor::default())
        .manage(codex::Turns::default())
        .setup(|app| {
            #[cfg(target_os = "macos")]
            if sessions::listen(app.handle().clone()).is_err() {
                eprintln!("会话状态监听不可用");
            }
            Ok(())
        })
        .manage(watch::Monitor::default())
        .invoke_handler(tauri::generate_handler![desktop])
        .run(tauri::generate_context!())
        .expect("Mappo 启动失败");
}

#[cfg(test)]
#[test]
fn session_activity_uses_nearest_root_and_shared_members() {
    let catalog = Catalog::default();
    for (id, roots) in [
        ("parent", vec!["/demo"]),
        ("multi", vec!["/demo/ui", "/demo/api"]),
        ("single", vec!["/demo/ui"]),
    ] {
        catalog.register(&Workspace {
            id: id.into(),
            name: id.into(),
            roots: roots.into_iter().map(PathBuf::from).collect(),
            sources: vec![],
            activity: None,
            workspace_file: None,
            agents: vec![],
            meta: None,
        });
    }
    let times = HashMap::from([
        (PathBuf::from("/demo/ui/src"), "2026-01-02".into()),
        (PathBuf::from("/demo/api"), "2026-01-03".into()),
        (PathBuf::from("/demo/ui2"), "2026-01-01".into()),
        (PathBuf::from("/elsewhere"), "2026-01-04".into()),
    ]);
    assert_eq!(
        activity_by_workspace(&catalog, &times),
        json!({
            "parent":"2026-01-01", "multi":"2026-01-03", "single":"2026-01-02"
        })
    );
}
