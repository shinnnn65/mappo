<p align="center">
  <img src="apps/web/icons/mappo.svg" alt="Mappo" width="64" height="64">
</p>

<h1 align="center">Mappo</h1>

<p align="center">
  <strong>Local workspace map, cross-agent session handoff, quick launcher, and safe disk hygiene hub for macOS Coding Agents &amp; IDEs.</strong>
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-first-111111?style=flat-square" alt="macOS">
  <img src="https://img.shields.io/badge/Python-3.9%2B%20stdlib%20only-3776AB?style=flat-square" alt="Python 3.9+ stdlib">
  <img src="https://img.shields.io/badge/Zero%20Dependencies-single--file%20.pyz-1D8348?style=flat-square" alt="Zero Dependencies">
  <img src="https://img.shields.io/badge/License-MIT-0071E3?style=flat-square" alt="MIT License">
</p>

---

**Mappo** inventories every project and workspace touched by your local Coding Agents, editors, and extensions on macOS — giving you a fast local Web UI, an agent-friendly `--json` CLI, one-click launch into the most recently active tool, and safe macOS Trash cleanup for dormant build artifacts, duplicate clones, and agent sandboxes.

<p align="center">
  <img src="docs/screenshots/projects-overview.png" alt="Mappo Projects Overview and Multi-Tool Launcher" width="100%">
</p>

## Why Mappo?

Modern AI-assisted development scatters projects across **5–8 Coding Agents and editors**, multiple local clones, Git worktrees, and temporary sandboxes:

- **One local map across all tools**: Aggregates Codex, Cursor, Claude Code, Antigravity (Desktop / IDE / CLI), CodeBuddy CN, WorkBuddy, DeepSeek Harness, VS Code, Trae, and editor extensions — ordering every project's tools by real `last_activity`.
- **Read-only cross-agent session handoff**: List recent sessions across **Codex, Antigravity, Cursor, CodeBuddy, and DeepSeek Harness**, paste any reference (`codex://threads/...`, `codex resume ...`, `conversation://...`, `<agent>:<id>`), and export a denoised Markdown/JSON context (summary, recent turns, changed files, live Git state) — without ever writing to foreign databases.
- **Safe hygiene, never `rm -rf`**: Finds gigabytes of rebuildable dependencies (`node_modules`, `.venv`, `target`, `.next`, contextual `dist`/`build`), groups duplicate clones of the same Git remote, runs an on-demand Git safety check before deleting whole directories, and moves everything to **macOS Trash** (reversible via Finder).
- **Zero-dependency CLI + Agent Skills**: Runs on stock Python 3.9+ standard library, ships as a single-file `mappo.pyz`, and includes [`skills/mappo/SKILL.md`](skills/mappo/SKILL.md) (plus companion [`skills/project-value-audit/SKILL.md`](skills/project-value-audit/SKILL.md)) so any AI agent can query your workspaces and pick up sessions from other agents.

---

## Screenshots

<table>
  <thead>
    <tr>
      <th width="30%" align="left">Feature</th>
      <th width="70%" align="left">Preview</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top">
        <strong>Project Drawer &amp; Multi-Tool Launcher</strong><br><br>
        Wide right-side overlay with folded editor/agent avatars, separated utility bar, and quick session handoff.
      </td>
      <td>
        <img src="docs/screenshots/project-drawer.png" alt="Mappo Wide Project Drawer and Folded Multi-Tool Launcher" width="100%">
      </td>
    </tr>
    <tr>
      <td valign="top">
        <strong>Cross-Agent Session Handoff</strong><br><br>
        On-demand Codex, Antigravity, Cursor, CodeBuddy &amp; DeepSeek Harness sessions with agent filters and one-click Copy Context / Copy Prompt.
      </td>
      <td>
        <img src="docs/screenshots/session-handoff.png" alt="Mappo Cross-Agent Session Handoff" width="100%">
      </td>
    </tr>
    <tr>
      <td valign="top">
        <strong>Organize &amp; Safe Trash Disk Hygiene</strong><br><br>
        Progressive scan for rebuildable dependencies, duplicate clones, and agent sandboxes — all reversible via macOS Trash.
      </td>
      <td>
        <img src="docs/screenshots/organize-hygiene.png" alt="Mappo Organize and Disk Hygiene" width="100%">
      </td>
    </tr>
  </tbody>
