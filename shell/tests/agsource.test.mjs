// 用假的網頁結構測試介面源引擎：node agsource.test.mjs
import { JSDOM } from "jsdom";
import fs from "fs";

const dir = new URL("../AGShell/Web/", import.meta.url).pathname;
const engine = fs.readFileSync(dir + "agsource.js", "utf8");

const rules = {
  name: "測試源", version: "1",
  frame: { hostSuffix: "usercontent.goog", pathPrefix: "/web/" },
  ready: ".app",
  readyTimeoutMs: 300,
  global: { instance: ".instance-name", busy: { selector: ".spinner", exists: true } },
  globalActions: { newConversation: "button.new" },
  conversations: {
    list: ".conv",
    fields: { id: { selector: ":self", attr: "data-id" }, title: ".title",
              status: { selector: ".badge", map: { running: "running", wait: "waiting_approval" }, default: "idle" },
              active: { selector: ":self", attr: "aria-current" } },
    actions: { open: ":self" }
  },
  messages: {
    list: ".msg",
    fields: { role: { selector: ":self", attr: "data-role" }, text: ".body",
              tool: { selector: ".tool-name" } }
  },
  approvals: {
    list: ".approval",
    fields: { text: "code" },
    actions: { allow: "button.allow", deny: "button.deny" }
  },
  composer: { input: "textarea", send: "button.send", stop: "button.stop" }
};

