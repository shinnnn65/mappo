"""Local desktop bridge. Only a selected session requests message content."""

import json
import os
import sqlite3
import sys
import time
from pathlib import Path

resources = Path(__file__).resolve().parent
archive = resources / "mappo.pyz"
sys.path.insert(0, str(archive if archive.exists() else resources.parents[2] / "src"))

from mappo.core.classify import classify_project, detect_git_info
from mappo.core.engine import discover
from mappo.core.models import activity_time, path_state, root_path, stable_id
from mappo.providers.cursor import cursor_session_headers
from mappo.sessions.handoff import list_sessions
from mappo.sessions.providers import PROVIDERS
from mappo.sessions.desktop import dsh_status, read_window, recent_status, recent_turns

AGENTS = ("cursor", "codex", "antigravity", "dsh")
_GENERATED_DIR = Path(
    os.path.realpath(Path.home() / "Library/Application Support/Mappo/Workspaces")
)


def _is_mappo_generated_workspace(resource):
    if not resource:
        return False
    try:
        resolved = Path(root_path(resource))
    except (ValueError, OSError):
        return False
    return _GENERATED_DIR in resolved.parents


def _local_workspace_file(resource):
    if not resource:
        return None
    try:
        resolved = Path(root_path(resource))
    except (ValueError, OSError):
        return None
    if resolved.suffix == ".code-workspace" and resolved.is_file() and _GENERATED_DIR not in resolved.parents:
        return str(resolved)
    return None


def _describe_source(row, names):
    agent = row["agent"]
    label = names.get(agent, agent)
    sources = row.get("sources") or []
    resource = row.get("resource") or ""
    roots = row.get("roots") or []
    is_workspace = (
        len(roots) > 1
        or resource.endswith(".code-workspace")
        or resource.endswith("/workspace.json")
    )
    is_remote = resource.startswith("vscode-remote://")
    has_source = lambda marker: any(marker in s for s in sources)

    if agent == "codex":
        if row.get("native_type") == "chatgpt_project":
            return "Codex / ChatGPT 项目"
        if has_source("#saved-workspace-roots"):
            return "Codex 已保存目录"
        return "Codex 项目"
    if agent == "antigravity":
        if has_source("#projectResources"):
            return "Antigravity 项目"
        if is_workspace:
            return "Antigravity IDE 工作区"
        return "Antigravity IDE 文件夹"
    if agent in ("cursor", "codebuddy", "vscode", "trae"):
        if is_workspace:
            return f"{label} 工作区"
        if is_remote:
            return f"{label} 远程文件夹"
        return f"{label} 文件夹"
    if agent == "claude":
        return "Claude 项目"
    if agent in ("workbuddy", "dsh"):
        return f"{label} 工作区"
    return label


def session_headers(paths):
    result = {}
    for agent in AGENTS:
        for row in list_sessions(agent=agent, project_paths=paths, limit=None):
            variant = row["source"] if agent == "antigravity" else ""
            key = stable_id("session", agent, variant, row["session_id"])
            result[key] = {
                "id": key, "agent": agent, "nativeID": row["session_id"],
                "variant": variant or "", "title": row["title"], "roots": row["roots"],
                "updated": row["updated_at"] or row["created_at"] or "", "branch": row["git_branch"],
                "coverage": row["coverage"],
            }
    return sorted(result.values(), key=lambda item: item["updated"], reverse=True)


def selected_session(agent, variant, native_id):
    if agent not in AGENTS:
        raise ValueError("Unsupported agent")
    home = Path.home()
    lister, reader = PROVIDERS[agent]
    rows = lister(home, composer_id=native_id) if agent == "cursor" else lister(home)
    session = next(item for item in rows
                   if item["session_id"] == native_id
                   and (agent != "antigravity" or item["source"] == variant))
    return session, reader


def transcript(agent, variant, native_id, cursor=""):
    session, reader = selected_session(agent, variant, native_id)
    return read_window(Path.home(), session, reader, cursor)


def live_activity():
    sys.path.insert(0, str(resources))
    from hooks import recent_events
    statuses = recent_events(Path.home())
    known = set()
    activity = latest_session_activity(statuses, known)
    if known:
        statuses = [item for item in statuses
                    if item.get("agent") != "codex" or not item.get("hook")
                    or item.get("nativeID") in known]
    return {"activity": activity, "statuses": statuses}


def _session_times(agent, home, statuses=None, known=None):
    if agent == "cursor":
        for _, _, created, updated, _, _, roots, tracked in cursor_session_headers(home):
            yield tracked or roots[:1], activity_time(updated) or activity_time(created)
        return
    lister, _ = PROVIDERS[agent]
    now = time.time()
    turns = recent_turns(home, now) if statuses is not None and agent == "codex" else {}
    cutoff = activity_time(now - 1800)
    for row in lister(home):
        if known is not None and agent == "codex":
            known.add(row["session_id"])
        if statuses is not None and agent == "codex" and row["roots"]:
            stamp = row["updated_at"] or row["created_at"]
            if row["session_id"] in turns or (stamp and stamp >= cutoff):
                state = recent_status(row, now, turns)
                if state:
                    statuses.append(dict(state, agent=agent, nativeID=row["session_id"], roots=row["roots"]))
        elif statuses is not None and agent == "dsh" and row["roots"]:
            state = dsh_status(row, now)
            if state:
                statuses.append(dict(state, agent=agent, nativeID=row["session_id"], roots=row["roots"]))
        yield row["roots"], row["updated_at"] or row["created_at"]


