---
name: mappo
description: Discover, query, open, audit local macOS Coding Agent workspaces, and read/handoff cross-agent sessions (Codex, Antigravity, Cursor, CodeBuddy, DeepSeek Harness, Claude Code, WorkBuddy, VS Code, Trae) using the read-only Mappo CLI. Use when the user asks what projects they worked on recently across tools, where a local repository or worktree is located, which repositories have duplicate clones, how much disk space rebuildable dependencies or agent sandboxes consume, wants to open a project in its most recently used editor or desktop agent, or pastes a session reference/URI/resume command (e.g. `codex://threads/...`, `codex resume ...`, `conversation://...`, `cursor:<id>`, `codebuddy:<id>`) to continue a conversation from another Coding Agent.
---

# Mappo — Local Coding Agent Workspace Map

Use `mappo` as a deterministic, read-only local workspace index across all Coding Agents, editors, and extensions installed on macOS.

For development in a source checkout, follow `AGENTS.md` and the acceptance scenarios in `specs/`. Run `python3 -B scripts/check.py --plan` to list checks. Run `python3 -B scripts/check.py` for all checks, or append `docs`, `core` or `desktop` to select a scope. Desktop setup, packaging and performance instructions are in `docs/desktop.md`.

## 1. Pre-flight Check (Never Download Silently)

Check whether `mappo` is installed before running commands:

```sh
command -v mappo || [ -x ~/.local/bin/mappo ]
```

- If available at `~/.local/bin/mappo` but not on `PATH`, invoke `~/.local/bin/mappo`.
- If `mappo` is **not installed**, do **not** download binaries silently. Report that `mappo` is missing and share the official install instructions from `https://github.com/shinnnn65/mappo/releases`:

```sh
mkdir -p ~/.local/bin
curl -fsSL https://github.com/shinnnn65/mappo/releases/latest/download/mappo.pyz -o ~/.local/bin/mappo
chmod 755 ~/.local/bin/mappo
~/.local/bin/mappo scan
```

## 2. Read-Only Command Playbook

For current project activity, paths, worktrees, or launcher selection, query without `--indexed` to scan the local sources on demand. This works with the Web UI closed and does not write a new snapshot. Use `--indexed` for an intentional lookup of the last saved snapshot or for historical entries. To reuse one fresh snapshot for several queries, run `mappo scan` once, then query with `--indexed` using the same `--agent` and `--path` scope.

| User intent | Command |
| --- | --- |
| Refresh local index across all tools | `mappo scan --json` |
| Find a repo by name or path fragment | `mappo projects --name <query> --json` or `mappo projects --path-contains <query> --json` |
| Cross-tool recent activity / weekly review | `mappo projects --recent --since 7d --json` |
| Filter by specific Agent / editor | `mappo projects --agent <codex\|cursor\|claude\|antigravity\|codebuddy\|workbuddy\|dsh\|vscode> --json` |
| Inspect project evidence, multi-roots, and sources | `mappo inspect <project_id> --json` |
| List a repository's current Git worktrees | `mappo inspect <project_id> --json` (read `git_worktrees` for path, refs, availability, and current worktree) |
| Audit reclaimable dependencies, duplicate clones & sandboxes | `mappo hygiene --json` |
| Check missing sources or macOS permission issues | `mappo doctor --json` |
| Preview how `mappo open` will launch a project | `mappo open <name-or-id> --dry-run --json` |
| Open a project in its most recent IDE / Agent (on explicit request) | `mappo open <name-or-id>` (or `--with cursor\|codex\|terminal\|finder\|remote`) |
| List recent sessions across Codex, Antigravity, Cursor, CodeBuddy, DeepSeek Harness | `mappo sessions [--project <name-or-path>] [--agent codex\|antigravity\|cursor\|codebuddy\|dsh] [--limit 10] --json` |
| Read & hand off a session from another Agent (accepts `codex://`, `codex resume`, `conversation://`, `<agent>:<id>`, or bare UUID) | `mappo handoff "<ref-or-command>" --turns 6` (or `--json`) |

## 3. Interpretation & Safety Rules

- **Desktop workbench**. Build with `npm --prefix apps/desktop run desktop` using locally provisioned dependencies. macOS can import saved Swift workspaces and preferences, discover multi-root workspaces and read local Cursor, Codex, Antigravity and DeepSeek Harness sessions. Drafts stay in memory. Users paste and send in the target GUI. Cursor and Antigravity IDE can reuse or generate multi-root workspace files. Codex accepts one selected root. Windows and Linux have a manual folder picker pending on-device verification.

- **Respect evidence boundaries**: `kind="native"` indicates an explicit workspace registration; `kind="inferred"` comes from session history or cwd logs and may include temporary task directories; `asset_kind="sandbox"` denotes agent-managed sandboxes or Git worktrees. Do not present sandboxes or inferred cache paths as confirmed standalone projects without checking `mappo inspect`.
- **Respect session coverage**: `mappo sessions` and `mappo handoff` read transcripts strictly on demand without indexing chat bodies into `index.sqlite`. Check `coverage` (`full`, `summary_only`, `meta_and_diffs`, `meta_only`) and surface `limitations` honestly (for example, CodeBuddy CN IDE sessions only expose local metadata and `edit-sessions` file diffs, whereas CodeBuddy CLI, Codex, Antigravity, Cursor, and DeepSeek Harness transcripts expose full turns).
- **Stay strictly read-only by default**: Never run `rm -rf` or delete project directories based on `mappo hygiene` output. Present a concise summary of reclaimable artifact sizes (`node_modules`, `.venv`, `dist`, `target`, etc.) and duplicate clones, and guide the user to run `mappo web` (Organize tab) for interactive preview, on-demand Git safety checks, and reversible macOS Trash cleanup.
- **Keep user privacy intact**: Only surface project paths, branches, timestamps, and tool metadata relevant to the user's request.