function page(html, url = "https://antigravity.static.usercontent.goog/web/2.36.0/?iframe=true") {
  const dom = new JSDOM(html, { url, runScripts: "outside-only", pretendToBeVisual: true });
  const msgs = [];
  dom.window.__agsourceSink = (m) => msgs.push(JSON.parse(JSON.stringify(m)));
  dom.window.__AGSOURCE_RULES = rules;
  dom.window.eval(engine);
  return { w: dom.window, msgs, last: (t) => [...msgs].reverse().find((m) => m.type === t) };
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let failed = 0;
const check = (name, got, want) => {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  console.log(ok ? "✓" : "✗", name, ok ? "" : `got ${JSON.stringify(got)} want ${JSON.stringify(want)}`);
  if (!ok) failed++;
};

const html = `<!doctype html><body><div class="app">
  <div class="instance-name">My Mac</div><button class="new">New</button>
  <a class="conv" data-id="c1" aria-current="page"><span class="title">修 bug</span><span class="badge">Running</span></a>
  <a class="conv" data-id="c2"><span class="title">寫測試</span><span class="badge">Waiting for approval</span></a>
  <div class="msg" data-role="user"><div class="body">幫我修登入</div></div>
  <div class="msg" data-role="agent"><div class="body">好的，我先看看。</div></div>
  <div class="msg" data-role="tool"><span class="tool-name">run_command</span><div class="body">npm test</div></div>
  <div class="approval"><code>rm -rf build</code><button class="allow">Allow</button><button class="deny">Deny</button></div>
  <textarea></textarea><button class="send" disabled>Send</button><button class="stop">Stop</button>
  <div class="spinner"></div>
</div></body>`;

// 1. 抽取
{
  const { w, last } = page(html);
  await sleep(50);
  const s = last("snapshot");
  check("ready", s.ready, true);
  check("global", s.state, { instance: "My Mac", busy: true });
  check("conv ids", s.conversations.map((c) => c.id), ["c1", "c2"]);
  check("conv status map", s.conversations.map((c) => c.status), ["running", "waiting_approval"]);
  check("conv active", s.conversations[0].active, "page");
  check("conv actions", s.conversations[0].actions, ["open"]);
  check("messages", s.messages.map((m) => [m.role, m.text]), [["user", "幫我修登入"], ["agent", "好的，我先看看。"], ["tool", "npm test"]]);
  check("tool field", s.messages[2].tool, "run_command");
  check("approval", [s.approvals[0].text, s.approvals[0].actions], ["rm -rf build", ["allow", "deny"]]);
  check("composer", s.composer, { present: true, canSend: false, canStop: true });

  // 2. 動作：核准
  let clicked = "";
  w.document.querySelector("button.allow").addEventListener("click", () => (clicked = "allow"));
  check("run allow", w.__agsource.run({ type: "itemAction", list: "approvals", index: 0, id: s.approvals[0].id, action: "allow" }).ok, true);
  check("allow clicked", clicked, "allow");

  // 3. 開啟對話（用 id 找）
  let opened = "";
  w.document.querySelector('[data-id="c2"]').addEventListener("click", () => (opened = "c2"));
  w.__agsource.run({ type: "itemAction", list: "conversations", id: "c2", index: 99, action: "open" });
  check("open by id", opened, "c2");

  // 4. 送出：送出鈕停用時改按 Enter；啟用時點按鈕
  const ta = w.document.querySelector("textarea");
  let enter = false, sent = false;
  ta.addEventListener("keydown", (e) => { if (e.key === "Enter") enter = true; });
  check("send ok", w.__agsource.run({ type: "send", text: "繼續" }).ok, true);
  await sleep(100);
  check("textarea value", ta.value, "繼續");
  check("enter fallback", enter, true);
  const btn = w.document.querySelector("button.send");
  btn.disabled = false;
  btn.addEventListener("click", () => (sent = true));
  w.__agsource.run({ type: "send", text: "再一次" });
  await sleep(100);
  check("send via button", sent, true);

  // 5. 全域動作與停止
  let created = false, stopped = false;
  w.document.querySelector("button.new").addEventListener("click", () => (created = true));
  w.document.querySelector("button.stop").addEventListener("click", () => (stopped = true));
  w.__agsource.run({ type: "global", action: "newConversation" });
  w.__agsource.run({ type: "stop" });
  check("new + stop", [created, stopped], [true, true]);

  // 6. 動態更新會送出新快照
  const n = w.document.createElement("div");
  n.className = "msg"; n.setAttribute("data-role", "agent"); n.innerHTML = '<div class="body">完成了</div>';
  w.document.querySelector(".app").appendChild(n);
  await sleep(400);
  check("live update", last("snapshot").messages.length, 4);
}

// 6b. 依文字比對與擷取結構
{
  const r2 = JSON.parse(JSON.stringify(rules));
  r2.approvals = { list: ".approval", fields: { text: "code" },
    actions: { allow: { selector: "button", match: "^(allow|accept)" }, deny: { selector: "button", match: "^deny" } } };
  const dom = new JSDOM(html, { url: "https://antigravity.static.usercontent.goog/web/2.36.0/", runScripts: "outside-only" });
  const msgs = []; dom.window.__agsourceSink = (m) => msgs.push(m);
  dom.window.__AGSOURCE_RULES = r2; dom.window.eval(engine);
  await sleep(50);
  let which = "";
  dom.window.document.querySelector("button.deny").addEventListener("click", () => (which = "deny"));
  dom.window.__agsource.run({ type: "itemAction", list: "approvals", index: 0, action: "deny" });
  check("match by text", which, "deny");
  const res = dom.window.__agsource.run({ type: "inspect" });
  check("inspect has classes", res.dump.includes('button.allow"Allow"'), true);
  check("inspect hides textarea value", !res.dump.includes("再一次"), true);
}

// 7. 其他網域不啟用
{
  const { msgs } = page(html, "https://antigravity.google.com/r/x");
  await sleep(50);
  check("frame filter", msgs.length, 0);
}

// 8. 結構不符時回報不相容
{
  const { last } = page("<!doctype html><body><div>new layout</div></body>");
  await sleep(2600);
  const inc = last("incompatible");
  check("incompatible", !!inc && inc.missing[0], 'ready: ".app"');
}

if (failed) { console.log(`${failed} 項失敗`); process.exit(1); }
console.log("全部通過");
