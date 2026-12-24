"""Optional desktop hooks. The fast path forwards lifecycle metadata only."""

import json
from contextlib import contextmanager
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
TERMINAL = ("completed", "failed", "interrupted")


def event_data(agent, event, data):
    native = data.get("conversation_id") or data.get("conversationId") or data.get("session_id")
    if not isinstance(native, str) or not native or len(native) > 256:
        return
    if agent == "codex" and event == "UserPromptSubmit":
        transcript = data.get("transcript_path")
        if "transcript_path" in data and not (
                isinstance(transcript, str) and transcript.strip()):
            return
        prompt = data.get("prompt")
        if isinstance(prompt, str) and not prompt.strip():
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
        elif data.get("fullyIdle") is not False:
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
    turn = data.get("turn_id") or data.get("generation_id") or data.get("turnId")
    return {"hook": event, "agent": agent, "nativeID": native, "variant": variant, "status": status,
            "time": int(time.time() * 1000), "turn": turn if isinstance(turn, str) and len(turn) <= 256 else "",
            "roots": local[:12]}


@contextmanager
def _state_lock(folder):
    import fcntl
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    with open(folder / "hooks.lock", "a", opener=lambda p, flags: os.open(
            p, flags | os.O_NOFOLLOW, 0o600)) as lock:
        # Tool completions and Stop can be delivered concurrently. Keep the
        # wait short so a stalled writer cannot hold up the native application.
        deadline = time.monotonic() + 0.05
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise
                time.sleep(0.002)
        yield


def _snapshot(item, now):
    if not isinstance(item, dict) or not isinstance(item.get("agent"), str):
        return
    if item.get("hook") not in EVENTS.get(item["agent"], ()):
        return
    status = item.get("status")
    if status not in TERMINAL + ("running", "waitingInput", "waitingApproval"):
        return
    if type(item.get("time")) is not int or not -5000 <= now - item["time"] <= (
            120000 if status in TERMINAL else 900000):
        return
    if not all(isinstance(item.get(k), str) and len(item[k]) <= 256 for k in ("nativeID", "turn", "variant")):
        return
    if not item["nativeID"] or not isinstance(item.get("roots"), list):
        return
    record = {k: item[k] for k in ("agent", "variant", "nativeID", "hook", "status", "time", "turn")}
    record["roots"] = [p for p in item["roots"][:12] if isinstance(p, str) and p.startswith("/") and len(p) <= 1024]
    return record


def recent_events(home, incoming=None, *, clear=None, receipts=None):
    """One bounded lifecycle snapshot per session, for restart and dropped datagrams."""
    folder = home / ".config/mappo"
    path = folder / "hooks-state.json"
    if incoming is None and not path.is_file():
        return []
    now = int(time.time() * 1000)
    try:
        with _state_lock(folder):
            saved = {}
            if path.is_file() and not path.is_symlink() and path.stat().st_size <= 1048576:
                try:
                    saved = json.loads(path.read_text())
                except (ValueError, RecursionError):
                    pass
            entries = saved.get("events") if isinstance(saved, dict) else saved
            prior_times = saved.get("received") if isinstance(saved, dict) else None
            times = {}
            if isinstance(prior_times, dict):
                for agent, names in EVENTS.items():
                    if agent != clear:
                        for name in names:
                            key = agent + ":" + name
                            stamp = prior_times.get(key)
                            if type(stamp) is int and 0 < stamp <= now + 5000:
                                times[key] = stamp
            current = {}
            for row in entries if isinstance(entries, list) else []:
                item = _snapshot(row, now)
                if item and item["agent"] != clear:
                    current[(item["agent"], item["variant"], item["nativeID"])] = item
            incoming = _snapshot(incoming, now)
            if incoming:
                receipt = incoming["agent"] + ":" + incoming["hook"]
                times[receipt] = max(times.get(receipt, 0), incoming["time"])
                key = (incoming["agent"], incoming["variant"], incoming["nativeID"])
                prior = current.get(key)
                if prior and not incoming["roots"]:
                    incoming["roots"] = prior["roots"]
                same = prior and prior["turn"] and prior["turn"] == incoming["turn"]
                late = prior and (prior["time"] > incoming["time"] or
                                  (same and prior["status"] in TERMINAL and incoming["status"] not in TERMINAL) or
                                  (prior["turn"] and incoming["turn"] and not same and
                                   prior["status"] not in TERMINAL and incoming["status"] in TERMINAL))
                if not late:
                    current[key] = incoming
            result = sorted(current.values(), key=lambda row: row["time"])[-64:]
            if receipts is not None:
                receipts.update(times)
            snapshot = {"events": result, "received": times}
            if snapshot != saved:
                with tempfile.NamedTemporaryFile(dir=folder, delete=False) as output:
                    temp = Path(output.name)
                    try:
                        output.write(json.dumps(snapshot, ensure_ascii=False).encode())
                        output.flush()
                        os.replace(temp, path)
                    finally:
                        temp.unlink(missing_ok=True)
            return result
    except (KeyError, OSError, TypeError, ValueError, ImportError):
        return []


