"""Bounded, read-only previews of uncommitted changes in a local Git worktree."""

import difflib
import os
import selectors
import stat
import subprocess
import time
from contextlib import ExitStack

_STATUS_LIMIT = 512 * 1024
_PATCH_LIMIT = 192 * 1024
_FILE_LIMIT = 500
_TIMEOUT = 5
_CONFLICTS = {b"DD", b"AU", b"UD", b"UA", b"DU", b"AA", b"UU"}


def _git_output(command, args, limit, *, accept_no_matches=False):
    deadline = time.monotonic() + _TIMEOUT
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_ALLOW_PROTOCOL="", GIT_NO_LAZY_FETCH="1", GIT_TERMINAL_PROMPT="0")
    with subprocess.Popen(
        [*command, *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL, env=env,
    ) as process, selectors.DefaultSelector() as selector:
        try:
            selector.register(process.stdout, selectors.EVENT_READ)
            data = bytearray()
            while len(data) <= limit:
                remaining = deadline - time.monotonic()
                if remaining <= 0 or not selector.select(remaining):
                    raise subprocess.TimeoutExpired(process.args, _TIMEOUT)
                chunk = os.read(process.stdout.fileno(), min(65536, limit + 1 - len(data)))
                if not chunk:
                    code = process.wait(timeout=max(0, deadline - time.monotonic()))
                    if code and not (accept_no_matches and code == 1 and not data):
                        raise subprocess.CalledProcessError(code, process.args)
                    return bytes(data), False
                data.extend(chunk)
            return bytes(data[:limit]), True
        finally:
            if process.poll() is None:
                process.kill()


def _git_command(root):
    command = [
        "git", "--no-pager", "--no-optional-locks", "--literal-pathspecs",
        "-C", root, "-c", "core.fsmonitor=false",
    ]
    keys, truncated = _git_output(
        command,
        ["config", "--null", "--name-only", "--get-regexp", r"^filter\..*\.(clean|process|required)$"],
        _STATUS_LIMIT,
        accept_no_matches=True,
    )
    if truncated:
        raise ValueError("git_config_limit|Git 过滤器配置太大，无法安全预览")
    # Git may run a repository's clean/process filters even for status or diff.
    for key in dict.fromkeys(os.fsdecode(keys).split("\0")):
        if key:
            command.extend(("-c", key + ("=false" if key.endswith(".required") else "=")))
    return command


def _status(command):
    raw, truncated = _git_output(
        command,
        ["status", "--porcelain=v1", "-z", "--untracked-files=all",
         "--ignore-submodules=all", "--find-renames"],
        _STATUS_LIMIT,
    )
    files = []
    entries = iter(raw.split(b"\0")[:-1])
    for entry in entries:
        status = entry[:2]
        if len(entry) < 4:
            continue
        original = next(entries, None) if b"R" in status or b"C" in status else None
        if (b"R" in status or b"C" in status) and original is None:
            break
        try:
            path = entry[3:].decode("utf-8")
            old_path = original.decode("utf-8") if original else None
        except UnicodeDecodeError:
            continue
        if status == b"??":
            changes = [("untracked", "?")]
        elif status in _CONFLICTS:
            changes = [("conflict", "U")]
        else:
            changes = [
                (group, chr(code))
                for group, code in zip(("staged", "unstaged"), status)
                if code != ord(" ")
            ]
        for group, code in changes:
            files.append({
                "path": path, "group": group, "status": code,
                "old_path": old_path if code in {"R", "C"} else None,
            })
        if len(files) > _FILE_LIMIT:
            return files[:_FILE_LIMIT], True
    return files, truncated


def _untracked_patch(root, path):
    parts = path.split("/")
    if any(part in {"", ".", ".."} for part in parts):
        raise ValueError("invalid_file|文件不在工作树内")
    dir_flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    with ExitStack() as opened:
        directory = os.open(root, dir_flags)
        opened.callback(os.close, directory)
        for part in parts[:-1]:
            directory = os.open(part, dir_flags, dir_fd=directory)
            opened.callback(os.close, directory)
        try:
            fd = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
        except OSError:
            return "", False, "该新增文件目前无法预览，可能是符号链接或已被移走。"
        with os.fdopen(fd, "rb") as file:
            if not stat.S_ISREG(os.fstat(file.fileno()).st_mode):
                return "", False, "仅支持预览普通文本文件。"
            data = file.read(_PATCH_LIMIT + 1)
    if len(data) > _PATCH_LIMIT:
        return "", True, "该新增文件过大，无法预览。"
    if b"\0" in data:
        return "", False, "二进制文件无法预览。"
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return "", False, "文件无法按 UTF-8 文本预览。"
    patch = "".join(difflib.unified_diff([], text.splitlines(keepends=True), "/dev/null", f"b/{path}"))
    return patch, False, "" if patch else "空文件"


def worktree_changes(root, *, file=None, group=None):
    command = _git_command(root)
    files, truncated = _status(command)
    if file is None:
        return {"files": files, "truncated": truncated}

    change = next((row for row in files if row["path"] == file and row["group"] == group), None)
    if change is None:
        raise LookupError("这项改动已不存在，请刷新文件列表")
    if group == "untracked":
        patch, truncated, message = _untracked_patch(root, file)
    else:
        args = [
            "diff", "--no-color", "--no-ext-diff", "--no-textconv",
            "--ignore-submodules=all", "--find-renames", "--unified=3",
        ]
        if group == "staged":
            args.append("--cached")
        elif group == "conflict":
            args.append("--cc")
        paths = [change["old_path"], file] if change["old_path"] else [file]
        raw, truncated = _git_output(command, [*args, "--", *paths], _PATCH_LIMIT)
        patch = raw.decode("utf-8", errors="replace")
        message = "" if patch else "当前没有可预览的文本差异。"
    return {"patch": patch, "truncated": truncated, "message": message}
