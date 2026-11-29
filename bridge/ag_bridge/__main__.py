"""指令列入口：ag-bridge serve / setup-hooks / remove-hooks。"""

from __future__ import annotations

import argparse
import json
import shlex
import sys
from pathlib import Path

HOOK_NAME = "ag-remote-approval"


def _hooks_file(project: str | None) -> Path:
    if project:
        return Path(project).expanduser().resolve() / ".agents" / "hooks.json"
    return Path("~/.gemini/config/hooks.json").expanduser()


def setup_hooks(project: str | None, matcher: str) -> None:
    f = _hooks_file(project)
    f.parent.mkdir(parents=True, exist_ok=True)
    data = json.loads(f.read_text()) if f.exists() else {}
    command = f"{shlex.quote(sys.executable)} -m ag_bridge.hook"
    data[HOOK_NAME] = {
        "PreToolUse": [
            {"matcher": matcher, "hooks": [{"type": "command", "command": command, "timeout": 300}]}
        ]
    }
    f.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    print(f"已寫入 {f}")
    print("在 agy 裡輸入 /hooks 可以確認是否載入。")


def remove_hooks(project: str | None) -> None:
    f = _hooks_file(project)
    if not f.exists():
        print("沒有找到 hooks.json")
        return
    data = json.loads(f.read_text())
    if data.pop(HOOK_NAME, None) is None:
        print("hooks.json 裡沒有 AG 遙控的 hook")
        return
    f.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    print(f"已從 {f} 移除")


def main() -> None:
    p = argparse.ArgumentParser(prog="ag-bridge", description="AG 遙控 橋接伺服器")
    sub = p.add_subparsers(dest="cmd", required=True)
    sp = sub.add_parser("serve", help="啟動伺服器")
    sp.add_argument("-c", "--config", default="config.toml")
    hp = sub.add_parser("setup-hooks", help="安裝 agy 的核准 hook")
    hp.add_argument("--project", help="只裝在這個專案（寫入 <專案>/.agents/hooks.json）")
    hp.add_argument("--matcher", default="run_command", help="要攔截的工具名稱（預設 run_command）")
    rp = sub.add_parser("remove-hooks", help="移除核准 hook")
    rp.add_argument("--project")
    args = p.parse_args()

    if args.cmd == "serve":
        from .config import load_config
        from .server import run

        try:
            cfg = load_config(args.config)
        except (OSError, ValueError) as e:
            sys.exit(f"設定檔錯誤：{e}")
        run(cfg)
    elif args.cmd == "setup-hooks":
        setup_hooks(args.project, args.matcher)
    elif args.cmd == "remove-hooks":
        remove_hooks(args.project)


if __name__ == "__main__":
    main()