def forward(agent, event):
    try:
        home = Path.home()
        address = home / ".config/mappo/events.sock"
        data = json.loads(sys.stdin.buffer.read(2 * 1024 * 1024))
        payload = event_data(agent, event, data)
        if payload:
            recent_events(home, payload)
            if address.is_socket():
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
    removing = action in ("disable", "remove")
    found = 0
    for event in EVENTS[agent]:
        entries = hooks.get(event, [])
        if not isinstance(entries, list):
            raise ValueError
        item = handler(agent, event)
        if action == "remove":
            # Remove every managed entry, including ones written by an older
            # build whose command path no longer matches this installation,
            # and the legacy Antigravity matcher form.
            legacy = {"hooks": item["hooks"]} if agent == "antigravity" and "matcher" in item else None
            remaining = [entry for entry in entries
                         if not _managed(agent, entry) and entry != legacy]
            if remaining != entries:
                found += 1
                if remaining:
                    hooks[event] = remaining
                else:
                    hooks.pop(event, None)
            continue
        if agent == "antigravity" and "matcher" in item:
            legacy = {"hooks": item["hooks"]}
            if removing:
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
        elif removing and hooks == {"enabled": True}:
            hooks.clear()
        elif action == "status" and hooks.get("enabled") is not True:
            return False
    if action == "remove":
        if not hooks:
            config.pop(key, None)
        return found > 0
    if action == "enable":
        config[key] = hooks
        if agent == "cursor":
            config.setdefault("version", 1)
    elif removing and not hooks:
        config.pop(key, None)
    return found == len(EVENTS[agent])


def _managed(agent, entry):
    """Recognise a Mappo entry regardless of the installed command path."""
    if not isinstance(entry, dict):
        return False
    command = entry.get("command")
    if command is None:
        inner = entry.get("hooks")
        if isinstance(inner, list) and len(inner) == 1 and isinstance(inner[0], dict):
            command = inner[0].get("command")
    return isinstance(command, str) and (" " + GROUP + " " + agent + " ") in command


def _managed_any(config, agent):
    """Whether the group still holds a Mappo entry written by another build."""
    group = config.get(GROUP if agent == "antigravity" else "hooks", {})
    if not isinstance(group, dict):
        return False
    return any(_managed(agent, entry)
               for name in EVENTS[agent] for entry in group.get(name, [])
               if isinstance(group.get(name), list))


def describe(config, agent):
    enabled = _update(config, agent, "status")
    group = config.get(GROUP if agent == "antigravity" else "hooks", {})
    events = []
    for name in EVENTS[agent]:
        entries = group.get(name, [])
        installed = handler(agent, name) in entries
        events.append({"name": name, "installed": installed})
    return {"enabled": enabled, "path": "~/" + FILES[agent], "events": events}


def configure(home, agent, action):
    path = home / FILES[agent]
    if path.is_symlink() or path.parent.resolve() != home.resolve() / Path(FILES[agent]).parent:
        raise ValueError
    if path.exists() and (not path.is_file() or path.stat().st_size > 1024 * 1024):
        raise ValueError
    previous = path.read_bytes() if path.exists() else None
    config = json.loads(previous) if previous is not None else {}
    if action == "details":
        details = describe(config, agent)
        receipts = {}
        recent_events(home, receipts=receipts)
        for event in details["events"]:
            event["received"] = receipts.get(agent + ":" + event["name"], 0)
        return details
    enabled = _update(config, agent, action)
    if action == "status":
        return enabled
    if previous is None and action in ("disable", "remove"):
        recent_events(home, clear=agent)
        return False
    if previous is not None and json.loads(previous) == config:
        if action in ("disable", "remove"):
            recent_events(home, clear=agent)
        if action == "remove":
            return _managed_any(config, agent)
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
    if action in ("disable", "remove"):
        recent_events(home, clear=agent)
    if action == "remove":
        return bool(enabled)
    return action == "enable"


if __name__ == "__main__" and len(sys.argv) == 4 and sys.argv[1] == GROUP:
    forward(sys.argv[2], sys.argv[3])
