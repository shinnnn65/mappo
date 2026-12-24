import json
import os
import runpy
import shlex
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from contextlib import closing

from mappo.sessions.desktop import dsh_status, read_window, recent_status, recent_turns
from mappo.providers.cursor import cursor_session_db
from mappo.sessions.providers import list_cursor_sessions, read_cursor_session, list_dsh_sessions, read_dsh_session

BRIDGE = Path(__file__).resolve().parents[1] / "apps/desktop/bridge"
PNG = ("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8"
       "/x8AAwMCAO+/aZkAAAAASUVORK5CYII=")


class DesktopSessionsTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name).resolve()
        self.log = self.home / "sample.jsonl"
        self.session = {"agent": "codex", "session_id": "example", "meta": {"rollout_path": str(self.log)}}

    def read(self, cursor=""):
        return read_window(self.home, self.session, lambda *_: {"messages": []}, cursor)

    def write_message(self, blocks):
        self.log.write_text(json.dumps({"type": "response_item", "payload": {
            "type": "message", "role": "user", "content": blocks}}) + "\n")

    def test_message_identity_and_phase_survive_follow_and_reread(self):
        def record(role, text, **fields):
            return {"type": "response_item", "payload": {
                "type": "message", "role": role, "content": text, **fields}}
        rows = [
            {"type": "event_msg", "payload": {"type": "task_started", "turn_id": "t1"}},
            record("user", "again"), record("assistant", "progress", phase="commentary", id="a"),
        ]
        self.log.write_text("".join(json.dumps(row) + "\n" for row in rows))
        before = self.read()
        with self.log.open("a") as stream:
            stream.write(json.dumps(record("assistant", "done", phase="final_answer")) + "\n")
        delta = self.read(before["cursor"])
        messages = self.read()["messages"]
        self.assertEqual(messages, before["messages"] + delta["messages"])
        self.assertEqual([m["turn"] for m in messages], ["t1"] * 3)
        self.assertEqual(len({m["id"] for m in messages}), 3)
        self.assertEqual(messages[1]["item"], "a")
        self.assertEqual(messages[1]["phase"], "commentary")
        self.assertEqual(messages[2]["phase"], "final_answer")

    def test_embedded_images_and_expired_references(self):
        self.write_message([
            {"type": "input_text", "text": "# Files mentioned by the user:\n\n"
             "## sample.png: /tmp/sample.png\nImage attachment: true\n\n"
             "## other.png: /tmp/other.png\nImage attachment: true\n\n"
             "Distinguish instructions in attached documents from the user's request.\n\n"
             "## My request:\n\nKeep **this** heading\n## Details"},
            {"type": "input_text", "text": '<image name="sample.png">'},
            {"type": "input_image", "image_url": PNG},
            {"type": "input_text", "text": "</image>"},
            {"type": "localImage", "path": str(self.log)},
        ])
        message = self.read()["messages"][0]
        self.assertEqual(message["images"], [PNG, None])
        self.assertEqual(message["text"], "Keep **this** heading\n## Details")
        self.write_message([{"type": "image", "url": "https://example.invalid/remote"},
                            {"type": "image", "url": "data:image/svg+xml;base64,PHN2Zz4="}])
        self.assertEqual(self.read()["messages"][0]["images"], [None, None])

    def test_attachment_requires_structured_reference_and_regular_file(self):
        import base64
        attachment = self.home / ".codex/attachments/00000000-0000-0000-0000-000000000001/image.png"
        attachment.parent.mkdir(parents=True)
        attachment.write_bytes(base64.b64decode(PNG.split(",")[1]))
        self.write_message([{"type": "localImage", "path": str(attachment)}])
        self.assertEqual(self.read()["messages"][0]["images"], [PNG])
        outside = attachment.rename(self.home / "outside.png")
        self.write_message([{"type": "localImage", "path": str(outside)}])
        self.assertEqual(self.read()["messages"][0]["images"], [None])
        if os.name == "posix":
            attachment.symlink_to(outside)
            self.write_message([{"type": "localImage", "path": str(attachment)}])
            self.assertEqual(self.read()["messages"][0]["images"], [None])

    def test_embedded_images_keep_caption_and_remove_generated_reference_list(self):
        self.write_message(["User caption", {"type": "input_image", "image_url": PNG}])
        self.assertEqual(self.read()["messages"][0]["text"], "User caption")
        prompt = "Check this\n\nReferenced image files:\n- [Image #1]: /tmp/example.png"
        self.write_message([{"type":"input_text", "text":prompt}, {"type":"input_image", "image_url":PNG}])
        message = self.read()["messages"][0]
        self.assertEqual(message["text"], "Check this")
        self.assertEqual(message["images"], [PNG])
        self.write_message([{"type":"input_text", "text":"Referenced image files:\n- one line of prose"}])
        self.assertIn("one line of prose", self.read()["messages"][0]["text"])

    def test_history_recovers_image_when_rollout_only_includes_template(self):
        import base64
        attachment = self.home / ".codex/attachments/00000000-0000-0000-0000-000000000002/image.png"
        attachment.parent.mkdir(parents=True)
        attachment.write_bytes(base64.b64decode(PNG.split(",")[1]))
        prompt = {"type": "text", "text": "# Files mentioned by the user:\n"
                  "## image.png: /tmp/image.png\nImage attachment: true\n## My request:\nhello"}
        self.write_message([prompt])
        db = self.home / ".codex/thread_history_1.sqlite"
        with closing(sqlite3.connect(db)) as conn:
            conn.execute("CREATE TABLE thread_items(thread_id, item_type, item_json)")
            history = {"content": [prompt, {"type":"localImage", "path":str(attachment)}]}
            conn.execute("INSERT INTO thread_items VALUES('example','userMessage',?)", (json.dumps(history),))
            conn.commit()
        self.assertEqual(self.read()["messages"][0]["images"], [PNG])

    def test_follow_partial_line_append_and_rotation(self):
        self.write_message([{"type": "input_text", "text": "one"}])
        first = self.read()
        chunk = json.dumps({"type": "response_item", "payload": {"type": "message",
                           "role": "assistant", "content": "two"}})
        with self.log.open("a") as stream:
            stream.write(chunk[:20])
        partial = self.read(first["cursor"])
        self.assertTrue(partial["append"])
        self.assertFalse(partial["messages"])
        with self.log.open("a") as stream:
            stream.write(chunk[20:] + "\n")
        second = self.read(partial["cursor"])
        self.assertEqual([m["text"] for m in second["messages"]], ["two"])
        self.assertFalse(self.read(second["cursor"])["messages"])
        self.write_message([{"type": "input_text", "text": "replacement"}])
        fresh = self.read(second["cursor"])
        self.assertFalse(fresh["append"])
        self.assertEqual(fresh["messages"][0]["text"], "replacement")

    def test_recent_history_turns_cover_missing_logs_and_ignore_stale_progress(self):
        now = int(time.time())
        db = self.home / ".codex/thread_history_1.sqlite"
        db.parent.mkdir()
        with closing(sqlite3.connect(db)) as conn:
            conn.execute("CREATE TABLE thread_turns(thread_id, turn_id, status, started_at, completed_at, rollout_ordinal)")
            conn.executemany("INSERT INTO thread_turns VALUES(?,?,?,?,?,?)", [
                ("stale", "a", "inProgress", now - 3600, None, 1),
                ("example", "b", "completed", now - 50, now - 10, 2),
                ("example", "c", "inProgress", now, None, 3),
                ("finished", "d", "interrupted", now - 4000, now, 4),
            ])
            conn.commit()
        turns = recent_turns(self.home, now)
        self.assertNotIn("stale", turns)
        self.assertEqual(turns["finished"]["status"], "interrupted")
        self.assertEqual(recent_status(self.session, now, turns)["status"], "running")
        row = {"type": "event_msg", "payload": {"type": "task_complete", "turn_id": "c"}}
        self.log.write_text(json.dumps(row))
        self.assertEqual(recent_status(self.session, now, turns)["status"], "completed")
        self.assertEqual(list(db.parent.iterdir()), [db])

    def test_live_state_only_uses_explicit_events(self):
        self.write_message([{"type": "input_text", "text": "new"}])
        self.assertIsNone(recent_status(self.session, time.time()))
        for event, status in (("task_started", "running"), ("turn_aborted", "interrupted"),
                              ("task_complete", "completed")):
            with self.log.open("a") as stream:
                stream.write(json.dumps({"type": "event_msg", "payload": {"type": event}}) + "\n")
            self.assertEqual(recent_status(self.session, time.time())["status"], status)
        self.assertIsNone(recent_status(self.session, time.time() + 901))

    def test_cursor_chunked_history_empty_headers_and_workspace_transcript(self):
        db = cursor_session_db(self.home)
        db.parent.mkdir(parents=True)
        with closing(sqlite3.connect(db)) as conn:
            conn.execute("CREATE TABLE composerHeaders(composerId TEXT PRIMARY KEY, value TEXT)")
            conn.execute("CREATE TABLE cursorDiskKV(key TEXT PRIMARY KEY, value BLOB)")
            for cid in ("chunked", "blank", "legacy", "other", "unknown"):
                conn.execute("INSERT INTO composerHeaders VALUES (?, '{}')", (cid,))

            def kv(key, data):
                conn.execute("INSERT INTO cursorDiskKV VALUES (?, ?)", (key, json.dumps(data).encode()))

            kv("composerData:blank", {"status": "none", "headerLog": {"count": 0}})
            kv("composerData:legacy", {"fullConversationHeadersOnly": [{"bubbleId": "a"}]})
            kv("bubbleId:legacy:a", {"type": 1, "text": "legacy"})
            kv("composerData:chunked", {"headerLog": {"count": 3, "chunkCount": 3}})
            for index, role in enumerate((1, 2, 1)):
                kv(f"composerConvHeaders:chunked:{index:06d}", [{"bubbleId": str(index)}])
                kv(f"bubbleId:chunked:{index}", {"type": role, "text": f"message {index}"})
            conn.commit()
        index = {s["session_id"]: s for s in list_cursor_sessions(self.home)}
        self.assertEqual(set(index), {"legacy", "chunked", "other", "unknown"})
        self.assertEqual(list_cursor_sessions(self.home, composer_id="legacy"), [index["legacy"]])
        self.assertEqual(list_cursor_sessions(self.home, composer_id="' OR 1=1"), [])
        self.assertEqual(read_cursor_session(self.home, index["legacy"])["messages"][0]["text"], "legacy")
        result = read_window(self.home, index["chunked"], read_cursor_session)
        self.assertEqual([m["text"] for m in result["messages"]], ["message 0", "message 1", "message 2"])
        path = self.home / ".cursor/projects/multi-root/agent-transcripts/other/other.jsonl"
        path.parent.mkdir(parents=True)
        path.write_text('{"role":"user","message":{"content":"question"}}\n')
        initial = read_window(self.home, index["other"], read_cursor_session)
        self.assertEqual(initial["messages"][0]["text"], "question")
        with path.open("a") as stream:
            stream.write('{"role":"assistant","message":{"content":"answer"}}\n')
        delta = read_window(self.home, index["other"], read_cursor_session, initial["cursor"])
        self.assertTrue(delta["append"])
        self.assertEqual([m["text"] for m in delta["messages"]], ["answer"])
        self.assertEqual(list(db.parent.iterdir()), [db])

    @unittest.skipUnless(sys.platform == "darwin", "macOS desktop hooks")

    def test_dsh_window_keeps_messages_and_uses_file_cursor(self):
        directory = self.home / ".dsh" / "sessions" / "--demo--" / "session-beb4b86b-c09d-472d-8fb6-83b91230611d"
        directory.mkdir(parents=True, exist_ok=True)
        log = directory / "session.v4.jsonl"
        log.write_text(
            "\n".join(
                json.dumps(row)
                for row in (
                    {"type": "session", "version": 4, "id": "session-beb4b86b-c09d-472d-8fb6-83b91230611d",
                     "createdAt": 1798038846498, "cwd": "/demo"},
                    {"type": "user/message", "seq": 4, "time": 1798038848000,
                     "data": {"content": [{"type": "text", "text": "Fix the retry loop"}],
                              "source": {"kind": "user"}}},
                    {"type": "user/message", "seq": 5, "time": 1798038848500,
                     "data": {"content": [{"type": "text", "text": "injected context"}],
                              "source": {"kind": "runtime-context"}}},
                    {"type": "assistant/message", "seq": 6, "time": 1798038849000,
                     "data": {"message": {"role": "assistant", "content": [
                         {"type": "text", "text": "Updated the retry loop."},
                         {"type": "tool-call", "id": "call-1", "name": "bash", "arguments": "{}"}]}}},
                )
            ) + "\n",
            encoding="utf-8",
        )
        rows = list_dsh_sessions(self.home)
        self.assertEqual(len(rows), 1)
        detail = read_window(self.home, rows[0], read_dsh_session)
        self.assertEqual([m["role"] for m in detail["messages"]], ["user", "assistant"])
        self.assertEqual([m["text"] for m in detail["messages"]],
                         ["Fix the retry loop", "Updated the retry loop."])
        token = detail["cursor"]
        self.assertEqual(len(token.split(":")), 5)
        self.assertEqual(detail["append"], False)
        same = read_window(self.home, rows[0], read_dsh_session, token)
        self.assertTrue(same["append"])
        self.assertEqual(same["messages"], [])
        with log.open("a", encoding="utf-8") as stream:
            stream.write(json.dumps({
                "type": "assistant/message", "seq": 8, "time": 1798038850000,
                "data": {"message": {"role": "assistant", "content": [
                    {"type": "text", "text": "Done."}]}}}) + "\n")
        changed = read_window(self.home, rows[0], read_dsh_session, token)
        self.assertNotEqual(changed["cursor"], token)
        self.assertEqual([m["text"] for m in changed["messages"]][-1], "Done.")


    def test_dsh_status_uses_projection_cache(self):
        path = self.home / ".dsh/storages/session_projcache/sessions/session-x.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        session = {"agent": "dsh", "session_id": "x", "meta": {"projcache": str(path)}}
        now = 1798070000
        state = {"openTurnStartSeq": 12, "lastStepStartSeq": 13,
                 "lastStepBoundary": {"kind": "start", "seq": 13}, "lastTurn": 2}
        rows = {"turnBoundary": {"val": state},
                "timeContext": {"val": {"lastMessageTime": now * 1000 - 50}},
                "userQuestions": {"val": {"questions": {"active": [], "settled": []}}}}
        path.write_text(json.dumps({"version": 7, "record": {"rows": rows}}), encoding="utf-8")
        self.assertEqual(dsh_status(session, now)["status"], "running")
        rows["userQuestions"]["val"]["questions"]["active"] = [{"callId": "q", "state": "open"}]
        path.write_text(json.dumps({"version": 7, "record": {"rows": rows}}), encoding="utf-8")
        self.assertEqual(dsh_status(session, now)["status"], "waitingInput")
        rows["userQuestions"]["val"]["questions"]["active"] = []
        rows["turnBoundary"]["val"]["openTurnStartSeq"] = None
        path.write_text(json.dumps({"version": 7, "record": {"rows": rows}}), encoding="utf-8")
        self.assertEqual(dsh_status(session, now)["status"], "completed")
        rows["timeContext"]["val"]["lastMessageTime"] = now * 1000 - 200_000
        path.write_text(json.dumps({"version": 7, "record": {"rows": rows}}), encoding="utf-8")
        self.assertIsNone(dsh_status(session, now))
        self.assertIsNone(dsh_status({"meta": {}}, now))

    def test_hook_snapshot_recovery_expiration_and_out_of_order_events(self):
        hooks = runpy.run_path(str(BRIDGE / "hooks.py"))
        recent = hooks["recent_events"]
        start = hooks["event_data"]("cursor", "beforeSubmitPrompt", {
            "conversation_id": "demo", "workspace_roots": ["/demo"], "generation_id": "first"})
        state = self.home / ".config/mappo/hooks-state.json"
        state.parent.mkdir(parents=True)
        state.write_text("broken")
        recent(self.home, dict(start, prompt="secret"))
        self.assertEqual(recent(self.home), [start])
        self.assertNotIn("secret", state.read_text())
        self.assertEqual(state.stat().st_mode & 0o777, 0o600)
        stop = dict(start, hook="stop", status="completed", roots=[], time=start["time"] + 1)
        recent(self.home, stop)
        recent(self.home, dict(start, time=start["time"] + 2))
        self.assertEqual(recent(self.home), [dict(stop, roots=["/demo"])])
        second = dict(start, turn="second", time=start["time"] + 3)
        recent(self.home, second)
        recent(self.home, dict(stop, time=start["time"] + 4))
        self.assertEqual(recent(self.home), [second])
        state.write_text(json.dumps([dict(start, time=start["time"]-901000),
                                     dict(stop, time=start["time"]-121000)]))
        self.assertEqual(recent(self.home), [])
        self.assertEqual(json.loads(state.read_text())["events"], [])

    @unittest.skipUnless(sys.platform == "darwin", "macOS desktop hooks")
    def test_optional_hooks_round_trip_and_local_delivery(self):
        hooks = runpy.run_path(str(BRIDGE / "hooks.py"))
        configure = hooks["configure"]
        event = hooks["event_data"]
        payload = {"conversationId": "sample", "fullyIdle": False, "toolCall": {"name": "ask_question"},
                   "workspacePaths": ["file:///workspace/hello%20world", "file://server/remote"],
                   "transcriptPath":"/demo/.gemini/antigravity-ide/brain/sample/log.jsonl"}
        self.assertEqual(event("antigravity", "Stop", payload)["status"], "running")
        self.assertEqual(event("antigravity", "Stop", dict(payload, fullyIdle=True,
                                                           continuationActive=True))["status"], "completed")
        self.assertEqual(event("antigravity", "Stop", payload)["variant"], "ide")
        self.assertEqual(event("antigravity", "Stop", payload)["roots"], ["/workspace/hello world"])
        self.assertEqual(event("antigravity", "PreToolUse", payload)["status"], "waitingInput")
        self.assertEqual(event("codex", "PermissionRequest", payload)["status"], "waitingApproval")
        self.assertIsNone(event("codex", "UserPromptSubmit", {
            "session_id": "prewarm", "turn_id": "round", "cwd": "/demo",
            "prompt": "", "transcript_path": None}))
        self.assertIsNone(event("codex", "UserPromptSubmit", {
            "session_id": "prewarm", "turn_id": "round", "cwd": "/demo",
            "prompt": "base", "transcript_path": None}))
        self.assertEqual(event("codex", "UserPromptSubmit", {
            "session_id": "sample", "turn_id": "round", "cwd": "/demo",
            "prompt": "hello", "transcript_path": "/demo/rollout.jsonl"})["status"], "running")
        # Use a short private directory to fit Darwin's Unix socket path limit.
        with tempfile.TemporaryDirectory(dir="/tmp") as folder, socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as channel:
            home = Path(folder).resolve()
            address = home / ".config/mappo/events.sock"
            address.parent.mkdir(parents=True)
            channel.bind(str(address))
            channel.settimeout(2)
            for agent, rel in hooks["FILES"].items():
                path = home / rel
                path.parent.mkdir(parents=True)
                initial = {"unrelated": {"enabled": True}} if agent == "antigravity" else {
                    "hooks": {"Stop": [{"command": "existing"}]}, "version": 1}
                path.write_text(json.dumps(initial))
                self.assertFalse(configure(home, agent, "status"))
                self.assertTrue(configure(home, agent, "enable"))
                first = path.read_bytes()
                if agent == "antigravity":
                    definition = json.loads(first)[hooks["GROUP"]]
                    self.assertTrue(definition["enabled"])
                    self.assertEqual(definition["PreToolUse"][0]["matcher"], "*")
                    self.assertEqual(definition["PostToolUse"][0]["matcher"], "*")
                self.assertTrue(configure(home, agent, "enable"))
                self.assertEqual(path.read_bytes(), first)
                self.assertTrue(configure(home, agent, "status"))
                details = configure(home, agent, "details")
                self.assertTrue(details["enabled"])
                self.assertEqual(details["path"], "~/" + rel)
                self.assertEqual([e["name"] for e in details["events"] if e["installed"]], list(hooks["EVENTS"][agent]))
                partial = json.loads(first)
                group = partial[hooks["GROUP"] if agent == "antigravity" else "hooks"]
                del group[hooks["EVENTS"][agent][0]]
                incomplete = hooks["describe"](partial, agent)
                self.assertFalse(incomplete["enabled"])
                self.assertFalse(incomplete["events"][0]["installed"])
                sample = {
                    "codex": {"session_id": "sample", "turn_id": "round", "cwd": "/demo"},
                    "cursor": {"conversation_id": "sample", "generation_id": "round", "workspace_roots": ["/demo"]},
                    "antigravity": {"conversationId": "sample", "turnId": "round", "workspacePaths": ["file:///demo"]},
                }[agent]
                for name, status in [(hooks["EVENTS"][agent][0], "running"),
                                     (hooks["EVENTS"][agent][-1], "completed")]:
                    command = hooks["handler"](agent, name)
                    command = command.get("hooks", [command])[0]["command"]
                    raw = subprocess.check_output(shlex.split(command), env=dict(os.environ, HOME=str(home)),
                                                  input=json.dumps(dict(sample, prompt="private")).encode())
                    self.assertEqual(json.loads(raw), {"decision": "allow"} if
                                     (agent, name) == ("antigravity", "Stop") else {})
                    data = channel.recv(4096)
                    self.assertNotIn(b"private", data)
                    result = json.loads(data)
                    self.assertEqual([result[k] for k in ("agent", "nativeID", "turn", "roots", "status")],
                                     [agent, "sample", "round", ["/demo"], status])
                self.assertEqual(hooks["recent_events"](home), [result])
                details = configure(home, agent, "details")
                self.assertGreater(details["events"][0]["received"], 0)
                self.assertEqual(details["events"][-1]["received"], result["time"])
                self.assertEqual(details["events"][1]["received"], 0)
                self.assertFalse(configure(home, agent, "disable"))
                self.assertEqual(hooks["recent_events"](home), [])
                self.assertFalse(any(e["received"] for e in configure(home, agent, "details")["events"]))
                self.assertEqual(json.loads(path.read_text()), initial)
                path.write_text("invalid")
                with self.assertRaises(ValueError):
                    configure(home, agent, "enable")
                self.assertEqual(path.read_text(), "invalid")

    @unittest.skipUnless(sys.platform == "darwin", "macOS desktop hooks")
    def test_remove_hooks_strips_every_mappo_entry_and_keeps_other_hooks(self):
        hooks = runpy.run_path(str(BRIDGE / "hooks.py"))
        configure = hooks["configure"]
        handler = hooks["handler"]
        group = hooks["GROUP"]
        for agent, rel in hooks["FILES"].items():
            with tempfile.TemporaryDirectory() as folder:
                home = Path(folder).resolve()
                path = home / rel
                path.parent.mkdir(parents=True)
                initial = ({"unrelated": {"enabled": True}} if agent == "antigravity" else
                           {"hooks": {"Stop": [{"command": "existing"}]}, "version": 1})
                path.write_text(json.dumps(initial))
                self.assertTrue(configure(home, agent, "enable"))
                config = json.loads(path.read_text())
                key = group if agent == "antigravity" else "hooks"
                event = hooks["EVENTS"][agent][0]
                legacy = json.loads(json.dumps(handler(agent, event)))

                def relocate(node):
                    if isinstance(node, dict):
                        for k, value in node.items():
                            if k == "command" and isinstance(value, str) and group in value:
                                node[k] = value.replace("bridge/hooks.py", "old-build/hooks.py")
                            else:
                                relocate(value)
                    elif isinstance(node, list):
                        for value in node:
                            relocate(value)

                relocate(legacy)
                config[key].setdefault(event, []).append(legacy)
                if agent == "antigravity":
                    config[group].setdefault(event, []).append({"hooks": [legacy]})
                path.write_text(json.dumps(config))
                self.assertTrue(configure(home, agent, "remove"))
                self.assertEqual(json.loads(path.read_text()), initial)
                self.assertFalse(configure(home, agent, "remove"))
                self.assertEqual(json.loads(path.read_text()), initial)
