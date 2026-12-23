use crate::{helper, Input};
use serde_json::Value;
use std::{path::PathBuf, sync::Mutex};
use tauri::{AppHandle, Manager};

#[derive(Default)]
pub struct Monitor {
    file: Mutex<Option<(String, String, PathBuf)>>,
    config: Mutex<()>,
}

impl Monitor {
    pub fn configure(&self, app: &AppHandle, input: &Input) -> Result<Value, String> {
        if !matches!(input.agent.as_str(), "cursor" | "codex" | "antigravity") {
            return Err("未知应用".into());
        }
        let action = match input.op.as_str() {
            "hookStatus" => "details",
            _ if input.enabled => "enable",
            _ => "disable",
        };
        let _lock = self.config.lock().unwrap();
        helper(app, &["hooks", &input.agent, action])
            .map_err(|_| "无法读取或安全更新 hooks.json，请检查格式和文件权限".into())
    }

    pub fn read(&self, app: &AppHandle, session: &Value, input: &Input) -> Result<Value, String> {
        let mut cursor = String::new();
        if !input.cursor.is_empty() {
            if let Some((id, token, path)) = self.file.lock().unwrap().as_ref() {
                if *id == input.id && *token == input.cursor {
                    #[cfg(unix)]
                    if let Ok(info) = path.metadata() {
                        use std::os::unix::fs::MetadataExt;
                        let parts: Vec<_> = token.split(':').collect();
                        let nanos =
                            info.mtime() as i128 * 1_000_000_000 + info.mtime_nsec() as i128;
                        if matches!(parts.len(), 5 | 6)
                            && parts[0] == info.ino().to_string()
                            && parts[3] == nanos.to_string()
                            && parts[4] == info.len().to_string()
                        {
                            return Ok(Value::Null);
                        }
                    }
                    cursor.clone_from(token);
                }
            }
        }
        let mut detail = helper(
            app,
            &[
                "read",
                session["agent"].as_str().ok_or("缺少来源")?,
                session["variant"].as_str().unwrap_or_default(),
                session["nativeID"].as_str().ok_or("缺少会话标识")?,
                &cursor,
            ],
        )?;
        if let Some(Value::String(path)) = detail.as_object_mut().and_then(|obj| obj.remove("_log"))
        {
            if !path.is_empty() {
                let token = detail["cursor"].as_str().unwrap_or_default().to_owned();
                *self.file.lock().unwrap() = Some((input.id.clone(), token, path.into()));
            }
        }
        Ok(detail)
    }
}

#[cfg(target_os = "macos")]
pub fn listen(app: AppHandle) -> std::io::Result<()> {
    use std::{
        fs,
        os::unix::{fs::DirBuilderExt, net::UnixDatagram},
    };
    use tauri::Emitter;
    let dir = app
        .path()
        .home_dir()
        .map_err(std::io::Error::other)?
        .join(".config/mappo");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dir)?;
    let path = dir.join("events.sock");
    if path.is_symlink() {
        return Err(std::io::ErrorKind::InvalidInput.into());
    }
    if path.exists() {
        use std::os::unix::fs::FileTypeExt;
        if !path.metadata()?.file_type().is_socket() {
            return Err(std::io::ErrorKind::AlreadyExists.into());
        }
        if let Err(e) = UnixDatagram::unbound()?.connect(&path) {
            if e.kind() == std::io::ErrorKind::ConnectionRefused {
                fs::remove_file(&path)?;
            }
        }
    }
    use std::os::unix::fs::PermissionsExt;
    let channel = UnixDatagram::bind(&path)?;
    fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
    std::thread::spawn(move || {
        let mut buf = [0u8; 16384];
        while let Ok(size) = channel.recv(&mut buf) {
            if let Ok(event) = serde_json::from_slice::<Value>(&buf[..size]) {
                if event["nativeID"].is_string() && event["agent"].is_string() {
                    let _ = app.emit("session-status", event);
                }
            }
        }
    });
    Ok(())
}