</table>

---

## Supported Tools

| Tool | Local Read-Only Evidence | One-Click Launch |
| --- | --- | --- |
| **Codex** | `state_*.sqlite` (`projects`, `project_roots`, `threads.cwd`) + desktop JSON fallback | `Codex.app` / `ChatGPT.app` (`com.openai.codex`) |
| **Cursor** | `workspaceStorage`, `recentlyOpenedPathsList`, multi-root `.code-workspace`, edit `History` | `Cursor.app` / `cursor` |
| **Claude Code / Desktop** | `.claude.json` projects &amp; `history.jsonl` | `Claude.app` |
| **Antigravity** | `~/.gemini/config/projects/*.json`, `conversation_summaries.db` (Desktop / IDE / CLI), `Antigravity IDE` workspaceStorage | `Antigravity IDE.app` / `Antigravity.app` |
| **CodeBuddy CN / CLI** | `workspaceStorage`, recent list, `codebuddy-sessions.vscdb`, bounded session JSONL edges | `CodeBuddy CN.app` / `codebuddy` |
| **WorkBuddy** | `workbuddy.db` (`workspaces`, `sessions.cwd`) &amp; desktop `sessions.json` | `WorkBuddy.app` |
| **DeepSeek Harness** | `workspace.json` workspaces, `session_projcache` and `sessions/*/session.v4.jsonl.zstd` logs | `DeepSeek Harness.app` |
| **VS Code / Trae / Trae CN** | `workspaceStorage`, `recentlyOpenedPathsList`, multi-root configs, edit `History` | `Visual Studio Code.app` / `Trae.app` / `Trae CN.app` |
| **Editor Extensions** | Host editor workspace DB state keys (GitHub Copilot, Continue, Stagewise, CodeGeeX, Pencil) | Via host editor |
| **Custom Local Tools** | Optional `~/.config/mappo/custom_tools.json` for private/internal extensions and tools | — |

---

## Quick Start

Requires **macOS** and **Python 3.9+** (standard library only, no `pip install` needed).

### Option 1: Install the standalone `mappo.pyz`

