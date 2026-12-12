"""Run real helper executables with isolated metadata directories; never edit agent config."""
import json
import os
import base64
import hashlib
import socket
import threading
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


class HookHelperTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        override = os.environ.get("AGENT_LIGHT_TEST_BIN_DIR")
        cls.binaries = Path(override or subprocess.check_output(
            ["swift", "build", "--show-bin-path"], text=True).strip())

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.env = {**os.environ, "AGENT_LIGHT_CODEX_HOOKS_DIR": str(self.root / "codex"),
                    "AGENT_LIGHT_CLAUDE_HOOKS_DIR": str(self.root / "claude"),
                    "AGENT_LIGHT_COPILOT_HOOKS_DIR": str(self.root / "copilot")}

    def run_hook(self, executable, event, **extra):
        payload = {"session_id": "main", "cwd": str(self.root), "hook_event_name": event,
                   "turn_id": "turn-1", **extra}
        argv = [str(self.binaries / executable)]
        if executable == "AgentCopilotHook":
            argv.append(event)
        return subprocess.run(argv, input=json.dumps(payload),
                              text=True, capture_output=True, env=self.env, timeout=3, check=True)

    def codex_state(self):
        return json.loads((self.root / "codex/main.json").read_text())

    def test_codex_lifecycle_is_observation_only_and_preserves_completion(self):
        expected = [("UserPromptSubmit", "working"), ("PermissionRequest", "needsInput"),
                    ("PostToolUse", "working"), ("Stop", "idle")]
        for event, status in expected:
            result = self.run_hook("AgentCodexHook", event, prompt="private-prompt-canary",
                                   tool_input={"secret": "private-tool-canary"})
            self.assertEqual(json.loads(result.stdout), {})
            self.assertEqual(self.codex_state()["status"], status)
        done = self.codex_state()["completedAt"]
        self.run_hook("AgentCodexHook", "Stop")
        self.assertEqual(self.codex_state()["completedAt"], done)
        self.assertNotIn("canary", (self.root / "codex/main.json").read_text())
        self.run_hook("AgentCodexHook", "UserPromptSubmit", turn_id="turn-2")
        self.run_hook("AgentCodexHook", "Stop", turn_id="turn-2")
        self.assertGreaterEqual(self.codex_state()["completedAt"], done + 1000)

    def test_codex_children_late_events_and_malformed_input_do_not_change_state(self):
        self.run_hook("AgentCodexHook", "Stop")
        before = (self.root / "codex/main.json").read_bytes()
        self.run_hook("AgentCodexHook", "PostToolUse", agent_id="child")
        self.run_hook("AgentCodexHook", "PostToolUse")
        self.run_hook("AgentCodexHook", "FutureEvent")
        result = subprocess.run([str(self.binaries / "AgentCodexHook")], input="bad json",
                                text=True, capture_output=True, env=self.env, timeout=3, check=True)
        self.assertEqual(json.loads(result.stdout), {})
        self.assertEqual((self.root / "codex/main.json").read_bytes(), before)

    def test_unwritable_state_is_fail_open_for_permission_hook(self):
        blocked = self.root / "not-a-directory"
        blocked.write_text("occupied")
        self.env["AGENT_LIGHT_CODEX_HOOKS_DIR"] = str(blocked)
        result = self.run_hook("AgentCodexHook", "PermissionRequest")
        self.assertEqual(json.loads(result.stdout), {})
        self.assertEqual(blocked.read_text(), "occupied")

    def test_claude_child_tool_and_end_cannot_overwrite_or_delete_main_completion(self):
        self.run_hook("AgentClaudeHook", "Stop")
        file = self.root / "claude/main.json"
        before = file.read_bytes()
        for event in ["PostToolUse", "StopFailure", "SessionEnd"]:
            self.run_hook("AgentClaudeHook", event, agent_id="child", agent_type="Explore")
        self.assertEqual(file.read_bytes(), before)
        self.run_hook("AgentClaudeHook", "Notification", notification_type="permission_prompt")
        self.assertEqual(json.loads(file.read_text())["status"], "needsInput")
        self.run_hook("AgentClaudeHook", "Stop")
        self.run_hook("AgentClaudeHook", "SessionEnd")
        state = json.loads(file.read_text())
        self.assertEqual(state["status"], "idle")
        self.assertIsNotNone(state["completedAt"])
        self.assertIsNotNone(state["endedAt"])

    def test_copilot_late_same_second_notification_cannot_overwrite_failure(self):
        self.run_hook("AgentCopilotHook", "sessionEnd", timestamp=1700000000900, reason="error")
        file = self.root / "copilot/main.json"
        before = file.read_bytes()
        self.run_hook("AgentCopilotHook", "notification", timestamp=1700000000100,
                      notification_type="permission_prompt")
        self.assertEqual(file.read_bytes(), before)
        self.assertEqual(json.loads(before)["updatedAt"], 1700000000900)
        self.assertEqual(json.loads(before)["status"], "failed")

    def test_collector_observes_real_hooks_and_does_not_publish_permission_flicker(self):
        status_path = self.root / "status.json"
        env = {**self.env, "AGENT_TRAFFIC_LIGHTS_STATUS_PATH": str(status_path),
               "AGENT_TRAFFIC_LIGHTS_INTERVAL": "0.15", "AGENT_TRAFFIC_LIGHTS_CLAUDE_HOOKS_ENABLED": "1",
               "CODEX_HOME": str(self.root / "c"),
               "CLAUDE_CONFIG_DIR": str(self.root / "isolated-claude")}

        def wait_for(provider, status, *, completion=False, session_id=None):
            end = time.monotonic() + 7
            while time.monotonic() < end:
                if status_path.exists():
                    sessions = json.loads(status_path.read_text())["sessions"]
                    for session in sessions:
                        if (session["provider"] == provider and session["status"] == status
                                and session_id in (None, session["id"])):
                            if not completion or session.get("completedAt"):
                                return session
                time.sleep(0.04)
            self.fail(f"{provider} never reported {status}")

        app_server = StatusServer(Path(env["CODEX_HOME"]))
        self.addCleanup(app_server.close)
        collector = subprocess.Popen([str(self.binaries / "AgentStatusCollector")], env=env)
        try:
            self.run_hook("AgentCodexHook", "UserPromptSubmit")
            wait_for("codex", "working")
            self.run_hook("AgentCodexHook", "PermissionRequest")
            end = time.monotonic() + 2.5
            while time.monotonic() < end:
                snapshot = json.loads(status_path.read_text())
                self.assertNotIn("needsInput", [s["status"] for s in snapshot["sessions"]])
                time.sleep(0.05)
            self.run_hook("AgentCodexHook", "PermissionRequest", session_id="other")
            wait_for("codex", "working", session_id="other")
            app_server.flags = ["waitingOnApproval"]
            self.assertIn("your approval", wait_for("codex", "needsInput", session_id="main")["detail"])
            wait_for("codex", "working", session_id="other")
            app_server.flags = []
            wait_for("codex", "working", session_id="main")
            self.run_hook("AgentCodexHook", "PreToolUse", tool_name="request_user_input")
            wait_for("codex", "working", session_id="main")
            app_server.flags = ["waitingOnUserInput"]
            self.assertIn("your input", wait_for("codex", "needsInput", session_id="main")["detail"])
            # Losing the endpoint must not leave a stale yellow light.
            app_server.close()
            wait_for("codex", "working", session_id="main")

            self.run_hook("AgentClaudeHook", "UserPromptSubmit")
            wait_for("claude-code", "working")
            claude_state = self.root / "claude/main.json"
            before = claude_state.read_bytes()
            self.run_hook("AgentClaudeHook", "PermissionRequest", tool_name="Bash")
            self.assertEqual(claude_state.read_bytes(), before)
            wait_for("claude-code", "working")
            self.run_hook("AgentClaudeHook", "PostToolUse", tool_name="Bash")
            wait_for("claude-code", "working")

            self.run_hook("AgentClaudeHook", "PermissionRequest", tool_name="Bash")
            self.run_hook("AgentClaudeHook", "Notification", notification_type="permission_prompt")
            wait_for("claude-code", "needsInput")
            self.run_hook("AgentClaudeHook", "PostToolUse", tool_name="Bash")
            wait_for("claude-code", "working")

            for tool in ["AskUserQuestion", "ExitPlanMode"]:
                self.run_hook("AgentClaudeHook", "PreToolUse", tool_name=tool)
                self.assertEqual(json.loads(claude_state.read_text())["status"], "needsInput")
                wait_for("claude-code", "needsInput")
                self.run_hook("AgentClaudeHook", "PostToolUse", tool_name=tool)
                wait_for("claude-code", "working")

            self.run_hook("AgentClaudeHook", "Stop")
            self.run_hook("AgentClaudeHook", "SessionEnd")
            wait_for("claude-code", "idle", completion=True)

            timestamp = int(time.time() * 1000)
            self.run_hook("AgentCopilotHook", "sessionEnd", timestamp=timestamp, reason="error")
            self.run_hook("AgentCopilotHook", "notification", timestamp=timestamp - 1,
                          notification_type="permission_prompt")
            wait_for("copilot-cli", "failed")
        finally:
            collector.terminate()
            collector.wait(timeout=3)


