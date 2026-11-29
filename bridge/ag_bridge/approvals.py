"""工具核准：agy 的 PreToolUse hook 會呼叫橋接伺服器，伺服器把請求送到手機並等待回覆。"""

from __future__ import annotations

import asyncio
import json
import time
import uuid
from dataclasses import dataclass, field
from typing import Awaitable, Callable

from .config import Config


def summarize_tool(name: str, args: dict) -> str:
    if not isinstance(args, dict):
        return str(args)[:300]
    for k in ("CommandLine", "command", "Command", "cmd"):
        if isinstance(args.get(k), str):
            return args[k][:500]
    for k in ("TargetFile", "AbsolutePath", "path", "file_path", "Path"):
        if isinstance(args.get(k), str):
            return f"{name}: {args[k]}"
    return json.dumps(args, ensure_ascii=False)[:300]


@dataclass
class Approval:
    id: str
    session_id: str
    tool: str
    args: dict
    summary: str
    cwd: str = ""
    created_at: float = field(default_factory=time.time)
    status: str = "pending"  # pending | allowed | denied | expired
    future: asyncio.Future | None = None

    def to_json(self) -> dict:
        return {"id": self.id, "sessionId": self.session_id, "tool": self.tool, "args": self.args,
                "summary": self.summary, "cwd": self.cwd, "createdAt": self.created_at,
                "status": self.status}


class ApprovalCenter:
    def __init__(self, cfg: Config, broadcast: Callable[[dict], Awaitable[None]],
                 has_listener: Callable[[], bool],
                 notify: Callable[[Approval], Awaitable[None]],
                 set_session_status: Callable[[str, str], Awaitable[None]]):
        self.cfg = cfg
        self.broadcast = broadcast
        self.has_listener = has_listener
        self.notify = notify
        self.set_session_status = set_session_status
        self.pending: dict[str, Approval] = {}

    def list(self) -> list[dict]:
        return [a.to_json() for a in self.pending.values()]

    async def request(self, session_id: str, payload: dict) -> dict:
        call = payload.get("toolCall") or {}
        tool = call.get("name", "")
        args = call.get("args") or {}
        summary = summarize_tool(tool, args)

        if tool == "run_command" and any(p.search(summary) for p in self.cfg.auto_allow_commands):
            return {"decision": self.cfg.allow_decision, "reason": "符合自動允許規則"}

        if not self.has_listener():
            if self.cfg.when_no_device == "ask":
                return {"decision": "ask"}
            return {"decision": "deny", "reason": "沒有手機可以核准，已自動拒絕"}

        loop = asyncio.get_running_loop()
        a = Approval(id=uuid.uuid4().hex[:12], session_id=session_id, tool=tool, args=args,
                     summary=summary, cwd=str(args.get("Cwd", "")) if isinstance(args, dict) else "",
                     future=loop.create_future())
        self.pending[a.id] = a
        await self.set_session_status(session_id, "waiting_approval")
        await self.broadcast({"type": "approval", "approval": a.to_json()})
        asyncio.create_task(self._safe_notify(a))
        try:
            allowed = await asyncio.wait_for(asyncio.shield(a.future), self.cfg.approval_timeout)
            a.status = "allowed" if allowed else "denied"
        except asyncio.TimeoutError:
            allowed = False
            a.status = "expired"
        finally:
            self.pending.pop(a.id, None)
            await self.broadcast({"type": "approval_resolved", "id": a.id, "status": a.status})
            await self.set_session_status(session_id, "running")
        if allowed:
            return {"decision": self.cfg.allow_decision, "reason": "已由手機核准"}
        reason = "手機逾時未回應" if a.status == "expired" else "使用者在手機上拒絕"
        return {"decision": "deny", "reason": reason}

    def resolve(self, approval_id: str, allow: bool) -> bool:
        a = self.pending.get(approval_id)
        if not a or not a.future or a.future.done():
            return False
        a.future.set_result(allow)
        return True

    async def _safe_notify(self, a: Approval) -> None:
        try:
            await self.notify(a)
        except Exception:  # 推播失敗不影響核准流程
            pass
