// AG 遙控「介面源」引擎。
// 概念同「閱讀」App 的書源：一份 JSON 規則描述官方網頁上的元素在哪裡，
// 引擎照規則抽出資料交給原生介面顯示，並把原生介面的操作轉成點擊／輸入網頁元素。
// App 會先注入 window.__AGSOURCE_RULES（介面源 JSON），再執行這個檔案。
(function () {
  "use strict";
  var rules = window.__AGSOURCE_RULES;
  if (!rules || window.__agsource) return;

  // ---------- 只在規則指定的框架啟用 ----------
  var f = rules.frame || {};
  var host = location.hostname;
  if (f.hostSuffix && !(host === f.hostSuffix || host.slice(-f.hostSuffix.length - 1) === "." + f.hostSuffix)) return;
  if (f.pathPrefix && location.pathname.indexOf(f.pathPrefix) !== 0) return;

  function post(msg) {
    try { window.webkit.messageHandlers.agsource.postMessage(msg); } catch (e) { /* 測試環境 */ }
    if (window.__agsourceSink) window.__agsourceSink(msg);
  }

  // ---------- 規則解讀 ----------
  // 欄位規則可以是：
  //   "選擇器"                       → 取文字
  //   { selector, attr }             → 取屬性
  //   { selector, exists: true }     → 是否存在（布林）
  //   { selector, regex, group }     → 文字再用正規表示式擷取
  //   { selector, map: {原值: 新值}, default } → 對照轉換（不分大小寫，子字串比對）
  //   { selector, all: true, join }  → 取全部符合的元素文字並串接
  //   { value }                      → 固定值
  // selector 可以是 ":self" 代表項目本身；以 "<" 開頭代表從項目往上找（closest）。
  // sel 也可以是 { selector, match: "正規表示式" }：在符合 selector 的元素中，找文字或 aria-label 符合的第一個
  function q(root, sel) {
    if (sel && typeof sel === "object") {
      var re = new RegExp(sel.match || "", sel.flags || "i");
      var cands = sel.selector === ":self" ? [root] : qa(root, sel.selector);
      for (var i = 0; i < cands.length; i++) {
        var lab = origText(cands[i]) + " " + (cands[i].getAttribute("aria-label") || "") + " " + (cands[i].getAttribute("title") || "");
        if (re.test(lab.trim())) return cands[i];
      }
      return null;
    }
    if (!sel || sel === ":self") return root;
    if (sel.charAt(0) === "<") return root.closest ? root.closest(sel.slice(1).trim()) : null;
    try { return root.querySelector(sel); } catch (e) { return null; }
  }
  function qa(root, sel) {
    try { return Array.prototype.slice.call(root.querySelectorAll(sel)); } catch (e) { return []; }
  }
  function textOf(el) {
    if (!el) return "";
    var t = el.innerText !== undefined && el.innerText !== null ? el.innerText : el.textContent;
    return (t || "").replace(/ /g, " ").replace(/[ \t]+\n/g, "\n").trim();
  }
  // 翻譯腳本會把介面改成中文，並在元素上留下 data-agshell-o="英文原文"。
  // 比對規則時用原文，這樣翻譯開或關都能用同一份介面源。
  function origText(el) {
    if (!el) return "";
    if (!el.querySelector("[data-agshell-o]") && !el.hasAttribute("data-agshell-o")) return textOf(el);
    var c = el.cloneNode(true);
    if (c.hasAttribute("data-agshell-o")) c.textContent = c.getAttribute("data-agshell-o");
    Array.prototype.forEach.call(c.querySelectorAll("[data-agshell-o]"), function (n) {
      n.textContent = n.getAttribute("data-agshell-o");
    });
    return (c.textContent || "").replace(/\u00a0/g, " ").trim();
  }

  function field(root, rule) {
    if (rule === undefined || rule === null) return undefined;
    if (typeof rule === "string") return textOf(q(root, rule));
    if (rule.value !== undefined) return rule.value;
    var v;
    if (rule.all) {
      v = qa(root, rule.selector).map(function (e) { return rule.attr ? e.getAttribute(rule.attr) : textOf(e); })
        .filter(Boolean).join(rule.join !== undefined ? rule.join : "\n");
    } else {
      var el = q(root, rule.selector || ":self");
      if (rule.exists) return !!el;
      if (!el) v = "";
      else if (rule.attr) v = el.getAttribute(rule.attr) || "";
      else if (rule.html) v = el.innerHTML;
      else v = textOf(el);
    }
    if (rule.regex) {
      var m = String(v).match(new RegExp(rule.regex, rule.flags || ""));
      v = m ? (m[rule.group || 1] !== undefined ? m[rule.group || 1] : m[0]) : "";
    }
    if (rule.map) {
      var mapEl = rule.all ? null : q(root, rule.selector || ":self");
      var lower = (mapEl && !rule.attr ? origText(mapEl) : String(v)).toLowerCase(), hit = rule.default !== undefined ? rule.default : v;
      for (var k in rule.map) {
        if (lower.indexOf(k.toLowerCase()) >= 0) { hit = rule.map[k]; break; }
      }
      v = hit;
    }
    return v;
  }

  function listOf(name) {
    var spec = rules[name];
    if (!spec || !spec.list) return [];
    var re = spec.match ? new RegExp(spec.match, spec.flags || "i") : null;
    return qa(document, spec.list).filter(function (el) {
      if (spec.exclude && el.matches(spec.exclude)) return false;
      return !re || re.test(origText(el));
    });
  }

  function extract(name) {
    var spec = rules[name];
    if (!spec) return [];
    return listOf(name).map(function (el, i) {
      var item = { index: i };
      var fields = spec.fields || {};
      for (var key in fields) item[key] = field(el, fields[key]);
      if (item.id === undefined || item.id === "") item.id = name + "-" + i + "-" + hash(String(item.text || item.title || "")).slice(0, 6);
      // 這個項目上可以執行哪些動作
      var acts = spec.actions || {};
      item.actions = Object.keys(acts).filter(function (a) { return !!q(el, acts[a]); });
      return item;
    });
  }

  function hash(s) {
    var h = 5381;
    for (var i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) | 0;
    return (h >>> 0).toString(16);
  }

  // ---------- 快照 ----------
  function snapshot() {
    var g = rules.global || {};
    var state = {};
    for (var key in g) state[key] = field(document, g[key]);
    var c = rules.composer || {};
    return {
      type: "snapshot",
      source: rules.name,
      version: rules.version,
      url: location.href,
      ready: rules.ready ? !!q(document, rules.ready) : true,
      state: state,
      conversations: extract("conversations"),
      messages: extract("messages"),
      approvals: extract("approvals"),
      composer: {
        present: !!q(document, c.input),
        canSend: (function () { var b = c.send && q(document, c.send); return !!b && !b.disabled; })(),
        canStop: !!(c.stop && q(document, c.stop))
      }
    };
  }

  var lastHash = "";
  var timer = null;
  var readySeen = false;
  var started = Date.now();

  function tick() {
    timer = null;
    var snap = snapshot();
    if (snap.ready) readySeen = true;
    var h = hash(JSON.stringify(snap));
    if (h !== lastHash) {
      lastHash = h;
      post(snap);
    }
  }
  function schedule() {
    if (!timer) timer = setTimeout(tick, rules.debounceMs || 250);
  }

  // 規則需要的元素一直找不到 → 回報不相容，讓 App 切回網頁
  function healthCheck() {
    if (readySeen) return;
    var waited = Date.now() - started;
    if (waited < (rules.readyTimeoutMs || 20000)) { setTimeout(healthCheck, 2000); return; }
    var missing = [], notes = [];
    if (rules.ready && !q(document, rules.ready)) missing.push("ready: " + JSON.stringify(rules.ready));
    if (rules.composer && rules.composer.input && !q(document, rules.composer.input)) missing.push("composer.input: " + JSON.stringify(rules.composer.input));
    ["conversations", "messages", "approvals"].forEach(function (n) {
      if (rules[n] && rules[n].list && listOf(n).length === 0) notes.push(n + " 目前是空的：" + rules[n].list);
    });
    if (missing.length) post({ type: "incompatible", missing: missing, notes: notes, url: location.href });
  }

  // ---------- 動作 ----------
  function click(el) {
    if (!el) return false;
    el.scrollIntoView && el.scrollIntoView({ block: "center" });
    ["pointerdown", "mousedown", "pointerup", "mouseup"].forEach(function (t) {
      try { el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window })); } catch (e) {}
    });
    el.click();
    return true;
  }

  function setText(el, text) {
    if (!el) return false;
    el.focus();
    if (el.isContentEditable) {
      el.textContent = "";
      var ok = document.execCommand && document.execCommand("insertText", false, text);
      if (!ok || el.textContent !== text) el.textContent = text;
      el.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertText", data: text }));
      return true;
    }
    var proto = el.tagName === "TEXTAREA" ? window.HTMLTextAreaElement.prototype : window.HTMLInputElement.prototype;
    var setter = Object.getOwnPropertyDescriptor(proto, "value").set;
    setter.call(el, text); // 讓 React / Angular 偵測得到變更
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new Event("change", { bubbles: true }));
    return true;
  }

  function pressEnter(el) {
    ["keydown", "keypress", "keyup"].forEach(function (t) {
      el.dispatchEvent(new KeyboardEvent(t, { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true }));
    });
  }

  function itemElement(name, id, index) {
    var spec = rules[name] || {};
    var els = listOf(name);
    if (id && spec.fields && spec.fields.id) {
      for (var i = 0; i < els.length; i++) if (field(els[i], spec.fields.id) === id) return els[i];
    }
    return els[index] || null;
  }

  // 原生 App 呼叫：window.__agsource.run({ ... })
  function run(cmd) {
    var c = rules.composer || {};
    var res = { ok: false };
    switch (cmd.type) {
      case "itemAction": {
        // { type, list: "approvals", id, index, action: "allow" }
        var el = itemElement(cmd.list, cmd.id, cmd.index);
        var acts = (rules[cmd.list] || {}).actions || {};
        res.ok = !!el && click(q(el, acts[cmd.action]));
        break;
      }
      case "send": {
        var input = q(document, c.input);
        if (!input || !setText(input, cmd.text || "")) break;
        var send = q(document, c.send);
        // 有些框架在下一個事件循環才啟用送出鈕
        setTimeout(function () {
          var btn = q(document, c.send);
          if (btn && !btn.disabled) click(btn);
          else pressEnter(input);
          schedule();
        }, 60);
        res.ok = true;
        res.viaButton = !!send;
        break;
      }
      case "stop":
        res.ok = click(q(document, c.stop));
        break;
      case "global": {
        // { type: "global", action: "newConversation" } → rules.globalActions[action]
        var sel = (rules.globalActions || {})[cmd.action];
        res.ok = click(q(document, sel));
        break;
      }
      case "inspect":
        res.ok = true;
        res.dump = inspect(document.body, cmd.maxLines || 1500);
        post({ type: "inspect", dump: res.dump, url: location.href });
        break;
      case "refresh":
        lastHash = "";
        tick();
        res.ok = true;
        break;
    }
    schedule();
    return res;
  }

  // 精簡的 DOM 結構：標籤、role、aria-label、data-*、class、短文字。不含輸入框內容。
  function inspect(root, maxLines) {
    var out = [];
    function line(el, d) {
      var parts = [el.tagName.toLowerCase()];
      if (el.id) parts.push("#" + el.id);
      var cls = (typeof el.className === "string" ? el.className : "").trim();
      if (cls) parts.push("." + cls.split(/\s+/).slice(0, 6).join("."));
      ["role", "aria-label", "title", "type", "placeholder", "contenteditable", "aria-current", "aria-selected", "aria-expanded", "disabled"].forEach(function (a) {
        if (el.hasAttribute(a)) parts.push("[" + a + (el.getAttribute(a) ? "=" + el.getAttribute(a).slice(0, 40) : "") + "]");
      });
      for (var i = 0; i < el.attributes.length; i++) {
        var at = el.attributes[i];
        if (at.name.indexOf("data-") === 0) parts.push("[" + at.name + "=" + at.value.slice(0, 30) + "]");
      }
      var own = "";
      if (!/^(TEXTAREA|INPUT)$/.test(el.tagName)) {
        for (var j = 0; j < el.childNodes.length; j++) if (el.childNodes[j].nodeType === 3) own += el.childNodes[j].nodeValue;
      }
      own = own.replace(/\s+/g, " ").trim();
      if (own) parts.push('"' + own.slice(0, 50) + '"');
      return new Array(d + 1).join("  ") + parts.join("");
    }
    (function walk(el, d) {
      if (out.length >= maxLines || d > 40) return;
      if (/^(SCRIPT|STYLE|SVG|PATH|LINK|META|NOSCRIPT)$/i.test(el.tagName)) return;
      out.push(line(el, d));
      for (var i = 0; i < el.children.length; i++) walk(el.children[i], d + 1);
    })(root, 0);
    return out.join("\n");
  }

  window.__agsource = { run: run, snapshot: snapshot, rules: rules };

  function start() {
    new MutationObserver(schedule).observe(document.documentElement, {
      subtree: true, childList: true, characterData: true, attributes: true,
      attributeFilter: ["class", "disabled", "aria-busy", "aria-selected", "aria-current", "data-state"]
    });
    post({ type: "hello", source: rules.name, version: rules.version, url: location.href });
    tick();
    setTimeout(healthCheck, 2000);
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
})();
