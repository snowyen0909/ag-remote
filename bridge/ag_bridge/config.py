"""設定檔讀取。"""

from __future__ import annotations

import re
import secrets
import tomllib
from dataclasses import dataclass, field
from pathlib import Path


def _expand(p: str) -> Path:
    return Path(p).expanduser().resolve()


@dataclass
class Workspace:
    name: str
    path: Path

    def to_json(self) -> dict:
        return {"name": self.name, "path": str(self.path)}


@dataclass
class Config:
    host: str = "127.0.0.1"
    port: int = 8787
    state_dir: Path = field(default_factory=lambda: _expand("~/.ag-bridge"))
    secret: str = ""

    google_client_ids: list[str] = field(default_factory=list)
    allowed_emails: list[str] = field(default_factory=list)
    token_days: int = 30

    agy_binary: str = "agy"
    agy_mode: str = "auto"
    agy_model: str = ""
    agy_extra_args: list[str] = field(default_factory=list)
    pty_stdout: bool = False

    workspaces: list[Workspace] = field(default_factory=list)

    approval_timeout: float = 240
    auto_allow_commands: list[re.Pattern] = field(default_factory=list)
    allow_decision: str = "auto_approve"
    when_no_device: str = "deny"

    apns_enabled: bool = False
    apns_team_id: str = ""
    apns_key_id: str = ""
    apns_key_path: Path | None = None
    apns_bundle_id: str = ""
    apns_sandbox: bool = True

    hook_secret: str = field(default_factory=lambda: secrets.token_urlsafe(32))

    def workspace(self, name: str) -> Workspace | None:
        return next((w for w in self.workspaces if w.name == name), None)


def load_config(path: str | Path) -> Config:
    data = tomllib.loads(Path(path).read_text(encoding="utf-8"))
    s, a, g = data.get("server", {}), data.get("auth", {}), data.get("agy", {})
    ap, pn = data.get("approvals", {}), data.get("apns", {})

    cfg = Config(
        host=s.get("host", "127.0.0.1"),
        port=int(s.get("port", 8787)),
        state_dir=_expand(s.get("state_dir", "~/.ag-bridge")),
        google_client_ids=list(a.get("google_client_ids", [])),
        allowed_emails=[e.strip().lower() for e in a.get("allowed_emails", [])],
        token_days=int(a.get("token_days", 30)),
        agy_binary=g.get("binary", "agy"),
        agy_mode=g.get("mode", "auto"),
        agy_model=g.get("model", ""),
        agy_extra_args=list(g.get("extra_args", [])),
        pty_stdout=bool(g.get("pty_stdout", False)),
        workspaces=[Workspace(w["name"], _expand(w["path"])) for w in data.get("workspaces", [])],
        approval_timeout=float(ap.get("timeout_seconds", 240)),
        auto_allow_commands=[re.compile(p) for p in ap.get("auto_allow_commands", [])],
        allow_decision=ap.get("allow_decision", "auto_approve"),
        when_no_device=ap.get("when_no_device", "deny"),
        apns_enabled=bool(pn.get("enabled", False)),
        apns_team_id=pn.get("team_id", ""),
        apns_key_id=pn.get("key_id", ""),
        apns_key_path=_expand(pn["key_path"]) if pn.get("key_path") else None,
        apns_bundle_id=pn.get("bundle_id", ""),
        apns_sandbox=bool(pn.get("sandbox", True)),
    )
    if not cfg.allowed_emails:
        raise ValueError("[auth] allowed_emails 不能是空的，否則任何 Google 帳號都能登入。")
    if not cfg.google_client_ids:
        raise ValueError("[auth] google_client_ids 不能是空的。")
    if cfg.allow_decision not in ("auto_approve", "allow"):
        raise ValueError("[approvals] allow_decision 只能是 auto_approve 或 allow")
    if cfg.when_no_device not in ("deny", "ask"):
        raise ValueError("[approvals] when_no_device 只能是 deny 或 ask")
    cfg.secret = s.get("secret") or _load_or_create_secret(cfg.state_dir)
    return cfg


def _load_or_create_secret(state_dir: Path) -> str:
    state_dir.mkdir(parents=True, exist_ok=True)
    f = state_dir / "secret"
    if f.exists():
        return f.read_text().strip()
    value = secrets.token_urlsafe(48)
    f.write_text(value)
    f.chmod(0o600)
    return value
