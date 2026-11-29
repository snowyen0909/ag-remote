# AG 遙控

這個 repo 有兩個版本：

| 版本 | 資料夾 | 做法 |
|---|---|---|
| **網頁殼版（A）** | `shell/` | 原生 App 包住官方 https://antigravity.google.com，加上繁中翻譯與手機樣式。不用架伺服器。 |
| 自架橋接版（B） | `bridge/` + `ios/` | 電腦上跑橋接伺服器，App 是完整原生介面。下面大部分說明是這個版本。 |

## 網頁殼版：用法

App 有三種用法，底部分頁切換：

- **Safari（推薦）**：在 iPhone 內建的 Safari 開官方網頁，**沿用你在 Safari 已登入的 Google 帳號**。App 內附的 Safari 延伸功能會把介面翻成中文、改成手機排版，核准請求會在底部變成大按鈕。第一次要到「設定 → App → Safari → 延伸功能」打開「AG 遙控」，並允許 antigravity.google.com 與 antigravity.static.usercontent.goog。
- **App 內**：原生介面，資料由「介面源」從官方網頁讀出（概念同「閱讀」App 的書源）。需要在 App 內另外登入一次。
- **網頁**：App 內瀏覽器直接顯示中文化後的官方網頁。

翻譯字典結合兩個來源：社群專案 [antigravity-chinese](https://github.com/yiheng8023/antigravity-chinese)（MIT，轉成台灣繁體，見 `THIRD_PARTY_NOTICES.md`），以及 `shell/AGShell/Web/zh-Hant.json`（優先）。更新社群字典：

```bash
git clone --depth 1 https://github.com/yiheng8023/antigravity-chinese /tmp/agc
pip install opencc-python-reimplemented
python3 shell/tools/import_community_dict.py /tmp/agc
python3 shell/tools/gen_extension.py
```

## 網頁殼版：安裝 IPA

每次 `shell/` 有變更，GitHub Actions 會自動編譯一份**未簽名**的 IPA。到 repo 的 **Actions → 打包 IPA → 最新一次 → Artifacts** 下載 `AGShell-unsigned-ipa`。

未簽名的 IPA 要先用你的 Apple ID 重新簽名才能安裝：

1. 電腦安裝 [Sideloadly](https://sideloadly.io/)（Windows / Mac），iPhone 用傳輸線接上電腦。
2. 把 `AGShell-unsigned.ipa` 拖進 Sideloadly，輸入 Apple ID，按 Start。
3. iPhone：**設定 → 隱私權與安全性 → 開發者模式** 打開（會要求重新開機）。再到 **設定 → 一般 → VPN 與裝置管理**，信任你的 Apple ID。
4. 免費 Apple ID 簽的 App 7 天後會失效，再用 Sideloadly 簽一次即可。付費開發者帳號是 1 年。

### 使用說明

- 打開後就是官方的遠端控制頁。用你在電腦 Antigravity 登入的同一個 Google 帳號登入，登入狀態會保留。
- 只翻譯按鈕、選單等介面文字。agy 的回覆、程式碼和終端機內容維持原文。
- **設定 → 未翻譯的文字**：列出畫面上還沒翻到的英文，可以複製成 JSON 範本。填好中文後貼到 **自訂翻譯**，馬上生效。也可以直接改 `shell/AGShell/Web/zh-Hant.json`，推上 GitHub 就會重新打包。
- 外部連結會用 Safari 開啟。往下拉可以重新整理。

### 限制

- **Google 登入可能被擋**：Google 會限制在 App 內嵌瀏覽器裡登入。如果看到「這個瀏覽器或應用程式可能不安全」，代表這條路走不通，請改用 Safari 的「加入主畫面」或自架橋接版（B）。
- **沒有推播**：官方的推播只支援用 Safari「加入主畫面」的網頁 App，iOS 不讓內嵌瀏覽器收網頁推播。
- 翻譯字典是依常見介面用語整理的，官方介面改版後可能需要補字。

用 iPhone 遠端操作電腦上的 **Google Antigravity CLI（`agy`）**。介面全中文，用 Google 帳號登入，agy 要執行指令時會推播到手機，讓你按「允許／拒絕」。

```
┌──────────────┐   HTTPS / WebSocket    ┌────────────────────┐  stdin/stdout   ┌──────────┐
│  iPhone App  │ ─────────────────────▶ │  ag-bridge（電腦） │ ──────────────▶ │   agy    │
│  SwiftUI     │ ◀───────────────────── │  Python / aiohttp  │ ◀────────────── │ headless │
└──────────────┘   (Tailscale Serve)    └────────────────────┘   stream-json    └──────────┘
       ▲                                     ▲      │                              │
       │ APNs 推播（選用）                     │      └── 驗證 Google 登入            │ PreToolUse hook
       └─────────────────────────────────────┘                                     ▼
                                              ◀──────── 核准請求 ─────────  ag_bridge.hook
```

- **電腦端 `bridge/`**：用官方的 headless 模式（`agy --input-format stream-json --output-format stream-json`）啟動 agy，把事件整理成對話內容推給手機。透過 agy 官方的 PreToolUse hook 攔截指令，等手機核准。
- **手機端 `ios/`**：SwiftUI 原生 App（iOS 17+）。用 Google 官方 SDK 登入，畫面包含工作階段列表、對話、待核准、設定。
- **設計系統 `design-system/`**：用 ui-ux-pro-max 產生，深色 OLED 風格。

> 只用 agy 官方公開的 headless 模式和 hooks，不讀取、也不轉用 Antigravity 的登入憑證。

---

## 需要準備

| 項目 | 說明 |
|---|---|
| 電腦 | macOS 或 Linux，已安裝 `agy`，而且**先在終端機執行一次 `agy` 完成登入** |
| Python | 3.11 以上 |
| Mac + Xcode 16 以上 | 編譯 App 到 iPhone 一定要有 |
| Tailscale（建議） | 讓手機在外面也能安全連回電腦，並自動提供 HTTPS |
| Google Cloud 專案 | 免費，用來建立 Google 登入的 OAuth 用戶端 |
| Apple Developer 帳號 | **選用**。免費 Apple ID 也能裝到手機（7 天要重簽），但推播需要付費帳號 |

---

## 第一步：建立 Google 登入用戶端

1. 到 [Google Cloud Console](https://console.cloud.google.com/) 建一個專案。
2. **API 和服務 → OAuth 同意畫面**：使用者類型選「外部」，發布狀態保持「測試中」，在「測試使用者」加入你的 Gmail。
3. **API 和服務 → 憑證 → 建立憑證 → OAuth 用戶端 ID**：
   - 應用程式類型：**iOS**
   - 套件 ID：你要用的 Bundle ID，例如 `com.yourname.agremote`
4. 記下**用戶端 ID**（`xxxx.apps.googleusercontent.com`），等一下電腦端和 App 都要填。

## 第二步：電腦端橋接伺服器

```bash
cd bridge
python3 -m venv .venv && source .venv/bin/activate
pip install '.[push]'

cp config.example.toml config.toml
# 編輯 config.toml：
#   [auth] google_client_ids = 剛剛的用戶端 ID
#   [auth] allowed_emails    = 你的 Gmail
#   [[workspaces]]           = 允許手機操作的專案資料夾

ag-bridge setup-hooks      # 安裝核准 hook 到 ~/.gemini/config/hooks.json
ag-bridge serve -c config.toml
```

- hook 只對 ag-bridge 啟動的 agy 生效。你自己在終端機開的 agy 不受影響。
- 預設只攔截 `run_command`。agy 用 `auto` 模式時，工作區內的檔案編輯會自動進行。想攔截別的工具：`ag-bridge setup-hooks --matcher <工具名稱>`。
- 移除 hook：`ag-bridge remove-hooks`

### 讓手機連得到（Tailscale）

1. 電腦和 iPhone 都安裝 [Tailscale](https://tailscale.com/)，登入同一個帳號。
2. 電腦上執行：

   ```bash
   tailscale serve --bg 8787
   ```

3. 它會顯示一個網址，例如 `https://my-mac.tail1234.ts.net`。這就是 App 要填的伺服器網址。

伺服器只聽 `127.0.0.1`，只有你的 Tailscale 網路連得到，而且有 HTTPS。**不要**把 `host` 改成 `0.0.0.0` 直接開到公網。

## 第三步：編譯 iOS App

在 Mac 上：

```bash
brew install xcodegen
cd ios
cp Config.example.xcconfig Config.xcconfig
# 編輯 Config.xcconfig：Bundle ID、Team ID、Google 用戶端 ID 與反轉後的 ID
xcodegen generate
open AGRemote.xcodeproj
```

接著在 Xcode 選你的 iPhone，按 ▶︎ 執行。第一次要到 iPhone 的「設定 → 一般 → VPN 與裝置管理」信任開發者。

> **沒有付費 Apple Developer 帳號？** 把 `project.yml` 裡的 `entitlements:` 整段刪掉再 `xcodegen generate`，否則會簽章失敗。這樣沒有推播，但 App 開著時仍會即時看到核准請求。

## 第四步（選用）：iOS 推播

App 在背景時，iOS 會切斷連線，核准請求要靠推播：

1. [Apple Developer → Keys](https://developer.apple.com/account/resources/authkeys/list) 建一把勾選 **Apple Push Notifications service (APNs)** 的金鑰，下載 `.p8`。
2. 放到 `~/.ag-bridge/AuthKey.p8`，在 `config.toml` 填 `[apns]`：`enabled = true`、`team_id`、`key_id`、`bundle_id`。
3. 用 Xcode 直接安裝的版本，`sandbox = true`；TestFlight 版改 `false`。

推播通知上可以直接長按，選「允許」或「拒絕」。

---

## 使用方式

1. 打開 App，輸入伺服器網址，按「使用 Google 帳號登入」。
2. 點右上角 ＋，選工作區，寫下要 agy 做的事，按「開始」。
3. 對話畫面會即時顯示 agy 的回覆和工具使用。工具卡片點一下可以展開參數和輸出。
4. agy 要執行指令時，會出現黃框的核准卡片和推播。
5. 執行中可以按紅色 ■ 中斷。中斷後再送訊息，會用 `--conversation` 接續同一段對話。

## 設定檔重點（`bridge/config.toml`）

| 設定 | 說明 |
|---|---|
| `agy.mode` | `auto`：安全動作自動執行；`default`：指令都要核准 |
| `agy.pty_stdout` | 如果你的 agy 版本在非終端機環境下沒有輸出（官方 issue #76），改成 `true` |
| `approvals.auto_allow_commands` | 符合這些正規表示式的指令直接允許，不打擾手機 |
| `approvals.timeout_seconds` | 手機多久沒回就視為拒絕（要小於 hook 的 300 秒） |
| `approvals.allow_decision` | 手機按允許時回給 agy 的值：`auto_approve`（預設）或 `allow` |
| `approvals.when_no_device` | 沒有手機在線也沒有推播裝置時：`deny` 或 `ask` |

## 安全設計

- Google ID token 由伺服器向 Google 驗證簽章，並檢查 `aud` 是你的用戶端 ID、`email_verified`，以及 email 是否在白名單內。
- 驗證通過後，伺服器簽發自己的 App 憑證（預設 30 天），存在 iPhone 的 Keychain。
- 手機只能選設定檔列出的工作區，不能指定任意路徑。
- hook 端點只接受本機連線，並且要帶每次啟動隨機產生的密鑰。
- hook 連不到伺服器時回 `ask`，交回給 agy 自己的規則處理，不會卡住 agy。

## 已知限制

- 只支援 **Antigravity CLI（agy）**。Antigravity IDE 和 2.0 桌面版目前不會執行 PreToolUse hook，也沒有公開的 headless 介面。
- agy 的 stream-json 和 hook 格式是依照 2026 年 11 月的官方文件實作。橋接伺服器的測試用模擬的 agy 執行；請先在你的 agy 版本上實際跑一次，有問題時看伺服器的 log。
- iOS 程式碼尚未在 Xcode 上編譯過，第一次編譯可能需要小修正。

## 開發

```bash
cd bridge
pip install -e '.[dev,push]'
pytest -q        # 使用 tests/fake_agy.py 模擬 agy
```

### API 一覽

| 方法 | 路徑 | 說明 |
|---|---|---|
| GET | `/api/health` | 健康檢查（不需登入） |
| POST | `/api/auth/google` | `{idToken}` → `{token, user}` |
| GET | `/api/workspaces` | 可用工作區 |
| GET/POST | `/api/sessions` | 列出／建立工作階段 `{workspace, title?, model?, prompt?}` |
| GET | `/api/sessions/{id}?after=seq` | 內容（可增量） |
| POST | `/api/sessions/{id}/messages` | `{text}` |
| POST | `/api/sessions/{id}/interrupt` | 中斷 |
| DELETE | `/api/sessions/{id}` | 刪除 |
| GET | `/api/approvals` | 待核准清單 |
| POST | `/api/approvals/{id}` | `{decision: "allow" \| "deny"}` |
| POST | `/api/devices` | 註冊推播 `{apnsToken}` |
| WS | `/api/stream` | 即時事件：`hello`、`session`、`item`、`approval`、`approval_resolved`、`session_deleted` |

## 授權

MIT
