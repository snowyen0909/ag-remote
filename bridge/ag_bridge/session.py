"""管理 agy 子程序：一個工作階段 = 一個以 stream-json 模式執行的 agy。

agy 的 stream-json 事件（init / step_update / result）會被整理成 App 好顯示的
「項目」（user / agent / tool / error），每次變動都廣播給已連線的手機。
"""

from __future__ import annotations

import asyncio
import json
import os
import re
import signal
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Awaitable, Callable

from .config import Config, Workspace

Broadcast = Callable[[dict], Awaitable[None]]

_ANSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07]*\x07")
_MAX_TOOL_OUTPUT = 20_000


def _now() -> float:
    return time.time()


@dataclass
class Session:
    id: str
    workspace: str
    path: Path
    title: str
    model: str = ""
    created_at: float = field(default_factory=_now)
    updated_at: float = field(default_factory=_now)
    status: str = "stopped"  # starting | idle | running | waiting_approval | stopped | error
    conversation_id: str = ""
    items: list[dict] = field(default_factory=list)
    seq: int = 0
    turn: int = 0
    last_error: str = ""
    proc: asyncio.subprocess.Process | None = None
    _index: dict[str, int] = field(default_factory=dict)
    _turn_has_text: bool = False
    _stderr_tail: list[str] = field(default_factory=list)

    def summary(self) -> dict:
        last = next((i for i in reversed(self.items) if i["kind"] in ("agent", "user")), None)
        return {
            "id": self.id,
            "workspace": self.workspace,
            "title": self.title,
            "model": self.model,
            "status": self.status,
            "conversationId": self.conversation_id,
            "createdAt": self.created_at,
            "updatedAt": self.updated_at,
            "lastSeq": self.seq,
            "preview": (last or {}).get("text", "")[:120],
            "lastError": self.last_error,
        }

    def to_disk(self) -> dict:
        return {
            "id": self.id, "workspace": self.workspace, "path": str(self.path), "title": self.title,
            "model": self.model, "createdAt": self.created_at, "updatedAt": self.updated_at,
            "conversationId": self.conversation_id, "items": self.items, "seq": self.seq,
            "turn": self.turn,
        }

    @classmethod
    def from_disk(cls, d: dict) -> "Session":
        s = cls(id=d["id"], workspace=d["workspace"], path=Path(d["path"]), title=d["title"],
                model=d.get("model", ""), created_at=d["createdAt"], updated_at=d["updatedAt"],
                conversation_id=d.get("conversationId", ""), items=d.get("items", []),
                seq=d.get("seq", 0), turn=d.get("turn", 0))
        s._index = {it["id"]: n for n, it in enumerate(s.items)}
        # 上次關機時還沒結束的項目標成已結束
        for it in s.items:
            if it.get("state") == "ACTIVE":
                it["state"] = "DONE"
        return s


