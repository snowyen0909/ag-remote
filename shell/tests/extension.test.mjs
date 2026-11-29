// 依 manifest 的順序載入延伸功能的內容腳本，模擬在官方 iframe 裡執行
import { JSDOM } from "jsdom";
import fs from "fs";
const dir = new URL("../SafariExtension/Resources/", import.meta.url).pathname;
const manifest = JSON.parse(fs.readFileSync(dir + "manifest.json", "utf8"));
const scripts = manifest.content_scripts[0].js;
let failed = 0;
const check = (n, got, want) => { const ok = JSON.stringify(got) === JSON.stringify(want); console.log(ok ? "✓" : "✗", n, ok ? "" : JSON.stringify(got)); if (!ok) failed++; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const dom = new JSDOM(`<!doctype html><body><div class="surface-composer"><textarea></textarea><button class="agy-send-button">Send</button></div>
<div role="dialog"><h3>Run command?</h3><code>rm -rf build</code><button>Reject</button><button>Run</button></div></body>`,
  { url: "https://antigravity.static.usercontent.goog/web/2.36.0/?iframe=true", runScripts: "outside-only", pretendToBeVisual: true });
const w = dom.window;
for (const s of scripts) w.eval(fs.readFileSync(dir + s, "utf8"));
await sleep(150);

const host = w.document.querySelector("ag-remote-overlay");
check("overlay shown", !!host, true);
const sr = host.shadowRoot;
check("overlay text", sr.querySelector("pre").textContent, "rm -rf build");
check("buttons", [...sr.querySelectorAll(".row button")].map((b) => b.textContent), ["拒絕", "允許"]);
check("page translated", [...w.document.querySelectorAll('[role=dialog] button')].map((b) => b.textContent), ["拒絕", "執行"]);
let ran = false;
w.document.querySelectorAll("[role=dialog] button")[1].addEventListener("click", () => (ran = true));
sr.querySelector(".allow").click();
check("allow clicks page Run button", ran, true);
w.document.querySelector("[role=dialog]").remove();
await sleep(400);
check("overlay hides when done", !!w.document.querySelector("ag-remote-overlay"), false);
check("all scripts listed exist", scripts.every((s) => fs.existsSync(dir + s)), true);
if (failed) process.exit(1);
console.log("延伸功能測試通過");
