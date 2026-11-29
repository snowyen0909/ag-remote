"""agy 的 PreToolUse hook。只用標準函式庫，agy 每次要用工具時執行一次。

- 由橋接伺服器啟動的 agy 會帶 AG_BRIDGE_* 環境變數，這時把請求轉給伺服器等手機核准。
- 你自己在終端機開的 agy 沒有這些變數，hook 回答 "ask"，行為跟沒裝一樣。
- 任何錯誤都回 "ask"，不會卡住 agy。
"""

from __future__ import annotations

import json
import os
import sys
import urllib.request


def main() -> None:
    raw = sys.stdin.read()
    url = os.environ.get("AG_BRIDGE_HOOK_URL")
    secret = os.environ.get("AG_BRIDGE_HOOK_SECRET")
    session = os.environ.get("AG_BRIDGE_SESSION")
    if not (url and secret and session):
        print(json.dumps({"decision": "ask"}))
        return
    try:
        payload = json.loads(raw or "{}")
        req = urllib.request.Request(
            url,
            data=json.dumps({"session": session, "payload": payload}).encode(),
            headers={"Content-Type": "application/json", "X-Hook-Secret": secret},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=290) as resp:
            result = json.loads(resp.read().decode())
        if "decision" not in result:
            raise ValueError("missing decision")
        print(json.dumps(result, ensure_ascii=False))
    except Exception as e:  # noqa: BLE001
        print(json.dumps({"decision": "ask", "reason": f"ag-bridge 無法連線：{e}"}, ensure_ascii=False))


if __name__ == "__main__":
    main()
