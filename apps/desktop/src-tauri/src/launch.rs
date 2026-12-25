use crate::{git, Input, Workspace};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
    process::Command,
};
use tauri::Manager;

fn matches_workspace(path: &Path, roots: &[PathBuf]) -> Option<()> {
    let meta = path.symlink_metadata().ok()?;
    if !meta.is_file() || meta.len() > 4 * 1024 * 1024 {
        return None;
    }
    let config: Value = serde_json::from_slice(&fs::read(path).ok()?).ok()?;
    let folders = config["folders"].as_array()?;
    if folders.len() != roots.len() {
        return None;
    }
    for (folder, root) in folders.iter().zip(roots) {
        let candidate = if let Some(uri) = folder["uri"].as_str() {
            tauri::Url::parse(uri).ok()?.to_file_path().ok()?
        } else {
            path.parent()?.join(folder["path"].as_str()?)
        };
        if candidate.canonicalize().ok()? != root.canonicalize().ok()? {
            return None;
        }
    }
    Some(())
}

fn workspace_file(base: &Path, workspace: &Workspace) -> Result<PathBuf, String> {
    if let Some(path) = &workspace.workspace_file {
        if matches_workspace(path, &workspace.roots).is_some() {
            return Ok(path.clone());
        }
    }
    let folders = workspace
        .roots
        .iter()
        .map(|path| json!({"path":path}))
        .collect::<Vec<_>>();
    let data = json!({"folders":folders}).to_string();
    let digest: String = Sha256::digest(data.as_bytes())[..8]
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    let dir = base.join("Mappo/Workspaces").join(&digest[..16]);
    fs::create_dir_all(&dir).map_err(|_| "无法创建工作区目录")?;
    let name: String = workspace
        .name
        .chars()
        .take(60)
        .map(|c| {
            if c.is_control() || "/:\\*?\"<>|".contains(c) {
                '-'
            } else {
                c
            }
        })
        .collect();
    let name = name.trim_matches([' ', '.']);
    let name = if name.is_empty() { "Mappo" } else { name };
    for i in 0..100 {
        let suffix = if i == 0 {
            String::new()
        } else {
            format!("-{i}")
        };
        let path = dir.join(format!("{name}{suffix}.code-workspace"));
        if let Ok(meta) = path.symlink_metadata() {
            if meta.is_file()
                && meta.len() == data.len() as u64
                && fs::read(&path).ok().as_deref() == Some(data.as_bytes())
            {
                return Ok(path);
            }
            continue;
        }
        let mut file = tempfile::NamedTempFile::new_in(&dir).map_err(|_| "无法创建临时文件")?;
        file.write_all(data.as_bytes())
            .map_err(|_| "工作区写入失败")?;
        match file.persist_noclobber(&path) {
            Ok(_) => return Ok(path),
            Err(e) if e.error.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(_) => return Err("工作区保存失败".into()),
        }
    }
    Err("工作区文件名冲突".into())
}

pub fn reveal(paths: &[PathBuf]) -> Result<Value, String> {
    if paths.is_empty() {
        return Err("未选择路径".into());
    }
    #[cfg(target_os = "macos")]
    {
        let mut cmd = Command::new("/usr/bin/open");
        cmd.arg("-R").args(paths);
        git::output(cmd, 1024, false)?;
    }
    #[cfg(not(target_os = "macos"))]
    for path in paths {
        #[cfg(windows)]
        let mut cmd = Command::new("explorer.exe");
        #[cfg(not(windows))]
        let mut cmd = Command::new("xdg-open");
        cmd.arg(if path.is_dir() {
            path
        } else {
            path.parent().ok_or("无法定位文件")?
        })
        .spawn()
        .map_err(|_| "打开目录失败")?;
    }
    Ok(Value::Null)
}

pub fn open(
    app: &tauri::AppHandle,
    workspace: &Workspace,
    input: &Input,
    session: Option<Value>,
) -> Result<Value, String> {
    let agent = input.agent.as_str();
    let editor = (session.is_none() || agent == "cursor" && !input.root.as_os_str().is_empty())
        && agent != "dsh";
    let (bundle, executable) = match agent {
        "cursor" => ("com.todesktop.230313mzl4w4u92", "cursor"),
        "codex" => ("com.openai.codex", "Codex"),
        "antigravity" if editor => ("com.google.antigravity-ide", "antigravity"),
        "antigravity" => ("com.google.antigravity", "Antigravity"),
        "dsh" => ("com.deepseek.dsh", "DeepSeek Harness"),
        _ => return Err("未知应用".into()),
    };
    #[cfg(target_os = "macos")]
    let mut cmd = {
        let _ = executable;
        let mut cmd = Command::new("/usr/bin/open");
        cmd.args(["-b", bundle]);
        cmd
    };
    #[cfg(not(target_os = "macos"))]
    let mut cmd = {
        let _ = bundle;
        if agent == "codex" {
            return Err("当前平台尚未接入 Codex 桌面启动".into());
        }
        Command::new(executable)
    };
    if let Some(item) = session {
        if item["agent"] != agent {
            return Err("会话来源不匹配".into());
        }
        if agent == "codex" {
            if let Some(id) = item["nativeID"]
                .as_str()
                .and_then(|s| uuid::Uuid::parse_str(s).ok())
            {
                cmd.arg(format!("codex://threads/{id}"));
            }
        }
    }
    if editor {
        let path = if !input.root.as_os_str().is_empty() {
            if input.path.is_empty() {
                input.root.clone()
            } else {
                crate::files::target(&input.root, &input.path)?
            }
        } else if workspace.roots.len() == 1 {
            workspace.roots[0].clone()
        } else {
            if agent == "codex" {
                return Err("请选择一个目录".into());
            }
            if workspace.roots.iter().any(|root| !root.is_dir()) {
                return Err("部分目录不可用".into());
            }
            workspace_file(
                &app.path().data_dir().map_err(|_| "无法定位数据目录")?,
                workspace,
            )?
        };
        if !path.exists() {
            return Err("路径已失联".into());
        }
        cmd.arg(path);
    }
    #[cfg(target_os = "macos")]
    git::output(cmd, 1024, false)
        .map_err(|_| format!("无法打开 {executable}，请检查应用是否已安装"))?;
    #[cfg(not(target_os = "macos"))]
    cmd.spawn().map_err(|_| format!("无法启动 {executable}"))?;
    Ok(Value::Null)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reuse_only_matching_workspaces_and_protect_edits() {
        let temp = tempfile::tempdir().unwrap();
        let base = temp.path();
        for dir in ["a", "b"] {
            fs::create_dir(base.join(dir)).unwrap();
        }
        let original = base.join("example.code-workspace");
        fs::write(&original, r#"{"folders":[{"path":"a"},{"path":"b"}]}"#).unwrap();
        let mut item = Workspace {
            id: "test".into(),
            name: "sample".into(),
            roots: vec![base.join("a"), base.join("b")],
            sources: vec![],
            activity: None,
            workspace_file: Some(original.clone()),
            agents: vec![],
            meta: None,
        };
        assert_eq!(workspace_file(base, &item).unwrap(), original);
        item.roots.reverse();
        let generated = workspace_file(base, &item).unwrap();
        assert_ne!(generated, original);
        assert_eq!(workspace_file(base, &item).unwrap(), generated);
        fs::write(&generated, "edited").unwrap();
        assert_ne!(workspace_file(base, &item).unwrap(), generated);
        assert_eq!(fs::read_to_string(generated).unwrap(), "edited");
    }
}
