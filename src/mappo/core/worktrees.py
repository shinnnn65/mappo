"""Read local Git worktree registrations for discovered repositories."""

import os
import subprocess
from concurrent.futures import ThreadPoolExecutor

from mappo.core.classify import git_common_dir
from mappo.core.models import path_state


def project_git_root(project):
    git = project.get("git") or {}
    if not git.get("is_git"):
        return None
    if git.get("kind") == "subdir":
        return git.get("parent_repo")
    return project["path"]


def _list_worktrees(root):
    try:
        result = subprocess.run(
            [
                "git", "--no-optional-locks", "-C", root,
                "worktree", "list", "--porcelain", "-z",
            ],
            env={
                key: value for key, value in os.environ.items()
                if not key.startswith("GIT_")
            },
            capture_output=True,
            timeout=3,
            check=True,
        )
    except (OSError, subprocess.SubprocessError):
        return []

    worktrees = []
    for index, record in enumerate(result.stdout.split(b"\0\0")):
        fields = {
            key: value
            for key, _, value in (field.partition(b" ") for field in record.split(b"\0"))
        }
        try:
            path = fields.get(b"worktree", b"").decode("utf-8")
        except UnicodeDecodeError:
            continue
        if not os.path.isabs(path) or b"bare" in fields:
            continue
        branch = fields.get(b"branch", b"").decode("utf-8", errors="replace")
        worktrees.append(
            {
                "path": path,
                "branch": branch.removeprefix("refs/heads/") or None,
                "head": fields.get(b"HEAD", b"").decode("ascii", errors="replace") or None,
                "detached": b"detached" in fields,
                "is_main": index == 0,
                "status": path_state(path),
                "prunable": b"prunable" in fields,
            }
        )
    return worktrees


def annotate_worktrees(projects):
    """Attach worktree metadata without creating new projects or workspace records."""
    repositories = {}
    for project in projects:
        root = project_git_root(project)
        if root and project.get("asset_kind") != "noise":
            common_dir = git_common_dir(root)
            if common_dir:
                repositories.setdefault(common_dir, []).append((root, project))

    groups = list(repositories.values())
    with ThreadPoolExecutor(max_workers=4) as pool:
        listings = pool.map(_list_worktrees, (group[0][0] for group in groups))
        for group, worktrees in zip(groups, listings):
            if not worktrees:
                continue
            paths = [os.path.realpath(tree["path"]) for tree in worktrees]
            for root, project in group:
                current = os.path.realpath(root)
                project["git_worktrees"] = [
                    dict(tree, is_current=path == current)
                    for tree, path in zip(worktrees, paths)
                ]
