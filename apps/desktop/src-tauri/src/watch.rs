use notify::{RecommendedWatcher, RecursiveMode, Watcher};
use std::{path::PathBuf, sync::Mutex};
use tauri::{AppHandle, Emitter};

#[derive(Default)]
pub struct Monitor {
    active: Mutex<Option<RecommendedWatcher>>,
}

impl Monitor {
    pub fn set(&self, app: AppHandle, id: String, mut paths: Vec<PathBuf>) -> Result<bool, String> {
        let mut active = self.active.lock().unwrap();
        *active = None;
        if paths.is_empty() {
            return Ok(false);
        }
        let mut watcher =
            notify::recommended_watcher(move |result: notify::Result<notify::Event>| {
                let paths = match result {
                    Ok(event) if event.kind.is_access() => return,
                    Ok(event) if !event.need_rescan() => event.paths,
                    _ => vec![],
                };
                let _ = app.emit("workspace-change", (&id, paths));
            })
            .map_err(|_| "无法启动文件监听")?;
        paths.sort();
        paths.dedup();
        let mut watched: Vec<PathBuf> = vec![];
        for path in paths {
            if watched.iter().any(|p| path.starts_with(p)) || !path.is_dir() {
                continue;
            }
            watcher
                .watch(&path, RecursiveMode::Recursive)
                .map_err(|_| "无法监听部分目录，请手动刷新")?;
            watched.push(path);
        }
        *active = Some(watcher);
        Ok(!watched.is_empty())
    }
}