class SessionManager:
    def __init__(self, cfg: Config, broadcast: Broadcast):
        self.cfg = cfg
        self.broadcast = broadcast
        self.sessions: dict[str, Session] = {}
        self._dir = cfg.state_dir / "sessions"
        self._dir.mkdir(parents=True, exist_ok=True)
        self._readers: dict[str, list[asyncio.Task]] = {}
        self.on_turn_done: Callable[[Session, dict], Awaitable[None]] | None = None

    # ---------- 持久化 ----------
    def load(self) -> None:
        for f in sorted(self._dir.glob("*.json")):
            try:
                s = Session.from_disk(json.loads(f.read_text(encoding="utf-8")))
                self.sessions[s.id] = s
            except (OSError, ValueError, KeyError):
                continue

    def save(self, s: Session) -> None:
        tmp = self._dir / f"{s.id}.json.tmp"
        tmp.write_text(json.dumps(s.to_disk(), ensure_ascii=False), encoding="utf-8")
        tmp.replace(self._dir / f"{s.id}.json")

    # ---------- 對外操作 ----------
    def list(self) -> list[dict]:
        return sorted((s.summary() for s in self.sessions.values()),
                      key=lambda x: x["updatedAt"], reverse=True)

    def get(self, sid: str) -> Session | None:
        return self.sessions.get(sid)

    async def create(self, ws: Workspace, title: str = "", model: str = "") -> Session:
        s = Session(id=uuid.uuid4().hex[:12], workspace=ws.name, path=ws.path,
                    title=title.strip() or f"{ws.name} 的工作", model=model.strip())
        self.sessions[s.id] = s
        self.save(s)
        await self._emit_session(s)
        return s

    async def send(self, sid: str, text: str) -> None:
        s = self.sessions[sid]
        if s.proc is None or s.proc.returncode is not None:
            await self._start(s)
        item = self._upsert(s, f"u{s.turn}-{uuid.uuid4().hex[:6]}", kind="user", text=text, state="DONE")
        await self.broadcast({"type": "item", "sessionId": s.id, "item": item})
        s.status = "running"
        s._turn_has_text = False
        line = json.dumps({"event": "user", "message": {"content": text}}, ensure_ascii=False)
        assert s.proc and s.proc.stdin
        s.proc.stdin.write((line + "\n").encode())
        await s.proc.stdin.drain()
        await self._emit_session(s)

    async def interrupt(self, sid: str) -> None:
        s = self.sessions[sid]
        if s.proc and s.proc.returncode is None:
            s.proc.send_signal(signal.SIGINT)

    async def stop(self, sid: str) -> None:
        s = self.sessions[sid]
        if s.proc and s.proc.returncode is None:
            s.proc.stdin and s.proc.stdin.close()
            try:
                await asyncio.wait_for(s.proc.wait(), 5)
            except asyncio.TimeoutError:
                s.proc.kill()

    async def delete(self, sid: str) -> None:
        await self.stop(sid)
        self.sessions.pop(sid, None)
        (self._dir / f"{sid}.json").unlink(missing_ok=True)
        await self.broadcast({"type": "session_deleted", "sessionId": sid})

    async def set_status(self, sid: str, status: str) -> None:
        s = self.sessions.get(sid)
        if s and s.status != status:
            s.status = status
            await self._emit_session(s)

    async def shutdown(self) -> None:
        for sid in list(self.sessions):
            await self.stop(sid)

    # ---------- 子程序 ----------
    def _args(self, s: Session) -> list[str]:
        args = [self.cfg.agy_binary, "--input-format", "stream-json", "--output-format", "stream-json"]
        if self.cfg.agy_mode:
            args += ["--mode", self.cfg.agy_mode]
        model = s.model or self.cfg.agy_model
        if model:
            args += ["--model", model]
        if s.conversation_id:
            args += ["--conversation", s.conversation_id]
        return args + self.cfg.agy_extra_args

    async def _start(self, s: Session) -> None:
        if not s.path.is_dir():
            raise FileNotFoundError(f"工作區資料夾不存在：{s.path}")
        s.status = "starting"
        s.last_error = ""
        s._stderr_tail = []
        await self._emit_session(s)
        env = os.environ | {
            "AG_BRIDGE_HOOK_URL": f"http://127.0.0.1:{self.cfg.port}/internal/hook",
            "AG_BRIDGE_HOOK_SECRET": self.cfg.hook_secret,
            "AG_BRIDGE_SESSION": s.id,
        }
        master = None
        if self.cfg.pty_stdout:
            import pty
            import tty
            master, slave = pty.openpty()
            tty.setraw(slave)
            stdout = slave
        else:
            stdout = asyncio.subprocess.PIPE
        s.proc = await asyncio.create_subprocess_exec(
            *self._args(s), cwd=str(s.path), env=env,
            stdin=asyncio.subprocess.PIPE, stdout=stdout, stderr=asyncio.subprocess.PIPE,
            start_new_session=True,
        )
        if master is not None:
            os.close(stdout)  # 子程序已繼承
            reader = await self._pty_reader(master)
        else:
            reader = s.proc.stdout
        tasks = [
            asyncio.create_task(self._read_stdout(s, reader)),
            asyncio.create_task(self._read_stderr(s)),
        ]
        self._readers[s.id] = tasks
        asyncio.create_task(self._wait_exit(s, tasks))

    async def _pty_reader(self, master: int) -> asyncio.StreamReader:
        loop = asyncio.get_running_loop()
        reader = asyncio.StreamReader(limit=16 * 1024 * 1024)
        await loop.connect_read_pipe(lambda: asyncio.StreamReaderProtocol(reader),
                                     os.fdopen(master, "rb", 0))
        return reader

    async def _read_stdout(self, s: Session, reader: asyncio.StreamReader) -> None:
        while True:
            try:
                raw = await reader.readline()
            except (OSError, ValueError):  # pty 在子程序結束時會丟 EIO
                break
            if not raw:
                break
            line = _ANSI.sub("", raw.decode("utf-8", "replace")).strip()
            start = line.find("{")
            if start < 0:
                continue
            try:
                ev = json.loads(line[start:])
            except json.JSONDecodeError:
                continue
            await self.handle_event(s, ev)

    async def _read_stderr(self, s: Session) -> None:
        assert s.proc and s.proc.stderr
        async for raw in s.proc.stderr:
            text = raw.decode("utf-8", "replace").rstrip()
            if text:
                s._stderr_tail = (s._stderr_tail + [text])[-20:]

    async def _wait_exit(self, s: Session, tasks: list[asyncio.Task]) -> None:
        assert s.proc
        code = await s.proc.wait()
        await asyncio.gather(*tasks, return_exceptions=True)
        s.proc = None
        if code not in (0, -signal.SIGINT, 130) and s.status != "stopped":
            tail = "\n".join(s._stderr_tail[-5:])
            hint = ""
            if re.search(r"auth|login|sign.?in|credential", tail, re.I):
                hint = "\n請先在電腦上執行一次 `agy` 完成 Google 登入。"
            s.last_error = f"agy 結束（代碼 {code}）{hint}\n{tail}".strip()
            self._upsert(s, f"e{s.turn}-{uuid.uuid4().hex[:6]}", kind="error", text=s.last_error, state="DONE")
            s.status = "error"
        else:
            s.status = "stopped"
        self.save(s)
        await self._emit_session(s)

    # ---------- 事件轉換 ----------
    async def handle_event(self, s: Session, ev: dict) -> None:
        kind = ev.get("event")
        if kind == "init":
            if s.status == "starting":
                s.status = "idle"
            await self._emit_session(s)
        elif kind == "step_update":
            await self._on_step(s, ev)
        elif kind == "result":
            await self._on_result(s, ev)

    async def _on_step(self, s: Session, ev: dict) -> None:
        if ev.get("conversation_id") and not s.conversation_id:
            s.conversation_id = ev["conversation_id"]
        step_type = ev.get("step_type")
        key = f"t{s.turn}-s{ev.get('step_index', 0)}"
        state = ev.get("state", "ACTIVE")
        if s.status not in ("running", "waiting_approval"):
            s.status = "running"
            await self._emit_session(s)
        if step_type == "agent_response":
            delta = ev.get("text_delta") or ""
            if delta:
                s._turn_has_text = True
            item = self._upsert(s, key, kind="agent", state=state, append_text=delta)
        elif step_type == "tool":
            info = ev.get("tool_info") or {}
            fields = {"kind": "tool", "state": state,
                      "toolName": ev.get("tool_name") or info.get("name", "")}
            if "parameters" in info:
                fields["params"] = info["parameters"]
            if info.get("output") is not None:
                out = info["output"] if isinstance(info["output"], str) else json.dumps(info["output"], ensure_ascii=False)
                fields["output"] = out[-_MAX_TOOL_OUTPUT:]
            if info.get("error"):
                err = info["error"]
                fields["error"] = err.get("message", str(err)) if isinstance(err, dict) else str(err)
            if ev.get("duration_seconds") is not None:
                fields["durationSeconds"] = ev["duration_seconds"]
            item = self._upsert(s, key, **fields)
        else:
            return  # user_input / checkpoint 不顯示
        await self.broadcast({"type": "item", "sessionId": s.id, "item": item})

    async def _on_result(self, s: Session, ev: dict) -> None:
        if ev.get("conversation_id"):
            s.conversation_id = ev["conversation_id"]
        response = ev.get("response") or ""
        if response and not s._turn_has_text:
            item = self._upsert(s, f"t{s.turn}-final", kind="agent", text=response, state="DONE")
            await self.broadcast({"type": "item", "sessionId": s.id, "item": item})
        if ev.get("error") or ev.get("status") in ("ERROR", "INVALID"):
            msg = ev.get("error") or f"狀態：{ev.get('status')}"
            item = self._upsert(s, f"t{s.turn}-error", kind="error", text=msg, state="DONE")
            await self.broadcast({"type": "item", "sessionId": s.id, "item": item})
        # 收尾：本回合仍標示 ACTIVE 的項目一律結束
        prefix = f"t{s.turn}-"
        for it in s.items:
            if it["id"].startswith(prefix) and it.get("state") == "ACTIVE":
                it["state"] = "DONE"
                s.seq += 1
                it["seq"] = s.seq
                await self.broadcast({"type": "item", "sessionId": s.id, "item": it})
        s.turn += 1
        s.status = "idle"
        self.save(s)
        await self._emit_session(s)
        if self.on_turn_done:
            await self.on_turn_done(s, ev)

    def _upsert(self, s: Session, key: str, append_text: str = "", **fields) -> dict:
        s.seq += 1
        s.updated_at = _now()
        if key in s._index:
            item = s.items[s._index[key]]
        else:
            item = {"id": key, "kind": fields.get("kind", "agent"), "text": "", "createdAt": s.updated_at}
            s._index[key] = len(s.items)
            s.items.append(item)
        item.update(fields)
        if append_text:
            item["text"] = item.get("text", "") + append_text
        item["seq"] = s.seq
        return item

    async def _emit_session(self, s: Session) -> None:
        await self.broadcast({"type": "session", "session": s.summary()})
