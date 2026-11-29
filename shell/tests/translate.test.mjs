import { JSDOM } from "jsdom";
import fs from "fs";
const dir = new URL("../AGShell/Web/", import.meta.url).pathname;
const data = JSON.parse(fs.readFileSync(dir + "zh-Hant.json", "utf8"));
const dom = new JSDOM(`<!doctype html><html><head><title>Google Antigravity</title></head><body>
<main><h1>Welcome to Antigravity</h1><button aria-label="Send message">Send</button>
<span id="t">5 minutes ago</span><p id="l">Loading...</p>
<input id="i" placeholder="Ask anything"><pre>Run command</pre>
<div class="markdown"><p>Done</p></div><span id="u">Brand new widget</span></main></body></html>`,
  { runScripts: "outside-only", pretendToBeVisual: true });
const w = dom.window;
const missing = [];
w.webkit = { messageHandlers: { agshell: { postMessage: m => missing.push(...m.strings) } } };
w.__AGSHELL = { dict: data.dict, patterns: data.patterns, enabled: true };
w.eval(fs.readFileSync(dir + "translate.js", "utf8"));
w.eval(fs.readFileSync(dir + "mobile.js", "utf8"));
await new Promise(r => setTimeout(r, 50));
const d = w.document, q = s => d.querySelector(s);
const check = (name, got, want) => { const ok = got === want; console.log((ok ? "✓" : "✗"), name, JSON.stringify(got)); if (!ok) process.exitCode = 1; };
check("h1", q("h1").textContent, "歡迎使用 Antigravity");
check("button", q("button").textContent, "傳送");
check("aria", q("button").getAttribute("aria-label"), "傳送訊息");
check("pattern", q("#t").textContent, "5 分鐘前");
check("punct", q("#l").textContent, "載入中…");
check("placeholder", q("#i").placeholder, "問任何問題");
check("pre skipped", q("pre").textContent, "Run command");
check("markdown skipped", q(".markdown p").textContent, "Done");
check("title", d.title, "Google Antigravity");
check("css", !!d.getElementById("agshell-mobile-css"), true);
// 動態新增
const b = d.createElement("button"); b.textContent = "Accept all"; q("main").appendChild(b);
await new Promise(r => setTimeout(r, 100));
check("dynamic", b.textContent, "全部接受");
// 網頁自己改字
q("#t").firstChild.nodeValue = "2 hours ago";
await new Promise(r => setTimeout(r, 100));
check("characterData", q("#t").textContent, "2 小時前");
// 關閉翻譯
w.__agshellSetEnabled(false);
check("restore", q("h1").textContent, "Welcome to Antigravity");
check("restore attr", q("button").getAttribute("aria-label"), "Send message");
w.__agshellSetEnabled(true);
check("re-enable", q("h1").textContent, "歡迎使用 Antigravity");
await new Promise(r => setTimeout(r, 1700));
check("missing reported", missing.includes("Brand new widget"), true);
check("no dup / code not reported", missing.includes("Run command"), false);
