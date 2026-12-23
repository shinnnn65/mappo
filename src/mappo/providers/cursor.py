"""Read Cursor session headers for workspace discovery and session listing."""

import json
import os
from pathlib import Path

from mappo.core.io import query, read_json, workspace_json
from mappo.core.models import activity_time, root_path, update_activity
from mappo.providers.registry import EDITORS, SUPPORT


def cursor_session_db(home):
    return home / SUPPORT / EDITORS["cursor"] / "User/globalStorage/state.vscdb"


def _cursor_root(value):
    if not isinstance(value, str) or not value:
        return None
    try:
        return root_path(value)
    except ValueError:
        return None


def _workspace_roots(home, workspace_id=None):
    storage = home / SUPPORT / EDITORS["cursor"] / "User/workspaceStorage"
    mapping = {}
    try:
        if workspace_id is None:
            entries = list(storage.iterdir())
        elif isinstance(workspace_id, str) and workspace_id not in ("", ".", "..") and Path(workspace_id).name == workspace_id:
            entries = [storage / workspace_id]
        else:
            return mapping
    except OSError:
        return mapping
    for folder in entries:
        try:
            obj = read_json(folder / "workspace.json")
            if not isinstance(obj, dict):
                continue
            if obj.get("folder"):
                roots = [_cursor_root(obj["folder"])]
            else:
                config = _cursor_root(obj.get("workspace"))
                if not config:
                    continue
                roots = [config]
                if os.path.isabs(config) and Path(config).is_file():
                    workspace = Path(config)
                    try:
                        folders = workspace_json(workspace).get("folders") or []
                        expanded = []
                        for item in folders:
                            if not isinstance(item, dict):
                                continue
                            value = item.get("uri")
                            if not value and isinstance(item.get("path"), str):
                                value = str(workspace.parent / item["path"])
                            root = _cursor_root(value)
                            if root:
                                expanded.append(root)
                        roots = expanded or roots
                    except (OSError, ValueError, TypeError, AttributeError):
                        pass
            normalized = list(dict.fromkeys(root for root in roots if root))
            if normalized:
                mapping[folder.name] = normalized
        except (OSError, ValueError, TypeError, AttributeError):
            continue
    return mapping


def cursor_session_headers(home, *, include_archived=False, activity_only=False, composer_id=None):
    """Yield session metadata without looking up or reading transcripts."""
    db = cursor_session_db(home)
    if not db.is_file():
        return
    columns = {row[1] for row in query(db, "PRAGMA table_info(composerHeaders)")}
    if "composerId" not in columns:
        return
    clauses = []
    if composer_id is not None:
        clauses.append("composerId = ?")
    if not include_archived or activity_only:
        if "isSubagent" in columns:
            clauses.append("COALESCE(isSubagent, 0) = 0")
    if not include_archived and "isArchived" in columns:
        clauses.append("COALESCE(isArchived, 0) = 0")
    where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
    fields = (
        name if name in columns else "NULL"
        for name in ("workspaceId", "createdAt", "lastUpdatedAt", "isArchived", "value")
    )
    order = "lastUpdatedAt" if "lastUpdatedAt" in columns else "rowid"
    rows = query(
        db, f"SELECT composerId, {', '.join(fields)} FROM composerHeaders {where} ORDER BY {order} DESC",
        (composer_id,) if composer_id is not None else (),
    )
    if not rows:
        return
    workspace_roots = _workspace_roots(home, (rows[0][1] or "") if composer_id is not None else None)
    for session_id, workspace_id, created, updated, archived, raw in rows:
        if not session_id:
            continue
        try:
            header = json.loads(raw or "{}")
        except (ValueError, TypeError):
            header = {}
        if not isinstance(header, dict):
            header = {}
        if header.get("isDraft") and not header.get("name"):
            if not include_archived or activity_only:
                continue
        roots = workspace_roots.get(workspace_id, [])
        identifier = header.get("workspaceIdentifier")
        uri = identifier.get("uri") if isinstance(identifier, dict) else None
        if not roots and isinstance(uri, dict):
            root = _cursor_root(uri.get("external") or uri.get("fsPath"))
            if root:
                roots = [root]
        tracked_roots = []
        tracked = header.get("trackedGitRepos")
        for repo in tracked if isinstance(tracked, list) else ():
            root = _cursor_root(repo.get("repoPath") if isinstance(repo, dict) else repo)
            if root and root not in tracked_roots:
                tracked_roots.append(root)
        yield (
            session_id, workspace_id, created, updated, archived, header, roots, tracked_roots
        )


def cursor_activity(inv):
    db = cursor_session_db(inv.home)
    with inv.source("cursor", db):
        for _, _, created, updated, _, _, roots, tracked_roots in cursor_session_headers(
            inv.home, include_archived=True, activity_only=True
        ):
            updated_at = activity_time(updated)
            stamp = updated_at or activity_time(created)
            if not stamp:
                continue
            field = "lastUpdatedAt" if updated_at else "createdAt"
            source = f"{db}#composerHeaders.{field}"
            # A multi-root window can include unrelated repositories. Prefer
            # session-specific repository paths, otherwise use the primary root.
            for root in tracked_roots or roots[:1]:
                row = inv.add("cursor", "inferred", [root], source)
                update_activity(row, stamp, source)