class StatusServer:
    """Minimal local WebSocket fixture for Codex's read-only App Server calls."""
    def __init__(self, home):
        directory = home / "app-server-control"
        directory.mkdir(parents=True)
        # macOS bounds Unix socket names; mirror Codex's short-path rendezvous alias.
        self.temp = tempfile.TemporaryDirectory(dir="/tmp")
        path = Path(self.temp.name) / "s"
        (directory / "app-server-control.sock").symlink_to(path)
        self.flags = []
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.bind(str(path))
        self.socket.listen()
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()

    def close(self):
        if self.socket.fileno() >= 0:
            self.socket.close()
            self.temp.cleanup()

    def serve(self):
        while True:
            try:
                stream, _ = self.socket.accept()
            except OSError:
                return
            with stream, stream.makefile("rb") as reader:
                stream.settimeout(1)
                try:
                    self.handle(stream, reader)
                except (OSError, ValueError, IndexError, EOFError):
                    pass

    def handle(self, stream, reader):
        headers = {}
        if not reader.readline().startswith(b"GET "):
            return
        for line in iter(reader.readline, b"\r\n"):
            if not line:
                return
            name, value = line.split(b":", 1)
            headers[name.lower()] = value.strip()
        accept = base64.b64encode(hashlib.sha1(headers[b"sec-websocket-key"] +
                                              b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest())
        stream.sendall(b"HTTP/1.1 101 Switching Protocols\r\nSec-WebSocket-Accept: "
                       + accept + b"\r\n\r\n")
        while True:
            header = reader.read(2)
            if len(header) != 2:
                return
            length = header[1] & 127
            if length == 126:
                length = int.from_bytes(reader.read(2), "big")
            mask = reader.read(4)
            message = json.loads(bytes(b ^ mask[i % 4] for i, b in enumerate(reader.read(length))))
            method = message["method"]
            if method == "initialized":
                continue
            if method == "initialize":
                result = {}
            elif method == "thread/loaded/list":
                result = {"data": ["main", "unrelated"]}
            elif method == "thread/read" and message["params"] == {"threadId": "main", "includeTurns": False}:
                result = {"thread": {"id": "main", "status": {"type": "active", "activeFlags": self.flags}}}
            else:
                return
            payload = json.dumps({"id": message["id"], "result": result}).encode()
            length = bytes([len(payload)]) if len(payload) < 126 else b"\x7e" + len(payload).to_bytes(2, "big")
            stream.sendall(b"\x81" + length + payload)