def latest_session_activity(statuses=None, known=None):
    latest = {}
    for agent in AGENTS:
        try:
            for roots, stamp in _session_times(agent, Path.home(), statuses, known):
                if stamp:
                    for root in roots:
                        latest[root] = max(latest.get(root, ""), stamp)
        except (OSError, sqlite3.Error, ValueError, TypeError):
            continue
    return latest


def _normalize_remote(url):
    text = (url or "").strip()
    if not text:
        return ""
    for prefix in ("ssh://", "https://", "http://", "git://"):
        if text.lower().startswith(prefix):
            text = text[len(prefix):]
            break
    if "@" in text:
        head, tail = text.split("@", 1)
        if "/" not in head and ":" not in head:
            text = tail
    if ":" in text:
        host, path = text.split(":", 1)
        if "/" not in host and not path.isdigit():
            text = f"{host}/{path}"
    text = text.rstrip("/")
    if text.lower().endswith(".git"):
        text = text[:-4]
    return text.lower()


def _inspect_root(root, home, cache):
    cached = cache.get(root)
    if cached is not None:
        return cached
    status = path_state(root)
    asset_kind, asset_reason, _ = classify_project({"path": root, "status": status}, home=home)
    missing = status in ("missing", "inaccessible", "not-directory")
    noise = asset_reason if asset_kind == "noise" else ("missing_project" if status == "missing" else "")
    git = detect_git_info(root, status=status, home=home) if status == "directory" and asset_kind != "noise" else None
    meta = {
        "path": root,
        "missing": missing,
        "noise": noise,
        "gitKind": (git or {}).get("kind") or "",
        "branch": (git or {}).get("branch") or "",
        "remote": _normalize_remote((git or {}).get("remote_url") or ""),
        "parentRepo": (git or {}).get("parent_repo") or "",
    }
    cache[root] = meta
    return meta


def workspaces():
    inventory, agents, _ = discover()
    names = {item["agent"]: item["display_name"] for item in agents}
    home = Path.home().resolve()
    root_cache = {}
    result = {}
    for row in inventory.records.values():
        if row["kind"] != "native" or row.get("managed_roots"):
            continue
        resource = row.get("resource") or ""
        if _is_mappo_generated_workspace(resource):
            continue
        roots = tuple(row["roots"])
        if not roots or not all(root.startswith("/") for root in roots):
            continue
        ws_file = _local_workspace_file(resource)
        name = row["name"] or Path(roots[0]).name or "/"
        workspace = result.get(roots)
        if workspace is None:
            workspace = {
                "id": stable_id("roots", roots),
                "name": name,
                "roots": roots,
                "sources": [],
                "agents": [],
                "activity": "",
                "workspaceFile": ws_file,
                "_named_from_file": bool(ws_file and row["name"]),
            }
            result[roots] = workspace
        elif ws_file:
            if not workspace["workspaceFile"]:
                workspace["workspaceFile"] = ws_file
            if row["name"] and not workspace["_named_from_file"]:
                workspace["name"] = row["name"]
                workspace["_named_from_file"] = True
        source = _describe_source(row, names)
        if source not in workspace["sources"]:
            workspace["sources"].append(source)
        agent = row.get("agent") or ""
        if agent and agent not in workspace["agents"]:
            workspace["agents"].append(agent)
        workspace["activity"] = max(workspace["activity"], row["last_activity"] or "")
    for item in result.values():
        item.pop("_named_from_file", None)
        root_meta = [_inspect_root(root, home, root_cache) for root in item["roots"]]
        all_missing = bool(root_meta) and all(m["missing"] for m in root_meta)
        ws_noise = root_meta[0]["noise"] if root_meta and all(m["noise"] for m in root_meta) else ""
        item["meta"] = {
            "missing": all_missing,
            "noise": ws_noise,
            "roots": root_meta,
        }
    return sorted(result.values(), key=lambda item: item["activity"], reverse=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        output = workspaces()
    elif len(args) == 3 and args[0] == "hooks" and args[2] in ("status", "enable", "disable", "details"):
        sys.path.insert(0, str(resources))
        from hooks import configure
        output = configure(Path.home(), args[1], args[2])
        if args[2] in ("enable", "disable"):
            output = configure(Path.home(), args[1], "details")
    elif len(args) == 2 and args[0] == "codexState":
        thread, _ = selected_session("codex", "", args[1])
        now = time.time()
        output = recent_status(thread, now, recent_turns(Path.home(), now))
    elif args == ["live"]:
        output = live_activity()
    elif args == ["activity"]:
        output = latest_session_activity()
    elif args[0] == "sessions" and len(args) > 1:
        output = session_headers(args[1:])
    elif args[0] == "read" and len(args) in (4, 5):
        output = transcript(*args[1:])
    else:
        raise SystemExit(2)
    json.dump(output, sys.stdout, ensure_ascii=False)
