# AG 遙控 設計系統（Master）

這份設計系統由 [ui-ux-pro-max](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) 產生：

```
python3 scripts/search.py "developer tool AI agent mobile dark" --design-system -p "AG 遙控"
python3 scripts/search.py "chat list navigation accessibility" --stack swiftui
```

程式碼中的實作在 `ios/AGRemote/Theme.swift`。畫面裡不要直接寫色碼，一律使用 `Theme.*`。

## 風格

**Dark Mode (OLED)**：適合開發工具、長時間盯著看、省電。App 固定使用深色模式。

## 色彩

| 名稱 | 色碼 | 用途 |
|---|---|---|
| background | `#0F172A` | 頁面底色 |
| card | `#1B2336` | 卡片、列表列 |
| muted | `#272F42` | 輸入框底色 |
| primary | `#1E293B` | 底部輸入列 |
| secondary | `#334155` | 次要底色 |
| border | `#475569` | 邊框、分隔線 |
| foreground | `#F8FAFC` | 主要文字 |
| mutedForeground | `#94A3B8` | 次要文字 |
| accent | `#22C55E` | 主要動作、執行中、使用者訊息 |
| onAccent | `#0F172A` | 綠底上的文字 |
| destructive | `#EF4444` | 拒絕、中斷、錯誤 |
| warning | `#F59E0B` | 等待核准、連線問題 |

## 字體

skill 建議 JetBrains Mono / IBM Plex Sans（網頁用）。原生 iOS 改用：

- 內文：系統字體（中文自動使用蘋方-繁），支援動態字級
- 程式碼、指令：`Font.system(.footnote, design: .monospaced)`（SF Mono）

## 間距與尺寸

- 4/8 節奏：`s1=4`、`s2=8`、`s3=12`、`s4=16`、`s6=24`
- 圓角：卡片 14、按鈕 12、訊息泡泡 18
- 觸控目標至少 44×44 pt

## 規則（取自 pre-delivery checklist）

- 圖示一律用 SF Symbols，不用 emoji
- 狀態用「圖示 + 文字」表示，不只靠顏色
- 每個只有圖示的按鈕都要有 `accessibilityLabel`
- 按下要有回饋（透明度或觸覺回饋），動畫 150–300ms
- 尊重安全區域，輸入列不被 Home 指示條擋住
- 支援動態字級，不寫死字體大小
