"""Local native app bridge. Only a selected session requests message content."""

import json
import sys
from pathlib import Path

resources = Path(__file__).resolve().parent
archive = resources / "mappo.pyz"
sys.path.insert(0, str(archive if archive.exists() else resources.parents[1] / "src"))

from mappo.core.engine import discover
from mappo.core.models import stable_id
from mappo.sessions.handoff import list_sessions
from mappo.sessions.providers import PROVIDERS

AGENTS = ("cursor", "codex", "antigravity")


def session_headers(paths):
    result = {}
    for agent in AGENTS:
        for row in list_sessions(agent=agent, project_paths=paths, limit=None):
            variant = row["source"] if agent == "antigravity" else ""
            key = stable_id("session", agent, variant, row["session_id"])
            result[key] = {
                "id": key, "agent": agent, "nativeID": row["session_id"],
                "variant": variant or "", "title": row["title"], "roots": row["roots"],
                "updated": row["updated_at"] or "", "branch": row["git_branch"],
                "coverage": row["coverage"],
            }
    return sorted(result.values(), key=lambda item: item["updated"], reverse=True)


def transcript(agent, variant, native_id):
    if agent not in AGENTS:
        raise ValueError("Unsupported agent")
    home = Path.home()
    lister, reader = PROVIDERS[agent]
    session = next(item for item in lister(home)
                   if item["session_id"] == native_id
                   and (agent != "antigravity" or item["source"] == variant))
    detail = reader(home, session)
    messages = detail["messages"]
    recent = messages[-100:]
    return {
        "summary": (detail.get("summary") or "")[:8000],
        "limitations": detail.get("limitations") or "",
        "clipped": len(messages) > len(recent) or any(len(m["text"]) > 12000 for m in recent),
        "messages": [{"role": m["role"], "text": m["text"][:12000]} for m in recent],
    }


def workspaces():
    inventory, agents, _ = discover()
    names = {item["agent"]: item["display_name"] for item in agents}
    result = {}
    for row in inventory.records.values():
        if row["kind"] != "native" or row.get("managed_roots"):
            continue
        roots = tuple(row["roots"])
        if not roots or not all(root.startswith("/") for root in roots):
            continue
        workspace = result.setdefault(roots, {
            "id": stable_id("roots", roots),
            "name": row["name"] or Path(roots[0]).name or "/",
            "roots": roots,
            "sources": [],
            "activity": "",
        })
        source = names.get(row["agent"], row["agent"])
        if source not in workspace["sources"]:
            workspace["sources"].append(source)
        workspace["activity"] = max(workspace["activity"], row["last_activity"] or "")
    return sorted(result.values(), key=lambda item: (
        len(item["roots"]) > 1, item["activity"], len(item["roots"])
    ), reverse=True)


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        output = workspaces()
    elif args[0] == "sessions" and len(args) > 1:
        output = session_headers(args[1:])
    elif args[0] == "read" and len(args) == 4:
        output = transcript(*args[1:])
    else:
        raise SystemExit(2)
    json.dump(output, sys.stdout, ensure_ascii=False)