Download `mappo.pyz` from [GitHub Releases](https://github.com/shinnnn65/mappo/releases) (or build it from source):

```sh
mkdir -p ~/.local/bin
curl -fsSL https://github.com/shinnnn65/mappo/releases/latest/download/mappo.pyz -o ~/.local/bin/mappo
chmod 755 ~/.local/bin/mappo

mappo --version
mappo scan
mappo web
```

### Option 2: Run from source

```sh
git clone https://github.com/shinnnn65/mappo.git
cd mappo
./mappo scan
./mappo web
```

Build your own single-file zipapp anytime:

```sh
python3 -B scripts/build_release.py dist/mappo.pyz
```

---

## Use as an Agent Skill

Mappo ships with a standard Agent Skill at [`skills/mappo/SKILL.md`](skills/mappo/SKILL.md) compatible with **Claude Code**, **Codex**, **Cursor**, **Antigravity**, and personal agent harnesses.

Once `mappo` is installed and the skill is added to your agent's skills directory, your agent can safely answer questions like:
- *"What projects did I touch in the last 7 days across Codex, Cursor, and Claude?"* → `mappo projects --recent --since 7d --json`
- *"Where is `edge-gateway` cloned on this Mac and which branch is each copy on?"* → `mappo projects --name edge-gateway --json`
- *"How much disk space can I safely reclaim from dormant `node_modules` or agent sandboxes?"* → `mappo hygiene --json`
- *"Open `mappo` in the tool I used most recently."* → `mappo open mappo`
- *"Continue from `codex://threads/01a2170d-...` or `cd '...' && codex resume ...`"* → `mappo handoff "<ref>" --turns 6`

The repository also includes an optional companion skill [`skills/project-value-audit/SKILL.md`](skills/project-value-audit/SKILL.md) for evidence-based portfolio audits on top of `mappo projects` and `mappo hygiene`.

The skill is strictly **read-only by default** — it never downloads binaries silently and never runs `rm -rf`.

---

## CLI Reference

CLI queries scan local sources on demand, even when the Web UI is closed. Add `--indexed` to read the last saved snapshot. To reuse one fresh snapshot for multiple queries, run `mappo scan` first and use the same `--agent` and `--path` scope.

```sh
# Scan and refresh local SQLite index (~/.local/state/mappo/index.sqlite)
mappo scan
mappo scan --json

# Query agents, projects, and workspaces
mappo agents
mappo projects --recent --since 7d
mappo projects --agent cursor --name gateway --json
mappo workspaces --agent codex --recent
mappo inspect <id>

# Launch a project (auto picks the most recently active editor or desktop agent)
mappo open <name-or-id>
mappo open <name-or-id> --with cursor
mappo open <name-or-id> --with codex
mappo open <name-or-id> --with terminal
mappo open <name-or-id> --with remote
mappo open <name-or-id> --dry-run --json

# Cross-agent sessions & read-only context handoff (Codex, Antigravity, Cursor, CodeBuddy, DeepSeek Harness)
mappo sessions --limit 15
mappo sessions --project my-app --json
mappo handoff "codex://threads/01a2170d-4a3f-7893-80a8-73f1ab793f8a" --turns 6
mappo handoff "cd '/path/to/repo' && codex resume 01a2170d-..." --json
mappo handoff cursor:a67d881f | pbcopy

# Read-only disk hygiene & duplicate clone audit
mappo hygiene
mappo hygiene --json

# Organize local metadata (synced with Web UI)
mappo star <project-id>
mappo tag <project-id> core backend
mappo hide <project-id>
mappo link <old-project-id> <new-project-id>

# Diagnose permission or missing-source issues
mappo doctor

# Start local-only Web UI (http://127.0.0.1:4318)
mappo web
mappo web --port 4318 --no-open
```

---

## Local Web UI (`mappo web`)

- **Projects**: Time-grouped view (`Today`, `Last 7 days`, `Last 30 days`, `Dormant 30d+`), clickable `N copies` duplicate pills, reclaimable size hints, tags, favorites, remote workspace grouping, and a wide right-side overlay drawer (`Overview`, `Sessions & Handoff`, `Sources & Links`) with a folded editor/agent avatar launcher bar.
- **Pinned projects**: Use the pin next to a local project's name in card, list, or detail view. Pinned projects that match the current filters appear in a section at the top, and pin status is saved in the local index.
- **Git worktrees**: The Worktrees tab lists each local repository's registered worktrees. Selecting one widens the drawer and lets you inspect unstaged, staged, and untracked changes one file at a time. You can also copy a worktree path or open it in Finder.
- **Recent activity**: Uses the newest timestamp available from each tool's project, edit, and session evidence. Cursor multi-root sessions are attributed to their tracked repositories, or to the workspace's first root when tracking data is unavailable.
- **Automatic refresh**: Rescans the local project index every minute while the page is visible and runs an overdue scan when you return to the page. Use the top-bar refresh button or press `R` to scan immediately.
- **Sessions & Handoff**: On-demand cross-agent session list inside each project drawer with agent filter pills and one-click **Copy Context** (denoised Markdown ready for any chat window) or **Copy Prompt** (1-line instruction for agents with the Mappo Skill).
- **Agents**: Active Coding Agents, editors, and host-attributed editor extensions, plus a collapsible list of detected tools without records.
- **Organize (Hygiene)**: Progressive background scanner for rebuildable dependencies (`node_modules`, `.venv`, `target`, `.next`, contextual `dist`/`build`), Git remote duplicate grouping, and agent sandbox cleanup. Trashing a whole directory runs an on-demand Git safety check (uncommitted changes, untracked files, unpushed commits, stashes, missing remote, local `.env` files) with a one-click fallback to *"Clean dependencies only"*.
- **Keyboard shortcuts**: `/` or `Cmd+K` search, `↑`/`↓` navigate, `Enter` details, `E` open in recent tool, `T` terminal, `O` Finder, `S` star, `R` rescan, `Esc` close.

---

## Privacy, Security & Design Guarantees

- **100% local, zero telemetry**: Never phones home; reads only known local metadata under your user account without `sudo` or Full Disk Access.
- **No chat bodies stored in index**: `index.sqlite` stores only workspace paths and metadata; session transcripts are read strictly on demand when you run `mappo handoff` or preview/copy a session in the Web UI.
- **Read-only WAL-safe SQLite access**: Never creates WAL sidecars in foreign application directories; retries safely on database contention.
- **Localhost-only Web server**: Binds strictly to `127.0.0.1`; every mutating endpoint validates `Host`, `Origin`, and a per-session random `X-Mappo-Token`.
- **Reversible Trash-only cleanup**: Strict path allowlisting rejects symlinks, non-artifact directories, and protected system/home paths; moves items via native macOS Trash (`/usr/bin/trash`) instead of `rm -rf`.

---

## Custom Local Tools (Optional)

To detect private or internal extensions/tools without modifying the codebase, create `~/.config/mappo/custom_tools.json` (or set `MAPPO_CUSTOM_TOOLS`):

```json
{
  "extensions": {
    "my-ext": {
      "name": "My Extension",
      "extension_id": "publisher.my-extension",
      "data_dir": ".my-extension"
    }
  },
  "products": {
    "my-agent": {
      "name": "My Agent",
      "data_dir": ".my-agent",
      "limit": "Local directory detected; workspace index not yet parsed"
    }
  }
}
```

---

## Development

### Cross-platform desktop workbench

The Tauri 2, Rust and Vue 3 desktop workbench lives in `apps/desktop/`. macOS supports automatic discovery, session reading and first-run import of workspaces and preferences from the Swift app. Windows and Linux have a manual folder picker pending on-device verification.

Import, merge and save multi-root workspaces in the sidebar. Changes groups uncommitted diffs by repository and worktree. Use J / K to navigate. Sessions reads local Cursor, Codex, Antigravity and DeepSeek Harness history by directory. DeepSeek Harness run status comes directly from its session projection cache (no hook injection). Copy context or hand off the session to another app. Overview shows current branches and Files browses one folder at a time. Mappo reuses or creates multi-root workspace files for Cursor and Antigravity IDE and offers a folder picker for Codex.

Sessions previews local images and follows appended messages. On macOS, Settings → Workspaces lists which agents Mappo can scan and their session, direct follow-up and hooks capabilities. Settings → Agent Hooks adds or removes status hooks per application. Expand an app to see the configuration path, events managed by Mappo and their last receipt times. Review Codex hooks in Codex before use. Hooks forward only status metadata. Mappo reads messages on demand from local history. Disabling an integration or choosing Remove injection after expanding it deletes the entries Mappo wrote to the application config (other hooks stay) and clears its local status snapshots and receipt times.

Supported Codex threads show a composer for streaming replies, approvals and interruption through the local App Server. Other sessions offer context copying and handoff. The original client may retain the writer after a turn finishes. Copy the draft and open the original thread, or retry after that client releases the thread.

### Agent development and checks

Start with [AGENTS.md](AGENTS.md) and follow the acceptance scenarios in the [workspace](specs/workspace.md), [desktop](specs/desktop.md) or [core](specs/core.md) spec. See [architecture](docs/architecture.md) and the [desktop guide](docs/desktop.md) for dependencies, packaging and benchmarks.

Run these commands from the repository root. Use `docs`, `core` or `desktop` for a narrower check.

```sh
python3 -B scripts/check.py --plan
python3 -B scripts/check.py
```

## License

[MIT License](LICENSE). Built for personal workflow sanity; bug fixes and new read-only tool adapter PRs are welcome.
