import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import closing
from pathlib import Path

from mappo.core.engine import scan
from mappo.core.models import activity_time
from mappo.providers.registry import EDITORS, SUPPORT
from mappo.sessions import (
    build_handoff,
    list_sessions,
    parse_session_ref,
    render_handoff_markdown,
    resolve_session,
)


class SessionsTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name).resolve()
        self.repo = self.home / "Code" / "demo-app"
        self.repo.mkdir(parents=True)

    def write(self, rel_path, content):
        path = self.home / rel_path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
        return path

    def _seed_codex(self, tid="01a2170d-4a3f-7893-80a8-73f1ab793f8a", with_history=True):
        db = self.home / ".codex" / "state_5.sqlite"
        db.parent.mkdir(parents=True, exist_ok=True)
        rollout = (
            self.home
            / ".codex"
            / "sessions"
            / "2026"
            / "11"
            / "26"
            / f"rollout-2026-11-26T16-51-16-{tid}.jsonl"
        )
        rollout.parent.mkdir(parents=True, exist_ok=True)
        rollout.write_text(
            "\n".join(
                [
                    json.dumps(
                        {
                            "type": "response_item",
                            "timestamp": "2026-11-26T08:51:16Z",
                            "payload": {
                                "type": "message",
                                "role": "user",
                                "content": [
                                    {"type": "input_text", "text": "<environment_context>noise</environment_context>"}
                                ],
                            },
                        }
                    ),
                    json.dumps(
                        {
                            "type": "response_item",
                            "timestamp": "2026-11-26T08:52:00Z",
                            "payload": {
                                "type": "message",
                                "role": "user",
                                "content": [
                                    {"type": "input_text", "text": "Fix the login retry bug"}
                                ],
                            },
                        }
                    ),
                    json.dumps(
                        {
                            "type": "response_item",
                            "timestamp": "2026-11-26T08:53:00Z",
                            "payload": {
                                "type": "message",
                                "role": "assistant",
                                "content": [
                                    {"type": "output_text", "text": "Updated retry backoff in auth.py"}
                                ],
                            },
                        }
                    ),
                ]
            )
            + "\n",
            encoding="utf-8",
        )
        with closing(sqlite3.connect(db)) as conn:
            conn.executescript(
                """
                CREATE TABLE threads(
                    id TEXT PRIMARY KEY,
                    rollout_path TEXT,
                    cwd TEXT,
                    title TEXT,
                    preview TEXT,
                    first_user_message TEXT,
                    created_at_ms INTEGER,
                    updated_at_ms INTEGER,
                    archived INTEGER,
                    git_branch TEXT,
                    model TEXT,
                    source TEXT,
                    attached_thread_parent_id TEXT
                );
                """
            )
            conn.execute(
                "INSERT INTO threads VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
                (
                    tid,
                    str(rollout),
                    str(self.repo),
                    "Hub message card audit",
                    "Audited 8 card types",
                    "Audit message cards",
                    1795700000000,
                    1795765000000,
                    0,
                    "main",
                    "gpt-6-luna",
                    "vscode",
                    None,
                ),
            )
            conn.commit()

        if with_history:
            hdb = self.home / ".codex" / "thread_history_1.sqlite"
            with closing(sqlite3.connect(hdb)) as conn:
                conn.executescript(
                    """
                    CREATE TABLE thread_items(
                        thread_id TEXT,
                        turn_id TEXT,
                        item_id TEXT,
                        rollout_ordinal INTEGER,
                        created_at_ms INTEGER,
                        item_type TEXT,
                        item_json TEXT
                    );
                    """
                )
                items = [
                    (
                        tid,
                        "t1",
                        "i1",
                        1,
                        1795764000000,
                        "userMessage",
                        json.dumps(
                            {
                                "type": "userMessage",
                                "content": [{"type": "text", "text": "Analyze message cards"}],
                            }
                        ),
                    ),
                    (
                        tid,
                        "t1",
                        "i2",
                        2,
                        1795764100000,
                        "fileChange",
                        json.dumps(
                            {
                                "type": "fileChange",
                                "changes": [{"path": str(self.repo / "docs/cards.md")}],
                            }
                        ),
                    ),
                    (
                        tid,
                        "t1",
                        "i3",
                        3,
                        1795764200000,
                        "agentMessage",
                        json.dumps(
                            {
                                "type": "agentMessage",
                                "text": "Documented 8 card types in docs/cards.md",
                            }
                        ),
                    ),
                ]
                conn.executemany(
                    "INSERT INTO thread_items VALUES (?,?,?,?,?,?,?)", items
                )
                conn.commit()

            mdb = self.home / ".codex" / "memories_v2_1.sqlite"
            with closing(sqlite3.connect(mdb)) as conn:
                conn.executescript(
                    """
                    CREATE TABLE stage1_outputs(
                        thread_id TEXT,
                        rollout_summary TEXT,
                        raw_memory TEXT,
                        rollout_slug TEXT
                    );
                    """
                )
                conn.execute(
                    "INSERT INTO stage1_outputs VALUES (?,?,?,?)",
                    (tid, "Native memory summary for Hub cards.", "", "hub_cards"),
                )
                conn.commit()

    def _seed_antigravity(self, cid="b666995d-6c50-407f-845e-9a5c0843b6e7"):
        base = self.home / ".gemini" / "antigravity"
        db = base / "conversation_summaries.db"
        db.parent.mkdir(parents=True, exist_ok=True)
        with closing(sqlite3.connect(db)) as conn:
            conn.executescript(
                """
                CREATE TABLE conversation_summaries(
                    conversation_id TEXT,
                    title TEXT,
                    preview TEXT,
                    workspace_uris TEXT,
                    last_modified_time TEXT,
                    last_user_input_time TEXT,
                    parent_conversation_id TEXT,
                    step_count INTEGER
                );
                """
            )
            conn.execute(
                "INSERT INTO conversation_summaries VALUES (?,?,?,?,?,?,?,?)",
                (
                    cid,
                    "Mappo session handoff design",
                    "Explored cross-agent handoff",
                    json.dumps([self.repo.as_uri()]),
                    "2026-11-27T07:50:00Z",
                    "2026-11-27T07:49:00Z",
                    None,
                    12,
                ),
            )
            conn.execute(
                "INSERT INTO conversation_summaries VALUES (?,?,?,?,?,?,?,?)",
                (
                    "subagent-1111-2222-3333-444455556666",
                    "Subagent run",
                    "Hidden by default",
                    json.dumps([self.repo.as_uri()]),
                    "2026-11-27T07:55:00Z",
                    None,
                    cid,
                    3,
                ),
            )
            conn.commit()
        transcript = (
            base / "brain" / cid / ".system_generated" / "logs" / "transcript.jsonl"
        )
        transcript.parent.mkdir(parents=True, exist_ok=True)
        transcript.write_text(
            "\n".join(
                [
                    json.dumps(
                        {
                            "type": "USER_INPUT",
                            "created_at": "2026-11-27T07:49:00Z",
                            "content": (
                                "<USER_REQUEST>\nBuild mappo sessions\n</USER_REQUEST>\n"
                                "<ADDITIONAL_METADATA>\nThe current local time is: 2026-11-27.\n</ADDITIONAL_METADATA>"
                            ),
                        }
                    ),
                    json.dumps(
                        {
                            "type": "PLANNER_RESPONSE",
                            "created_at": "2026-11-27T07:49:30Z",
                            "model": "gemini-4-neon",
                            "tool_calls": [{"name": "read_file"}],
                        }
                    ),
                    json.dumps(
                        {
                            "type": "PLANNER_RESPONSE",
                            "created_at": "2026-11-27T07:50:00Z",
                            "model": "gemini-4-neon",
                            "content": "Implemented read-only session handoff.",
                        }
                    ),
                ]
            )
            + "\n",
            encoding="utf-8",
        )
        self.write(f".gemini/antigravity/brain/{cid}/plan.md", "# Plan\n")

    def _seed_cursor(self, cid="fe155621-a9ec-43f1-b26c-cc043384f9a1"):
        wid = "ws-cursor-01"
        self.write(
            SUPPORT / EDITORS["cursor"] / f"User/workspaceStorage/{wid}/workspace.json",
            json.dumps({"folder": self.repo.as_uri()}),
        )
        db = (
            self.home
            / SUPPORT
            / EDITORS["cursor"]
            / "User/globalStorage/state.vscdb"
        )
        db.parent.mkdir(parents=True, exist_ok=True)
        with closing(sqlite3.connect(db)) as conn:
            conn.executescript(
                """
                CREATE TABLE composerHeaders(
                    composerId TEXT,
                    workspaceId TEXT,
                    createdAt INTEGER,
                    lastUpdatedAt INTEGER,
                    isArchived INTEGER,
                    isSubagent INTEGER,
                    value TEXT
                );
                CREATE TABLE cursorDiskKV(key TEXT PRIMARY KEY, value TEXT);
                """
            )
            conn.execute(
                "INSERT INTO composerHeaders VALUES (?,?,?,?,?,?,?)",
                (
                    cid,
                    wid,
                    1795760000000,
                    1795764500000,
                    0,
                    0,
                    json.dumps(
                        {
                            "composerId": cid,
                            "name": "Cursor UI polish",
                            "subtitle": "Tweaked header spacing",
                            "unifiedMode": "agent",
                        }
                    ),
                ),
            )
            conn.commit()
        slug = re.sub(r"[^A-Za-z0-9]+", "-", str(self.repo).lstrip("/")).strip("-")
        tpath = (
            self.home
            / ".cursor"
            / "projects"
            / slug
            / "agent-transcripts"
            / cid
            / f"{cid}.jsonl"
        )
        tpath.parent.mkdir(parents=True, exist_ok=True)
        tpath.write_text(
            "\n".join(
                [
                    json.dumps(
                        {
                            "role": "user",
                            "message": {
                                "content": [
                                    {
                                        "type": "text",
                                        "text": "<available_subagent_types>\nexplore: fast\n</available_subagent_types>",
                                    }
                                ]
                            },
                        }
                    ),
                    json.dumps(
                        {
                            "role": "user",
                            "message": {
                                "content": [
                                    {
                                        "type": "text",
                                        "text": "<timestamp>Fri Nov 27</timestamp>\n<user_query>Tighten sidebar padding</user_query>",
                                    }
                                ]
                            },
                        }
                    ),
                    json.dumps(
                        {
                            "role": "assistant",
                            "message": {
                                "content": [
                                    {"type": "text", "text": "Reduced sidebar padding to 12px."}
                                ]
                            },
                        }
                    ),
                ]
            )
            + "\n",
            encoding="utf-8",
        )

    def _seed_codebuddy(
        self,
        cli_id="ba04b13b-0cba-4fbd-b893-b7626124e60a",
        ide_id="1de0098755d541e1bc6cb6d8cc9b8bd6",
    ):
        cli_jsonl = (
            self.home
            / ".codebuddy"
            / "projects"
            / "demo-app"
            / f"{cli_id}.jsonl"
        )
        cli_jsonl.parent.mkdir(parents=True, exist_ok=True)
        cli_jsonl.write_text(
            "\n".join(
                [
                    json.dumps(
                        {
                            "type": "message",
                            "role": "user",
                            "cwd": str(self.repo),
                            "sessionId": cli_id,
                            "timestamp": "2026-11-27T06:00:00Z",
                            "content": [{"type": "text", "text": "Inspect build script"}],
                        }
                    ),
                    json.dumps(
                        {
                            "type": "message",
                            "role": "assistant",
                            "cwd": str(self.repo),
                            "sessionId": cli_id,
                            "timestamp": "2026-11-27T06:01:00Z",
                            "content": [{"type": "text", "text": "Verified zipapp build."}],
                        }
                    ),
                ]
            )
            + "\n",
            encoding="utf-8",
        )

        cb_support = self.home / SUPPORT / EDITORS["codebuddy"]
        vscdb = cb_support / "codebuddy-sessions.vscdb"
        vscdb.parent.mkdir(parents=True, exist_ok=True)
        with closing(sqlite3.connect(vscdb)) as conn:
            conn.execute("CREATE TABLE ItemTable(key TEXT PRIMARY KEY, value TEXT)")
            conn.execute(
                "INSERT INTO ItemTable VALUES (?,?)",
                (
                    f"session:{ide_id}",
                    json.dumps(
                        {
                            "conversationId": ide_id,
                            "title": "CodeBuddy IDE refactor",
                            "cwd": str(self.repo),
                            "createdAt": 1795750000000,
                            "updatedAt": 1795762000000,
                            "status": "completed",
                        }
                    ),
                ),
            )
            conn.commit()
        self.write(
            SUPPORT
            / EDITORS["codebuddy"]
            / f"User/globalStorage/tencent-cloud.coding-copilot/edit-sessions/{ide_id}.json",
            json.dumps(
                {
                    "conversationId": ide_id,
                    "fileDiffs": {
                        str(self.repo / "src/app.ts"): {"content": "new", "oldContent": "old"}
                    },
                }
            ),
        )


    def _seed_dsh(self, sid="beb4b86b-c09d-472d-8fb6-83b91230611d"):
        directory = self.home / ".dsh" / "sessions" / "--demo--" / f"session-{sid}"
        directory.mkdir(parents=True, exist_ok=True)
        rows = (
            json.dumps(
                {
                    "type": "session",
                    "version": 4,
                    "id": f"session-{sid}",
                    "createdAt": 1798038846498,
                    "cwd": str(self.repo),
                }
            ),
            json.dumps(
                {
                    "type": "session/title",
                    "seq": 3,
                    "time": 1798038847000,
                    "data": {"title": "Fix DSH retry loop"},
                }
            ),
            json.dumps(
                {
                    "type": "user/message",
                    "seq": 4,
                    "time": 1798038848000,
                    "data": {
                        "content": [{"type": "text", "text": "Fix the retry loop"}],
                        "source": {"kind": "user"},
                    },
                }
            ),
            json.dumps(
                {
                    "type": "user/message",
                    "seq": 5,
                    "time": 1798038848500,
                    "data": {
                        "content": [{"type": "text", "text": "<environment_context>noise</environment_context>"}],
                        "source": {"kind": "runtime-context"},
                    },
                }
            ),
            json.dumps(
                {
                    "type": "assistant/message",
                    "seq": 6,
                    "time": 1798038849000,
                    "data": {
                        "turn": 1,
                        "step": 1,
                        "message": {
                            "role": "assistant",
                            "content": [
                                {"type": "reasoning", "text": "private reasoning"},
                                {"type": "text", "text": "Updated the retry loop."},
                                {"type": "tool-call", "id": "call-1", "name": "bash", "arguments": "{}"},
                            ],
                        },
                    },
                }
            ),
        )
        log = directory / "session.v4.jsonl"
        log.write_text("\n".join(rows) + "\n", encoding="utf-8")
        self.write(
            ".dsh/storages/session_projcache/sessions/" + f"session-{sid}.json",
            json.dumps(
                {
                    "version": 7,
                    "record": {
                        "identity": {"createdAt": 1798038846498, "cwd": str(self.repo)},
                        "rows": {
                            "title": {"val": "Fix DSH retry loop"},
                            "timeContext": {"val": {"lastMessageTime": 1798038849000}},
                            "modelSelection": {"val": {"lastUsed": {"model": "deepseek-flash"}}},
                        },
                    },
                }
            ),
        )
        return log

    def test_dsh_session_list_and_handoff(self):
        log = self._seed_dsh()
        rows = list_sessions(home=self.home, project_query="demo-app", limit=10)
        dsh = [row for row in rows if row["agent"] == "dsh"]
        self.assertEqual(len(dsh), 1)
        self.assertEqual(dsh[0]["title"], "Fix DSH retry loop")
        self.assertEqual(dsh[0]["roots"], [str(self.repo)])
        self.assertEqual(dsh[0]["session_id"], "beb4b86b-c09d-472d-8fb6-83b91230611d")
        self.assertEqual(dsh[0]["ref"], "dsh:beb4b86b")
        self.assertEqual(dsh[0]["model"], "deepseek-flash")

        parsed = parse_session_ref("dsh:beb4b86b")
        self.assertEqual((parsed.agent, parsed.session_id), ("dsh", "beb4b86b"))

        handoff, err = build_handoff(dsh[0]["ref"], home=self.home, include_git=False)
        self.assertIsNone(err)
        self.assertEqual(handoff["agent"], "dsh")
        self.assertEqual(handoff["coverage"], "full")
        self.assertEqual(
            [(m["role"], m["text"]) for m in handoff["messages"]],
            [("user", "Fix the retry loop"), ("assistant", "Updated the retry loop.")],
        )
        self.assertNotIn("private reasoning", json.dumps(handoff))
        self.assertNotIn("environment_context", json.dumps(handoff))

        # The compressed v4 log is the default on-disk form.
        zstd = shutil.which("zstd")
        if zstd:
            compressed = log.with_name("session.v4.jsonl.zstd")
            subprocess.run(
                [zstd, "-q", "-f", str(log), "-o", str(compressed)], check=True
            )
            log.unlink()
            again, err = build_handoff(dsh[0]["ref"], home=self.home, include_git=False)
            self.assertIsNone(err)
            self.assertEqual(again["coverage"], "full")
            self.assertEqual(len(again["messages"]), 2)

    def test_parse_session_ref_variants(self):
        r1 = parse_session_ref("codex://threads/01a2170d-4a3f-7893-80a8-73f1ab793f8a")
        self.assertEqual((r1.agent, r1.session_id), ("codex", "01a2170d-4a3f-7893-80a8-73f1ab793f8a"))

        r2 = parse_session_ref(
            "cd '/Users/test/ftp-ai-dev' && codex resume 01a2170d-4a3f-7893-80a8-73f1ab793f8a"
        )
        self.assertEqual(r2.agent, "codex")
        self.assertEqual(r2.session_id, "01a2170d-4a3f-7893-80a8-73f1ab793f8a")
        self.assertEqual(r2.cwd_hint, "/Users/test/ftp-ai-dev")

        r3 = parse_session_ref("conversation://b666995d-6c50-407f-845e-9a5c0843b6e7")
        self.assertEqual((r3.agent, r3.session_id), ("antigravity", "b666995d-6c50-407f-845e-9a5c0843b6e7"))

        r4 = parse_session_ref("cursor:fe155621")
        self.assertEqual((r4.agent, r4.session_id), ("cursor", "fe155621"))

        r5 = parse_session_ref("mappo://session/codebuddy/ba04b13b")
        self.assertEqual((r5.agent, r5.session_id), ("codebuddy", "ba04b13b"))

        with self.assertRaises(ValueError):
            parse_session_ref("not a valid ref at all")

    def test_list_and_handoff_all_four_agents(self):
        self._seed_codex()
        self._seed_antigravity()
        self._seed_cursor()
        self._seed_codebuddy()

        rows = list_sessions(home=self.home, project_query="demo-app", limit=10)
        self.assertEqual(len(rows), 5)
        self.assertEqual(
            {r["agent"] for r in rows},
            {"codex", "antigravity", "cursor", "codebuddy"},
        )

        # Codex handoff via pasted resume command
        codex_h, err = build_handoff(
            f"cd '{self.repo}' && codex resume 01a2170d-4a3f-7893-80a8-73f1ab793f8a",
            home=self.home,
            include_git=False,
        )
        self.assertIsNone(err)
        self.assertEqual(codex_h["agent"], "codex")
        self.assertEqual(codex_h["coverage"], "full")
        self.assertIn("Native memory summary", codex_h["summary"])
        self.assertEqual(len(codex_h["messages"]), 2)
        self.assertEqual(codex_h["changed_files"], [str(self.repo / "docs/cards.md")])
        md = render_handoff_markdown(codex_h)
        self.assertIn("# 跨 Agent 会话交接：Hub message card audit", md)
        self.assertIn("Native memory summary", md)

        # Antigravity handoff via conversation:// URI
        agy_h, _ = build_handoff(
            "conversation://b666995d-6c50-407f-845e-9a5c0843b6e7",
            home=self.home,
            include_git=False,
        )
        self.assertEqual(agy_h["agent"], "antigravity")
        self.assertEqual(agy_h["model"], "gemini-4-neon")
        self.assertEqual(agy_h["messages"][0]["text"], "Build mappo sessions")
        self.assertEqual(len(agy_h["artifacts"]), 1)

        # Cursor handoff via short ref
        cur_h, _ = build_handoff("cursor:fe155621", home=self.home, include_git=False)
        self.assertEqual(cur_h["agent"], "cursor")
        self.assertEqual(cur_h["messages"][0]["text"], "Tighten sidebar padding")
        self.assertEqual(cur_h["messages"][1]["text"], "Reduced sidebar padding to 12px.")

        # CodeBuddy CLI handoff (full) vs IDE handoff (meta_and_diffs)
        cb_cli, _ = build_handoff("codebuddy:ba04b13b", home=self.home, include_git=False)
        self.assertEqual(cb_cli["coverage"], "full")
        self.assertEqual(cb_cli["messages"][0]["text"], "Inspect build script")

        cb_ide, _ = build_handoff("1de0098755d541e1", home=self.home, include_git=False)
        self.assertEqual(cb_ide["coverage"], "meta_and_diffs")
        self.assertEqual(cb_ide["changed_files"], [str(self.repo / "src/app.ts")])
        self.assertIn("edit-sessions", cb_ide["limitations"])

    def test_project_activity_includes_session_metadata_across_agents(self):
        self._seed_codex()
        self._seed_antigravity()
        self._seed_cursor()
        self._seed_codebuddy()
        self.write(".codebuddy/projects/demo-app/updated.jsonl", "\n".join((
            json.dumps({"cwd": str(self.repo), "timestamp": "2026-11-27T08:10:00Z"}),
            json.dumps({"timestamp": "2026-11-27T08:20:00Z"}),
        )))
        self.write(".claude/history.jsonl", json.dumps({
            "project": str(self.repo), "timestamp": "2026-11-27T04:00:00Z"
        }))
        self.write(".workbuddy/app/sessions.json", json.dumps({"sessions": [{
            "workDir": str(self.repo), "resumedAt": "2026-11-27T03:00:00Z"
        }]}))
        self.write(".dsh/storages/session_projcache/sessions/demo.json", json.dumps({
            "record": {
                "identity": {"cwd": str(self.repo), "createdAt": 1795750000000},
                "rows": {
                    "sessionListMetadata": {"val": {"lastPromptAt": 1795763000000}},
                    "timeContext": {"val": {"lastMessageTime": 1795763500000}},
                },
            },
        }))
        codex_db = self.home / ".codex/state_5.sqlite"
        with closing(sqlite3.connect(codex_db)) as conn, conn:
            conn.execute("UPDATE threads SET updated_at_ms = 1795764000555")

        cursor_base = SUPPORT / EDITORS["cursor"] / "User"
        sibling = self.repo.with_name("unrelated")
        sibling.mkdir()
        workspace = self.write("demo.code-workspace", json.dumps({
            "folders": [{"path": str(self.repo)}, {"path": str(sibling)}]
        }))
        self.write(cursor_base / "workspaceStorage/ws-cursor-01/workspace.json",
                   json.dumps({"workspace": workspace.as_uri()}))
        cursor_db = self.home / cursor_base / "globalStorage/state.vscdb"
        with closing(sqlite3.connect(cursor_db)) as conn, conn:
            conn.execute("UPDATE composerHeaders SET lastUpdatedAt = 1795770000000")
            conn.execute("INSERT INTO composerHeaders VALUES (?,?,?,?,?,?,?)", (
                "draft", "ws-cursor-01", None, 1795771000000, 0, 0,
                json.dumps({"isDraft": True}),
            ))
            conn.execute("INSERT INTO composerHeaders VALUES (?,?,?,?,?,?,?)", (
                "archived", "ws-cursor-01", None, 1795763000000, 1, 0,
                json.dumps({"trackedGitRepos": [{"repoPath": str(sibling)}]}),
            ))

        expected_sources = {
            "codex": "threads.updated_at_ms",
            "antigravity": "conversation_summaries.last_modified_time",
            "cursor": "composerHeaders.lastUpdatedAt",
            "codebuddy": "updated.jsonl#last.timestamp",
            "claude": "history.jsonl",
            "workbuddy": "sessions.json#resumedAt",
            "dsh": "timeContext.lastMessageTime",
        }
        for agent, source in expected_sources.items():
            with self.subTest(agent=agent):
                project = next(
                    row for row in scan(self.home, agent)["projects"]
                    if row["path"] == str(self.repo)
                )
                self.assertIn(source, project["activity_source"])

        projects = {row["path"]: row for row in scan(self.home)["projects"]}
        self.assertEqual(projects[str(self.repo)]["last_activity"], activity_time(1795770000000))
        self.assertEqual(projects[str(self.repo)]["agents"][0], "cursor")
        self.assertEqual(projects[str(sibling)]["last_activity"], activity_time(1795763000000))

    def test_codex_rollout_fallback_filters_noise(self):
        self._seed_codex(tid="01a29999-4a3f-7893-80a8-73f1ab793f8a", with_history=False)
        handoff, _ = build_handoff(
            "codex://threads/01a29999-4a3f-7893-80a8-73f1ab793f8a",
            home=self.home,
            include_git=False,
        )
        self.assertEqual(handoff["coverage"], "full")
        self.assertEqual(len(handoff["messages"]), 2)
        self.assertEqual(handoff["messages"][0]["text"], "Fix the login retry bug")

    def test_desktop_bridge_from_source_and_bundled_zipapp(self):
        self._seed_codex()
        other = self.home / "Code" / "docs"
        other.mkdir()
        roots = [str(self.repo), str(other)]
        workspace = self.write(
            "sample.code-workspace", json.dumps({"folders": [{"path": path} for path in roots]})
        )
        self.write(
            SUPPORT / "Cursor/User/workspaceStorage/example/workspace.json",
            json.dumps({"workspace": workspace.as_uri()}),
        )
        recent = self.home / "Code" / "notes"
        recent.mkdir()
        self.write(
            SUPPORT / "Cursor/User/workspaceStorage/recent/workspace.json",
            json.dumps({"folder": recent.as_uri()}),
        )
        self.write(
            SUPPORT / "Cursor/User/History/recent/entries.json",
            json.dumps({"resource": (recent / "notes.md").as_uri(), "entries": [{"timestamp": 1795780000000}]}),
        )
        root = Path(__file__).resolve().parents[1]
        source = root / "apps/desktop/bridge/discover.py"
        bundle = self.home / "bundle"
        bundle.mkdir()
        shutil.copyfile(source, bundle / "discover.py")
        subprocess.run(
            [sys.executable, "-B", root / "scripts/build_release.py", bundle / "mappo.pyz"],
            check=True,
        )
        env = dict(os.environ, HOME=str(self.home), USERPROFILE=str(self.home))
        env.pop("MAPPO_CUSTOM_TOOLS", None)

        def invoke(script, *args):
            return json.loads(subprocess.check_output(
                [sys.executable, "-IB", script, *args], cwd=self.home, env=env
            ))

        for script in (source, bundle / "discover.py"):
            with self.subTest(script=script):
                items = invoke(script)
                item = next(row for row in items if row["roots"] == roots)
                single = next(row for row in items if row["roots"] == [str(recent)])
                self.assertLess(items.index(single), items.index(item))
                self.assertEqual(item["workspaceFile"], str(workspace))
                self.assertEqual(invoke(script, "activity"), {str(self.repo): activity_time(1795765000000)})
                headers = invoke(script, "sessions", *roots)
                self.assertEqual(len(headers), 1)
                header = headers[0]
                self.assertEqual(header["agent"], "codex")
                self.assertNotIn("messages", header)
                self.assertEqual(invoke(script, "sessions", str(other)), [])
                detail = invoke(script, "read", header["agent"], header["variant"], header["nativeID"])
                self.assertTrue(detail["messages"])

    def test_desktop_activity_tracks_new_cursor_session_and_repository(self):
        self._seed_cursor()
        self._seed_codex()
        source = Path(__file__).resolve().parents[1] / "apps/desktop/bridge/discover.py"
        base = SUPPORT / EDITORS["cursor"] / "User"
        other = self.home / "Code" / "docs"
        workspace = self.write("demo.code-workspace", json.dumps({
            "folders": [{"path": str(self.repo)}, {"path": str(other)}]
        }))
        self.write(base / "workspaceStorage/ws-cursor-01/workspace.json",
                   json.dumps({"workspace": workspace.as_uri()}))

        def activity():
            return json.loads(subprocess.check_output(
                [sys.executable, "-IB", source, "activity"], cwd=self.home,
                env=dict(os.environ, HOME=str(self.home), USERPROFILE=str(self.home))
            ))

        self.assertEqual(activity(), {str(self.repo): activity_time(1795765000000)})
        with closing(sqlite3.connect(self.home / base / "globalStorage/state.vscdb")) as conn, conn:
            conn.execute("INSERT INTO composerHeaders VALUES (?,?,?,?,?,?,?)", (
                "new", "ws-cursor-01", 1795770000000, None, 0, 0,
                json.dumps({"trackedGitRepos": [{"repoPath": str(other)}]}),
            ))
        self.assertEqual(activity(), {
            str(self.repo): activity_time(1795765000000), str(other): activity_time(1795770000000)
        })

    def test_desktop_live_activity_drops_ephemeral_codex_prewarm(self):
        tid = "01a2170d-4a3f-7893-80a8-73f1ab793f8a"
        self._seed_codex(tid=tid)
        now = int(time.time() * 1000)
        state = self.home / ".config/mappo/hooks-state.json"
        state.parent.mkdir(parents=True)
        state.write_text(json.dumps({"events": [
            {"agent": "codex", "variant": "", "nativeID": tid, "hook": "UserPromptSubmit",
             "status": "running", "time": now, "turn": "real-turn", "roots": [str(self.repo)]},
            {"agent": "codex", "variant": "", "nativeID": "ephemeral-prewarm",
             "hook": "UserPromptSubmit", "status": "running", "time": now,
             "turn": "prewarm-turn", "roots": [str(self.repo)]},
        ], "received": {}}))
        source = Path(__file__).resolve().parents[1] / "apps/desktop/bridge/discover.py"
        result = json.loads(subprocess.check_output(
            [sys.executable, "-IB", source, "live"], cwd=self.home,
            env=dict(os.environ, HOME=str(self.home), USERPROFILE=str(self.home))
        ))
        self.assertEqual({item["agent"] + ":" + item["nativeID"] for item in result["statuses"]},
                         {"codex:" + tid})

    def test_cli_sessions_and_handoff_e2e(self):
        self._seed_codex()
        root = Path(__file__).resolve().parents[1]
        env = dict(os.environ, HOME=str(self.home), PYTHONPATH=str(root / "src"))
        res_list = subprocess.run(
            [sys.executable, "-m", "mappo", "sessions", "--json"],
            capture_output=True,
            text=True,
            env=env,
            check=True,
        )
        rows = json.loads(res_list.stdout)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["ref"], "codex:01a2170d")

        res_handoff = subprocess.run(
            [
                sys.executable,
                "-m",
                "mappo",
                "handoff",
                "codex://threads/01a2170d-4a3f-7893-80a8-73f1ab793f8a",
                "--no-git",
            ],
            capture_output=True,
            text=True,
            env=env,
            check=True,
        )
        self.assertIn("Hub message card audit", res_handoff.stdout)
        self.assertIn("Documented 8 card types", res_handoff.stdout)

        # Ensure resolve_session returns empty list when missing
        found, candidates = resolve_session("deadbeef1234", home=self.home)
        self.assertIsNone(found)
        self.assertEqual(candidates, [])

    def test_desktop_bridge_attaches_organizer_metadata(self):
        # Create a real repo with origin remote and a linked worktree
        repo = self.home / "Code" / "orbit-core"
        (repo / ".git").mkdir(parents=True)
        (repo / ".git" / "HEAD").write_text("ref: refs/heads/main\n")
        (repo / ".git" / "config").write_text(
            '[remote "origin"]\n\turl = git@example.com:Demo/Orbit-Core.git\n'
        )
        wt = self.home / "Code" / "orbit-core-wt"
        wt.mkdir()
        wt_git = repo / ".git" / "worktrees" / "orbit-core-wt"
        wt_git.mkdir(parents=True)
        (wt_git / "commondir").write_text("../..\n")
        (wt_git / "HEAD").write_text("ref: refs/heads/fix/log\n")
        (wt / ".git").write_text(f"gitdir: {wt_git}\n")

        missing_dir = self.home / "Code" / "gone-project"
        temp_dir = Path("/tmp/mappo-test-temp-dir")
        base = SUPPORT / EDITORS["cursor"] / "User/workspaceStorage"
        for idx, path in enumerate((repo, wt, missing_dir, temp_dir)):
            self.write(base / f"ws-{idx}/workspace.json", json.dumps({"folder": path.as_uri()}))

        root = Path(__file__).resolve().parents[1]
        source = root / "apps/desktop/bridge/discover.py"
        bundle = self.home / "bundle-meta"
        bundle.mkdir()
        shutil.copyfile(source, bundle / "discover.py")
        subprocess.run(
            [sys.executable, "-B", root / "scripts/build_release.py", bundle / "mappo.pyz"],
            check=True,
        )
        env = dict(os.environ, HOME=str(self.home), USERPROFILE=str(self.home))
        env.pop("MAPPO_CUSTOM_TOOLS", None)

        for script in (source, bundle / "discover.py"):
            with self.subTest(script=script):
                items = json.loads(subprocess.check_output(
                    [sys.executable, "-IB", script], cwd=self.home, env=env
                ))
                by_root = {item["roots"][0]: item for item in items if len(item["roots"]) == 1}
                repo_item = by_root[str(repo.resolve())]
                self.assertIn("cursor", repo_item["agents"])
                self.assertFalse(repo_item["meta"]["missing"])
                self.assertEqual(repo_item["meta"]["noise"], "")
                self.assertEqual(repo_item["meta"]["roots"][0]["remote"], "example.com/demo/orbit-core")
                self.assertEqual(repo_item["meta"]["roots"][0]["branch"], "main")

                wt_item = by_root[str(wt.resolve())]
                self.assertEqual(wt_item["meta"]["roots"][0]["gitKind"], "worktree")
                self.assertEqual(wt_item["meta"]["roots"][0]["branch"], "fix/log")
                self.assertEqual(wt_item["meta"]["roots"][0]["remote"], "example.com/demo/orbit-core")

                gone_item = by_root[str(missing_dir)]
                self.assertTrue(gone_item["meta"]["missing"])
                self.assertEqual(gone_item["meta"]["noise"], "missing_project")

                tmp_item = by_root[str(temp_dir.resolve())]
                self.assertEqual(tmp_item["meta"]["noise"], "temp_cache")


if __name__ == "__main__":
    unittest.main()
