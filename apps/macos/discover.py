"""Emit only the local root sets needed by the native workspace picker."""

import json
import sys
from pathlib import Path

resources = Path(__file__).resolve().parent
archive = resources / "mappo.pyz"
sys.path.insert(0, str(archive if archive.exists() else resources.parents[1] / "src"))

from mappo.core.engine import discover
from mappo.core.models import stable_id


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
    json.dump(workspaces(), sys.stdout)
