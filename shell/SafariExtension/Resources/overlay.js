// AG 遙控：在官方介面上方加一個手機友善的浮動面板。
// 資料來自介面源引擎（agsource.js）的快照：有核准請求時，底部跳出大按鈕的卡片。
// 用 Shadow DOM 隔離樣式，不影響官方網頁。
(function () {
  "use strict";
  if (window.__agoverlayLoaded) return;
  window.__agoverlayLoaded = true;

  var enabled = !(window.__AGPREFS && window.__AGPREFS.overlay === false);
  var host = null, root = null, last = null;

  var CSS = [
    ":host { all: initial; }",
    ".wrap { position: fixed; left: 8px; right: 8px; bottom: calc(env(safe-area-inset-bottom, 0px) + 8px);",
    "  z-index: 2147483647; display: flex; flex-direction: column; gap: 8px; pointer-events: none;",
    "  font: 15px/1.45 -apple-system, 'PingFang TC', system-ui, sans-serif; color: #F8FAFC; }",
    ".card { pointer-events: auto; background: #1E293B; border: 1px solid rgba(245,158,11,.7); border-radius: 16px;",
    "  padding: 12px; box-shadow: 0 10px 30px rgba(0,0,0,.45); animation: in .2s ease-out; }",
    "@keyframes in { from { transform: translateY(16px); opacity: 0 } to { transform: none; opacity: 1 } }",
    "@media (prefers-reduced-motion: reduce) { .card { animation: none } }",
    ".title { display: flex; align-items: center; gap: 6px; font-weight: 600; color: #F59E0B; margin-bottom: 8px; }",
    ".title svg { width: 18px; height: 18px; flex: none; }",
    "pre { margin: 0 0 10px; padding: 8px; background: rgba(0,0,0,.35); border-radius: 8px; color: #F8FAFC;",
    "  font: 13px/1.4 ui-monospace, 'SF Mono', Menlo, monospace; white-space: pre-wrap; word-break: break-word;",
    "  max-height: 30vh; overflow: auto; }",
    ".row { display: flex; gap: 10px; }",
    "button { flex: 1; min-height: 48px; border-radius: 12px; font: 600 16px -apple-system, 'PingFang TC', sans-serif;",
    "  border: 0; cursor: pointer; -webkit-tap-highlight-color: transparent; transition: opacity .15s; }",
    "button:active { opacity: .7; }",
    "button:focus-visible { outline: 2px solid #F8FAFC; outline-offset: 2px; }",
    ".deny { background: transparent; color: #EF4444; border: 1.5px solid #EF4444; }",
    ".allow { background: #22C55E; color: #0F172A; }",
    ".hide { position: absolute; top: 6px; right: 8px; flex: none; min-height: 32px; width: 32px; padding: 0;",
    "  background: transparent; color: #94A3B8; font-size: 18px; }",
    ".card { position: relative; }"
  ].join("\n");

  var HAND = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2a1.5 1.5 0 0 1 1.5 1.5V11h1V4.5a1.5 1.5 0 0 1 3 0V12h1V7.5a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a7 7 0 0 1-5.6-2.8l-3.9-5.2a1.5 1.5 0 0 1 2.3-1.9L7 14V5.5a1.5 1.5 0 0 1 3 0V11h.5V3.5A1.5 1.5 0 0 1 12 2z"/></svg>';

  var dismissed = Object.create(null);

  function ensureHost() {
    if (host && host.isConnected) return;
    host = document.createElement("ag-remote-overlay");
    host.setAttribute("data-agshell-skip", "");
    root = host.attachShadow({ mode: "open" });
    var style = document.createElement("style");
    style.textContent = CSS;
    var wrap = document.createElement("div");
    wrap.className = "wrap";
    wrap.setAttribute("role", "region");
    wrap.setAttribute("aria-label", "AG 遙控 核准請求");
    root.appendChild(style);
    root.appendChild(wrap);
    (document.body || document.documentElement).appendChild(host);
  }

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  function act(item, action, card) {
    card.querySelectorAll("button").forEach(function (b) { b.disabled = true; });
    if (window.__agsource) {
      window.__agsource.run({ type: "itemAction", list: "approvals", id: item.id, index: item.index, action: action });
    }
  }

  function render(snap) {
    last = snap;
    if (!enabled) { if (host) host.remove(); return; }
    var list = (snap && snap.approvals || []).filter(function (a) { return !dismissed[a.id]; });
    if (!list.length) { if (host) host.remove(); return; }
    ensureHost();
    var wrap = root.querySelector(".wrap");
    wrap.textContent = "";
    list.forEach(function (a) {
      var card = el("div", "card");
      card.setAttribute("role", "alertdialog");
      var title = el("div", "title");
      title.innerHTML = HAND;
      title.appendChild(document.createTextNode(a.title || "代理需要你核准"));
      card.appendChild(title);
      if (a.text) card.appendChild(el("pre", "", a.text));
      var row = el("div", "row");
      var hasDeny = (a.actions || []).indexOf("deny") >= 0;
      var hasAllow = (a.actions || []).indexOf("allow") >= 0;
      if (hasDeny) {
        var d = el("button", "deny", "拒絕");
        d.addEventListener("click", function () { act(a, "deny", card); });
        row.appendChild(d);
      }
      if (hasAllow) {
        var y = el("button", "allow", "允許");
        y.addEventListener("click", function () { act(a, "allow", card); });
        row.appendChild(y);
      }
      card.appendChild(row);
      var x = el("button", "hide", "×");
      x.setAttribute("aria-label", "先隱藏，改用網頁上的按鈕");
      x.addEventListener("click", function () { dismissed[a.id] = 1; render(last); });
      card.appendChild(x);
      wrap.appendChild(card);
      if (hasAllow || hasDeny) {
        try { navigator.vibrate && navigator.vibrate(30); } catch (e) {}
      }
    });
  }

  // 接收介面源引擎的訊息（overlay.js 要排在 agsource.js 前面載入）
  var prevSink = window.__agsourceSink;
  window.__agsourceSink = function (msg) {
    if (prevSink) prevSink(msg);
    if (msg && msg.type === "snapshot") render(msg);
  };

  window.__agoverlaySetEnabled = function (on) {
    enabled = !!on;
    render(last);
  };
})();
