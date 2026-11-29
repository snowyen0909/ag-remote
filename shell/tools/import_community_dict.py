#!/usr/bin/env python3
"""匯入社群中文化字典（yiheng8023/antigravity-chinese，MIT 授權），轉成台灣繁體。

用法：
    git clone --depth 1 https://github.com/yiheng8023/antigravity-chinese /tmp/agc
    pip install opencc-python-reimplemented
    python3 shell/tools/import_community_dict.py /tmp/agc

輸出 shell/AGShell/Web/zh-Hant.community.json。App 與 Safari 延伸功能會先載入這份，
再用 zh-Hant.json（AG 遙控 自己的翻譯）覆蓋，最後才是使用者的自訂翻譯。
"""

import json
import re
import subprocess
import sys
from pathlib import Path

from opencc import OpenCC

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "AGShell" / "Web" / "zh-Hant.community.json"


def strip_anchors(rx: str) -> str:
    """translate.js 會自己加上 ^...$，這裡去掉原本的錨點"""
    if rx.startswith("^"):
        rx = rx[1:]
    if rx.endswith("$") and not rx.endswith("\\$"):
        rx = rx[:-1]
    return rx


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    repo = Path(sys.argv[1])
    src = json.loads((repo / "dict" / "zh-CN.json").read_text(encoding="utf-8"))
    commit = subprocess.run(["git", "-C", str(repo), "rev-parse", "--short", "HEAD"],
                            capture_output=True, text=True).stdout.strip()
    cc = OpenCC("s2twp")  # 簡體 → 台灣繁體並轉換用語（例如「软件」→「軟體」）
    # 和 AG 遙控 其他地方的用詞統一
    terms = {"會話": "對話"}

    def tw(text: str) -> str:
        out = cc.convert(text)
        for a, b in terms.items():
            out = out.replace(a, b)
        return out

    exact = {k: tw(v) for k, v in src.get("exact", {}).items() if isinstance(v, str)}
    patterns = []
    for p in src.get("patterns", []):
        rx, rep = p.get("regex"), p.get("replacement")
        if not rx or rep is None:
            continue
        try:
            re.compile(rx)
        except re.error:
            continue  # 只有 JS 支援的語法就略過，避免 App 端出錯
        patterns.append([strip_anchors(rx), tw(rep)])

    out = {
        "_source": "https://github.com/yiheng8023/antigravity-chinese",
        "_commit": commit,
        "_license": "MIT License, Copyright (c) 2026 Antigravity Chinese Localization Contributors",
        "_note": "由 tools/import_community_dict.py 自動產生（簡體轉台灣繁體），請勿手動修改；要改翻譯請改 zh-Hant.json。",
        "dict": exact,
        "patterns": patterns,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"已匯入 {len(exact)} 條逐字翻譯、{len(patterns)} 條規則（commit {commit}）→ {OUT.relative_to(ROOT.parent)}")


if __name__ == "__main__":
    main()
