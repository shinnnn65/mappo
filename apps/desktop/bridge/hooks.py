"""Optional desktop hooks. The fast path forwards lifecycle metadata only."""

import json
import os
import shlex
import socket
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import unquote, urlsplit

FILES = {"codex": ".codex/hooks.json", "cursor": ".cursor/hooks.json",
         "antigravity": ".gemini/config/hooks.json"}
EVENTS = {
    "codex": ("UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "Stop"),
    "cursor": ("beforeSubmitPrompt", "preToolUse", "postToolUse", "afterAgentResponse", "stop"),
    "antigravity": ("PreInvocation", "PreToolUse", "PostToolUse", "Stop"),
}
GROUP = "mappo-session-status"


def event_data(agent, event, data):
    native = data.get("conversation_id") or data.get("conversationId") or data.get("session_id")
    if not isinstance(native, str) or not native or len(native) > 256:
        return
    variant = ""
    if agent == "antigravity":
        source = (data.get("transcriptPath") or data.get("artifactDirectoryPath")
                  or os.environ.get("ANTIGRAVITY_APP_DATA_DIR", ""))
        variant = "desktop"
        if "antigravity-ide" in Path(source).parts:
            variant = "ide"
        elif "antigravity-cli" in Path(source).parts:
            variant = "cli"
    status = "running"
    tool = data.get("tool_name") or data.get("toolName") or (data.get("toolCall") or {}).get("name")
    if event == "PermissionRequest":
        status = "waitingApproval"
    elif event.lower() == "pretooluse" and tool in ("ask_question", "request_user_input", "AskQuestion"):
        status = "waitingInput"
    elif event.lower() == "stop":
        reason = data.get("terminationReason") or data.get("status")
        if reason in ("ERROR", "error", "failed"):
            status = "failed"
        elif reason in ("USER_CANCELED", "aborted", "cancelled", "canceled"):
            status = "interrupted"
        elif data.get("fullyIdle") is not False and not data.get("continuationActive"):
            status = "completed"
    roots = data.get("workspace_roots") or data.get("workspacePaths") or [data.get("cwd")]
    local = []
    for value in roots if isinstance(roots, list) else []:
        if not isinstance(value, str):
            continue
        if value.startswith("file:"):
            url = urlsplit(value)
            if url.netloc not in ("", "localhost"):
                continue
            value = unquote(url.path)
        if value.startswith("/") and value not in local:
            local.append(value)
    return {"agent": agent, "nativeID": native, "variant": variant, "status": status,
            "time": int(time.time() * 1000), "turn": data.get("turn_id") or data.get("generation_id") or "",
            "roots": local[:12]}


def forward(agent, event):
    try:
        address = Path.home() / ".config/mappo/events.sock"
        if address.is_socket():
            data = json.loads(sys.stdin.buffer.read(2 * 1024 * 1024))
            payload = event_data(agent, event, data)
            if payload:
                with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as channel:
                    channel.setblocking(False)
                    channel.sendto(json.dumps(payload, ensure_ascii=False).encode(), str(address))
    except (OSError, ValueError, TypeError, AttributeError, RecursionError):
        pass
    # Antigravity uses allow to continue through the native permission policy.
    if agent == "antigravity" and event in ("PreToolUse", "Stop"):
        print('{"decision":"allow"}')
    else:
        print("{}")


def handler(agent, event):
    command = shlex.join(["/usr/bin/python3", "-IB", str(Path(__file__).resolve()), GROUP, agent, event])
    item = {"command": command, "type": "command", "timeout": 2}
    if agent == "cursor":
        return {"command": command}
    if agent == "antigravity" and event.endswith("ToolUse"):
        return {"matcher": "*", "hooks": [item]}
    if agent == "codex":
        return {"hooks": [item]}
    return item


def _update(config, agent, action):
    if not isinstance(config, dict):
        raise ValueError
    key = GROUP if agent == "antigravity" else "hooks"
    hooks = config.get(key, {})
    if not isinstance(hooks, dict):
        raise ValueError
    found = 0
    for event in EVENTS[agent]:
        entries = hooks.get(event, [])
        if not isinstance(entries, list):
            raise ValueError
        item = handler(agent, event)
        if agent == "antigravity" and "matcher" in item:
            legacy = {"hooks": item["hooks"]}
            if action != "status":
                entries = [entry for entry in entries if entry != legacy]
                if entries:
                    hooks[event] = entries
                else:
                    hooks.pop(event, None)
        if item in entries:
            found += 1
        if action == "enable" and item not in entries:
            hooks[event] = [*entries, item]
        elif action == "disable" and item in entries:
            remaining = [entry for entry in entries if entry != item]
            if remaining:
                hooks[event] = remaining
            else:
                del hooks[event]
    if agent == "antigravity":
        if action == "enable":
            hooks["enabled"] = True
        elif action == "disable" and hooks == {"enabled": True} and found:
            hooks.clear()
        elif action == "status" and hooks.get("enabled") is not True:
            return False
    if action == "enable":
        config[key] = hooks
        if agent == "cursor":
            config.setdefault("version", 1)
    elif action == "disable" and not hooks:
        config.pop(key, None)
    return found == len(EVENTS[agent])


def configure(home, agent, action):
    path = home / FILES[agent]
    if path.is_symlink() or path.parent.resolve() != home.resolve() / Path(FILES[agent]).parent:
        raise ValueError
    if path.exists() and (not path.is_file() or path.stat().st_size > 1024 * 1024):
        raise ValueError
    previous = path.read_bytes() if path.exists() else None
    config = json.loads(previous) if previous is not None else {}
    enabled = _update(config, agent, action)
    if action == "status":
        return enabled
    if action == "disable" and previous is None:
        return False
    if previous is not None and json.loads(previous) == config:
        return enabled
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as output:
        temp = Path(output.name)
        try:
            output.write((json.dumps(config, ensure_ascii=False, indent=2) + "\n").encode())
            output.flush()
            os.fsync(output.fileno())
            if previous != (path.read_bytes() if path.exists() else None):
                raise ValueError
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)
    return action == "enable"


if __name__ == "__main__" and len(sys.argv) == 4 and sys.argv[1] == GROUP:
    forward(sys.argv[2], sys.argv[3])
