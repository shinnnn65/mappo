use crate::{Catalog, Input, Workspace};
use serde_json::{json, Value};
use std::{
    fs,
    path::{Path, PathBuf},
};
use tauri::Manager;

fn location(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    let dir = app
        .path()
        .app_config_dir()
        .map_err(|_| "无法定位设置目录")?;
    fs::create_dir_all(&dir).map_err(|_| "无法创建设置目录")?;
    Ok(dir.join("workspaces.json"))
}

#[cfg(target_os = "macos")]
fn legacy(app: &tauri::AppHandle) -> Result<(Vec<Workspace>, Value), String> {
    let path = app
        .path()
        .home_dir()
        .map_err(|_| "无法读取主目录")?
        .join("Library/Preferences/app.mappo.local.plist");
    read_legacy(&path)
}

#[cfg(target_os = "macos")]
fn read_legacy(path: &Path) -> Result<(Vec<Workspace>, Value), String> {
    if !path.exists() {
        return Ok((Vec::new(), Value::Null));
    }
    let prefs = plist::Value::from_file(path).map_err(|_| "无法读取原生版偏好")?;
    let prefs = prefs.as_dictionary().ok_or("无法解析原生版设置")?;
    let mut saved: Vec<Workspace> = match prefs.get("workspaces").and_then(plist::Value::as_data) {
        Some(bytes) => serde_json::from_slice(bytes).map_err(|_| "原生工作区记录无法解析")?,
        None => vec![],
    };
    saved.retain(|item| !item.roots.is_empty() && item.roots.iter().all(|p| p.is_absolute()));
    let mut settings = json!({});
    for key in [
        "appearance",
        "defaultAgent",
        "defaultBrowserMode",
        "restoreLastWorkspace",
        "watchChanges",
        "chatFontSize",
        "lastWorkspace",
    ] {
        if let Some(value) = prefs.get(key) {
            settings[key] = json!(value);
        }
    }
    Ok((saved, settings))
}

fn save(path: &Path, items: &[Workspace]) -> Result<(), String> {
    let mut file =
        tempfile::NamedTempFile::new_in(path.parent().unwrap()).map_err(|_| "无法写入配置目录")?;
    serde_json::to_writer(file.as_file_mut(), items).map_err(|_| "工作区写入失败")?;
    file.persist(path).map_err(|_| "工作区保存失败")?;
    Ok(())
}

pub fn update(app: &tauri::AppHandle, catalog: &Catalog, input: Input) -> Result<Value, String> {
    let path = location(app)?;
    let mut records = catalog.saved.lock().unwrap();
    if input.op == "library" {
        let (items, prefs): (Vec<Workspace>, Value) = match fs::read(&path) {
            Ok(data) => (
                serde_json::from_slice(&data).map_err(|_| "工作区配置无法解析")?,
                Value::Null,
            ),
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => {
                #[cfg(target_os = "macos")]
                let result = legacy(app)?;
                #[cfg(not(target_os = "macos"))]
                let result = (Vec::new(), Value::Null);
                save(&path, &result.0)?;
                result
            }
            Err(_) => return Err("读取工作区配置失败".into()),
        };
        for item in &items {
            catalog.register(item);
        }
        let result = json!({"items":items, "prefs":prefs, "location":path});
        *records = Some(items);
        return Ok(result);
    }
    let mut items = records.as_ref().ok_or("请先加载工作区配置")?.clone();
    if input.op == "clearSaved" {
        {
            let mut registered = catalog.workspaces.lock().unwrap();
            for item in &items {
                registered.remove(&item.id);
            }
        }
        items.clear();
        save(&path, &items)?;
        let result = json!(items);
        *records = Some(items);
        return Ok(result);
    }
    if !input.id.is_empty() {
        let index = items
            .iter()
            .position(|w| w.id == input.id)
            .ok_or("工作区已移除")?;
        items.remove(index);
    }
    if input.op == "save" {
        let name = input.name.trim();
        if name.is_empty() || input.roots.is_empty() {
            return Err("请输入名称并选择目录".into());
        }
        let mut roots = vec![];
        let granted = catalog.granted.lock().unwrap();
        for root in input.roots {
            if !granted.contains(&root) {
                return Err("请重新选择目录".into());
            }
            if !roots.contains(&root) {
                roots.push(root);
            }
        }
        let id = if input.id.is_empty() {
            uuid::Uuid::new_v4().to_string()
        } else {
            input.id.clone()
        };
        items.insert(
            0,
            Workspace {
                id,
                name: name.to_owned(),
                roots,
                sources: vec!["已保存".into()],
                activity: None,
                workspace_file: None,
                agents: vec![],
                meta: None,
            },
        );
    }
    save(&path, &items)?;
    if input.op == "save" {
        catalog.register(&items[0]);
    } else {
        catalog.workspaces.lock().unwrap().remove(&input.id);
    }
    let result = json!(items);
    *records = Some(items);
    Ok(result)
}

#[cfg(all(test, target_os = "macos"))]
mod tests {
    use super::*;

    #[test]
    fn import_swift_workspace_and_settings() {
        let temp = tempfile::tempdir().unwrap();
        let input = temp.path().join("preferences.plist");
        let original = json!([{"id":"demo","name":"Sample","roots":["/sample/web","/sample/api"],"sources":["已保存"]}]);
        let mut prefs = plist::Dictionary::new();
        prefs.insert(
            "workspaces".into(),
            plist::Value::Data(original.to_string().into_bytes()),
        );
        prefs.insert("lastWorkspace".into(), "demo".into());
        prefs.insert("chatFontSize".into(), 15.0.into());
        prefs.insert("watchChanges".into(), false.into());
        plist::Value::Dictionary(prefs)
            .to_file_binary(&input)
            .unwrap();
        let (items, settings) = read_legacy(&input).unwrap();
        assert_eq!(settings["lastWorkspace"], "demo");
        assert_eq!(settings["chatFontSize"], 15.0);
        assert_eq!(settings["watchChanges"], false);
        let output = temp.path().join("workspaces.json");
        save(&output, &items).unwrap();
        let stored: Value = serde_json::from_slice(&fs::read(output).unwrap()).unwrap();
        assert_eq!(stored[0]["roots"], original[0]["roots"]);
        assert_eq!(stored[0]["id"], original[0]["id"]);
    }
}
