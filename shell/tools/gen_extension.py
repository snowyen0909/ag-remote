#!/usr/bin/env python3
"""把 App 共用的網頁腳本與設定同步到 Safari 延伸功能。

App 和延伸功能用同一份翻譯字典、介面源和腳本。修改 AGShell/Web/ 底下的檔案後執行：
    python3 shell/tools/gen_extension.py
CI 打包前也會自動執行。
"""

import json
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WEB = ROOT / "AGShell" / "Web"
OUT = ROOT / "SafariExtension" / "Resources"


def main() -> None:
    words: dict = {}
    patterns: list = []
    # 先載入社群字典（MIT），再用 AG 遙控 自己的翻譯覆蓋；自己的規則優先比對
    for name in ("zh-Hant.community.json", "zh-Hant.json"):
        f = WEB / name
        if not f.exists():
            continue
        data = json.loads(f.read_text(encoding="utf-8"))
        words.update(data["dict"])
        patterns = data["patterns"] + patterns
    rules = json.loads((WEB / "default-source.json").read_text(encoding="utf-8"))
    shell_cfg = {"dict": words, "patterns": patterns, "enabled": True}
    config_js = (
        "// 由 tools/gen_extension.py 自動產生，請勿手動修改。\n"
        f"window.__AGSHELL = {json.dumps(shell_cfg, ensure_ascii=False)};\n"
        f"window.__AGSOURCE_RULES = {json.dumps(rules, ensure_ascii=False)};\n"
    )
    (OUT / "config.js").write_text(config_js, encoding="utf-8")
    for name in ("translate.js", "mobile.js", "agsource.js"):
        shutil.copyfile(WEB / name, OUT / name)
    print(f"已更新 {OUT.relative_to(ROOT.parent)}：config.js、translate.js、mobile.js、agsource.js")


if __name__ == "__main__":
    main()
