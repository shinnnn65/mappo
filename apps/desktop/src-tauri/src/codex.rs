//! One explicitly requested turn on an existing Codex thread.
use crate::Input;
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    io::{BufRead, BufReader, Read, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{mpsc, Mutex},
    time::Duration,
};
use tauri::{AppHandle, Emitter, Manager};
use wait_timeout::ChildExt;

enum InputEvent {
    Server(Value),
    Disconnected,
    Interrupt,
    Decision(String, bool),
}

#[derive(Default)]
pub struct Turns(Mutex<HashMap<String, mpsc::SyncSender<InputEvent>>>);

fn binary() -> Option<PathBuf> {
    [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex",
    ]
    .into_iter()
    .map(PathBuf::from)
    .find(|p| p.is_file())
}

pub fn available() -> bool {
    cfg!(target_os = "macos") && binary().is_some()
}

impl Turns {
    pub fn handle(
        &self,
        app: &AppHandle,
        input: &Input,
        session: &Value,
        paths: &[PathBuf],
    ) -> Result<Value, String> {
        let thread = session["nativeID"].as_str().ok_or("会话标识不可用")?;
        if session["agent"] != "codex" || uuid::Uuid::parse_str(thread).is_err() {
            return Err("请选择已有的 Codex 会话".into());
        }
        let mut active = self.0.lock().unwrap();
        if input.op != "sendTurn" {
            let event = if input.op == "interruptTurn" {
                InputEvent::Interrupt
            } else {
                InputEvent::Decision(input.group.clone(), input.enabled)
            };
            active
                .get(thread)
                .ok_or("本轮已结束")?
                .try_send(event)
                .map_err(|_| "本轮暂时无法接收操作")?;
            return Ok(Value::Null);
        }
        if active.contains_key(thread) || active.len() >= 4 {
            return Err("已有会话正在执行，请等待完成".into());
        }
        if input.name.trim().is_empty() || input.name.len() > 128 * 1024 {
            return Err("请输入 128 KiB 以内的消息".into());
        }
        let cwd = Path::new(session["roots"][0].as_str().ok_or("缺少会话目录")?)
            .canonicalize()
            .map_err(|_| "会话目录不可用")?;
        if !paths.iter().any(|p| cwd.starts_with(p)) {
            return Err("会话目录已移出当前工作区".into());
        }
        let mut command = Command::new(binary().ok_or("未找到 Codex App Server")?);
        command.arg("app-server").current_dir(&cwd);
        let home = app.path().home_dir().map_err(|_| "无法定位本机目录")?;
        let base = std::env::var_os("CODEX_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".codex"));
        if base
            .join("app-server-control/app-server-control.sock")
            .exists()
        {
            command.arg("proxy");
        } else {
            command.args(["--listen", "stdio://"]);
        }
        let (tx, rx) = mpsc::sync_channel(128);
        active.insert(thread.to_string(), tx.clone());
        drop(active);
        let result = crate::helper(app, &["codexState", thread]).and_then(|state| {
            if state["status"] == "running" {
                return Err("检测到原会话仍在运行，请稍后再发送".into());
            }
            run(&mut command, tx, rx, thread, &cwd, &input.name, |event| {
                let _ = app.emit("codex-turn", json!({"id":input.id,"event":event}));
            })
        });
        self.0.lock().unwrap().remove(thread);
        result
    }
}

fn run(
    command: &mut Command,
    tx: mpsc::SyncSender<InputEvent>,
    rx: mpsc::Receiver<InputEvent>,
    thread: &str,
    cwd: &Path,
    text: &str,
    emit: impl Fn(Value),
) -> Result<Value, String> {
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "无法启动 Codex App Server")?;
    let mut stdin = child.stdin.take().unwrap();
    let stdout = child.stdout.take().unwrap();
    std::thread::spawn(move || {
        let mut stream = BufReader::new(stdout);
        let mut line = Vec::new();
        loop {
            line.clear();
            if stream
                .by_ref()
                .take(32 * 1024 * 1024)
                .read_until(b'\n', &mut line)
                .is_err()
                || !line.ends_with(b"\n")
            {
                break;
            }
            if let Ok(msg) = serde_json::from_slice(&line) {
                if tx.send(InputEvent::Server(msg)).is_err() {
                    return;
                }
            }
        }
        let _ = tx.send(InputEvent::Disconnected);
    });
    let result = exchange(&rx, thread, cwd, text, emit, |msg| {
        writeln!(stdin, "{msg}").map_err(|_| "与 Codex 的连接已关闭".into())
    });
    drop(stdin);
    if !matches!(child.wait_timeout(Duration::from_secs(2)), Ok(Some(_))) {
        let _ = child.kill();
        let _ = child.wait();
    }
    result
}

