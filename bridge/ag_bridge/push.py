"""iOS 推播（APNs）。沒有設定時所有方法都是空動作。"""

from __future__ import annotations

import json
import logging
import time
from pathlib import Path

import jwt

from .config import Config

log = logging.getLogger("ag_bridge.push")


class Pusher:
    def __init__(self, cfg: Config):
        self.cfg = cfg
        self._file = cfg.state_dir / "devices.json"
        self.devices: set[str] = set()
        if self._file.exists():
            try:
                self.devices = set(json.loads(self._file.read_text()))
            except ValueError:
                pass
        self._jwt: tuple[float, str] | None = None
        self._client = None

    @property
    def enabled(self) -> bool:
        return self.cfg.apns_enabled

    def register(self, token: str) -> None:
        self.devices.add(token)
        self._save()

    def unregister(self, token: str) -> None:
        self.devices.discard(token)
        self._save()

    def _save(self) -> None:
        self._file.write_text(json.dumps(sorted(self.devices)))

    def _provider_token(self) -> str:
        if self._jwt and time.time() - self._jwt[0] < 50 * 60:
            return self._jwt[1]
        key = Path(self.cfg.apns_key_path).read_text()
        tok = jwt.encode({"iss": self.cfg.apns_team_id, "iat": int(time.time())}, key,
                         algorithm="ES256", headers={"kid": self.cfg.apns_key_id})
        self._jwt = (time.time(), tok)
        return tok

    async def send(self, title: str, body: str, data: dict, category: str = "") -> None:
        if not self.enabled or not self.devices:
            return
        import httpx  # 選用套件：pip install 'ag-bridge[push]'

        if self._client is None:
            self._client = httpx.AsyncClient(http2=True, timeout=10)
        host = "api.sandbox.push.apple.com" if self.cfg.apns_sandbox else "api.push.apple.com"
        aps: dict = {"alert": {"title": title, "body": body}, "sound": "default"}
        if category:
            aps["category"] = category
        payload = {"aps": aps, **data}
        headers = {
            "authorization": f"bearer {self._provider_token()}",
            "apns-topic": self.cfg.apns_bundle_id,
            "apns-push-type": "alert",
            "apns-priority": "10",
        }
        for device in list(self.devices):
            try:
                r = await self._client.post(f"https://{host}/3/device/{device}", json=payload, headers=headers)
            except Exception as e:
                log.warning("APNs 傳送失敗：%s", e)
                continue
            if r.status_code == 410 or (r.status_code == 400 and "BadDeviceToken" in r.text):
                self.unregister(device)
            elif r.status_code != 200:
                log.warning("APNs 回應 %s：%s", r.status_code, r.text)