fn check_thread(data: &Value, thread: &str, cwd: &Path) -> Result<(), String> {
    let dir = data["cwd"]
        .as_str()
        .and_then(|p| Path::new(p).canonicalize().ok());
    if data["id"] != thread || dir.as_deref() != Some(cwd) {
        return Err("原会话或目录已变更，请重新扫描".into());
    }
    if data["status"]["type"] == "active"
        || data["turns"]
            .as_array()
            .and_then(|t| t.last())
            .is_some_and(|t| t["status"] == "inProgress")
    {
        return Err("原会话仍在运行，请在本轮结束后再发送".into());
    }
    Ok(())
}

fn exchange(
    rx: &mpsc::Receiver<InputEvent>,
    thread: &str,
    cwd: &Path,
    text: &str,
    emit: impl Fn(Value),
    mut send: impl FnMut(Value) -> Result<(), String>,
) -> Result<Value, String> {
    send(
        json!({"id":1,"method":"initialize","params":{"clientInfo":{"name":"mappo","version":env!("CARGO_PKG_VERSION")}}}),
    )?;
    let mut turn = String::new();
    let mut pending = HashMap::new();
    let mut files = HashMap::new();
    let mut interrupted = false;
    loop {
        let timeout = if interrupted {
            20
        } else if turn.is_empty() {
            45
        } else {
            1800
        };
        let event = rx
            .recv_timeout(Duration::from_secs(timeout))
            .map_err(|_| "Codex 响应超时，请在原会话确认进度")?;
        let msg = match event {
            InputEvent::Disconnected => return Err("Codex 已断开，请在原会话确认进度".into()),
            InputEvent::Interrupt => {
                if turn.is_empty() {
                    return Err("已取消连接".into());
                }
                send(
                    json!({"id":5,"method":"turn/interrupt","params":{"threadId":thread,"turnId":turn}}),
                )?;
                interrupted = true;
                continue;
            }
            InputEvent::Decision(key, approve) => {
                if let Some(id) = pending.remove(&key) {
                    let decision = if approve { "accept" } else { "decline" };
                    send(json!({"id":id,"result":{"decision":decision}}))?;
                    emit(json!({"type":"resolved","key":key}));
                }
                continue;
            }
            InputEvent::Server(msg) => msg,
        };
        let p = &msg["params"];
        let id = &msg["id"];
        if msg.get("method").is_none() {
            if let Some(error) = msg.get("error") {
                if matches!(id.as_u64(), Some(3 | 6))
                    && error["message"]
                        .as_str()
                        .is_some_and(|m| m.contains("active writer"))
                {
                    return Ok(json!({"status":"busy"}));
                }
                // Older releases reject the compact resume option before loading a thread.
                if id == 3
                    && error["message"]
                        .as_str()
                        .is_some_and(|m| m.contains("excludeTurns"))
                {
                    send(json!({"id":6,"method":"thread/resume","params":{"threadId":thread}}))?;
                    continue;
                }
                return Err("Codex 未能继续此会话，请检查登录、模型和原会话状态".into());
            }
            let data = &msg["result"];
            match id.as_u64() {
                Some(1) => {
                    send(json!({"method":"initialized","params":{}}))?;
                    send(json!({"id":2,"method":"thread/read","params":{"threadId":thread}}))?;
                }
                Some(2) => {
                    check_thread(&data["thread"], thread, cwd)?;
                    send(
                        json!({"id":3,"method":"thread/resume","params":{"threadId":thread,"excludeTurns":true}}),
                    )?;
                }
                Some(3 | 6) => {
                    check_thread(&data["thread"], thread, cwd)?;
                    send(
                        json!({"id":4,"method":"turn/start","params":{"threadId":thread,"input":[{"type":"text","text":text}]}}),
                    )?;
                }
                Some(4) => {
                    turn = data["turn"]["id"]
                        .as_str()
                        .ok_or("Codex 未返回轮次标识")?
                        .to_string();
                    emit(json!({"type":"started","turn":turn}));
                }
                _ => {}
            }
            continue;
        }
        let method = msg["method"].as_str().unwrap_or_default();
        let owned = p["threadId"] == thread
            && !turn.is_empty()
            && (p["turnId"] == turn || p["turn"]["id"] == turn);
        if !id.is_null() {
            if owned
                && matches!(
                    method,
                    "item/commandExecution/requestApproval" | "item/fileChange/requestApproval"
                )
            {
                let key = id.to_string();
                let details = json!({"command":p["command"],"cwd":p["cwd"],"reason":p["reason"],
                    "network":p["networkApprovalContext"],"root":p["grantRoot"],
                    "changes":files.get(&p["itemId"].to_string())});
                pending.insert(key.clone(), id.clone());
                emit(json!({"type":"approval","key":key,"details":details}));
            } else {
                send(json!({"id":id,"error":{"code":-32601,"message":"Unsupported request"}}))?;
            }
        } else if method == "serverRequest/resolved" && p["threadId"] == thread {
            let key = p["requestId"].to_string();
            pending.remove(&key);
            emit(json!({"type":"resolved","key":key}));
        } else if owned {
            match method {
                "item/started" if p["item"]["type"] == "fileChange" => {
                    files.insert(p["item"]["id"].to_string(), p["item"]["changes"].clone());
                }
                "item/agentMessage/delta" => {
                    emit(json!({"type":"delta","turn":turn,"item":p["itemId"],"text":p["delta"]}))
                }
                "item/completed" if p["item"]["type"] == "agentMessage" => {
                    emit(json!({"type":"message","turn":turn,"item":p["item"]["id"],
                        "text":p["item"]["text"],"phase":p["item"]["phase"]}))
                }
                "turn/completed" => return Ok(json!({"status":p["turn"]["status"]})),
                _ => {}
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn occupied_thread_preserves_the_draft_without_starting_a_turn() {
        let cwd = std::env::current_dir().unwrap().canonicalize().unwrap();
        let (tx, rx) = mpsc::sync_channel(4);
        let info = json!({"id":"sample","cwd":cwd,"status":{"type":"idle"}});
        for msg in [
            json!({"id":1,"result":{}}),
            json!({"id":2,"result":{"thread":info}}),
            json!({"id":3,"error":{"code":-32600,"message":"thread sample already has an active writer"}}),
        ] {
            tx.send(InputEvent::Server(msg)).unwrap();
        }
        drop(tx);
        let result = exchange(
            &rx,
            "sample",
            &cwd,
            "draft",
            |_| panic!("no turn"),
            |msg| {
                assert_ne!(msg["method"], "turn/start");
                Ok(())
            },
        )
        .unwrap();
        assert_eq!(result["status"], "busy");
    }

    #[test]
    fn retries_only_unsupported_resume_and_sends_once() {
        let cwd = std::env::current_dir().unwrap().canonicalize().unwrap();
        let (tx, rx) = mpsc::sync_channel(8);
        let info = json!({"id":"sample","cwd":cwd,"status":{"type":"idle"}});
        for msg in [
            json!({"id":1,"result":{}}),
            json!({"id":2,"result":{"thread":info}}),
            json!({"id":3,"error":{"message":"thread/resume.excludeTurns requires experimentalApi capability"}}),
            json!({"id":6,"result":{"thread":info}}),
            json!({"id":4,"error":{"message":"execution failed"}}),
        ] {
            tx.send(InputEvent::Server(msg)).unwrap();
        }
        let mut requests = Vec::new();
        let result = exchange(
            &rx,
            "sample",
            &cwd,
            "test",
            |_| {},
            |msg| {
                requests.push(msg);
                Ok(())
            },
        );
        assert!(result.is_err());
        assert_eq!(requests[4]["method"], "thread/resume");
        assert_eq!(requests[4]["params"], json!({"threadId":"sample"}));
        assert_eq!(requests[5]["method"], "turn/start");
        assert_eq!(requests.len(), 6);
    }

    #[test]
    fn protocol_scopes_deltas_approval_and_interrupt_to_resumed_turn() {
        let dir = tempfile::tempdir().unwrap();
        let cwd = dir.path().canonicalize().unwrap();
        let (tx, rx) = mpsc::sync_channel(20);
        let info = json!({"id":"sample","cwd":cwd,"status":{"type":"idle"}});
        let approval = json!({"id":101,"method":"item/commandExecution/requestApproval",
            "params":{"threadId":"sample","turnId":"turn","command":"pwd","cwd":cwd}});
        for msg in [
            json!({"id":1,"result":{}}),
            json!({"id":2,"result":{"thread":info}}),
            json!({"id":3,"result":{"thread":info}}),
            json!({"id":4,"result":{"turn":{"id":"turn"}}}),
            json!({"method":"item/agentMessage/delta","params":{"threadId":"other","turnId":"turn","delta":"ignore"}}),
            json!({"method":"item/agentMessage/delta","params":{"threadId":"sample","turnId":"turn","itemId":"reply","delta":"ok"}}),
            json!({"method":"item/completed","params":{"threadId":"sample","turnId":"turn",
                "item":{"id":"reply","type":"agentMessage","phase":"commentary","text":"okay"}}}),
            approval,
        ] {
            tx.send(InputEvent::Server(msg)).unwrap();
        }
        tx.send(InputEvent::Decision("101".into(), false)).unwrap();
        tx.send(InputEvent::Interrupt).unwrap();
        tx.send(InputEvent::Server(json!({"method":"turn/completed",
            "params":{"threadId":"sample","turn":{"id":"turn","status":"interrupted"}}})))
            .unwrap();
        let events = std::cell::RefCell::new(Vec::new());
        let mut requests = Vec::new();
        let result = exchange(
            &rx,
            "sample",
            &cwd,
            "test",
            |event| events.borrow_mut().push(event),
            |request| {
                requests.push(request);
                Ok(())
            },
        )
        .unwrap();
        assert_eq!(result["status"], "interrupted");
        assert_eq!(requests[3]["method"], "thread/resume");
        assert_eq!(requests[3]["params"]["excludeTurns"], true);
        assert_eq!(requests[4]["params"]["threadId"], "sample");
        assert_eq!(requests[5]["result"]["decision"], "decline");
        assert_eq!(requests[6]["method"], "turn/interrupt");
        let events = events.into_inner();
        assert_eq!(events.len(), 5);
        assert_eq!(events[1]["text"], "ok");
        assert_eq!(events[1]["turn"], "turn");
        assert_eq!(events[2]["item"], events[1]["item"]);
        assert_eq!(events[2]["phase"], "commentary");
        assert_eq!(events[3]["type"], "approval");
        assert!(check_thread(&info, "other", &cwd).is_err());
        let busy = json!({"id":"sample","cwd":cwd,"status":{"type":"active"}});
        assert!(check_thread(&busy, "sample", &cwd).is_err());
    }
}
