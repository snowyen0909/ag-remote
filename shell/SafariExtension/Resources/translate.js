// AG 遙控：把 antigravity.google.com 的英文介面即時翻成繁體中文。
// 原生 App 會先注入 window.__AGSHELL = { dict, patterns, enabled }，再執行這個檔案。
(function () {
  "use strict";
  if (window.__agshellTranslateLoaded) return;
  window.__agshellTranslateLoaded = true;

  var cfg = window.__AGSHELL || {};
  var dict = Object.create(null);
  Object.keys(cfg.dict || {}).forEach(function (k) {
    dict[normalize(k)] = cfg.dict[k];
  });
  var patterns = (cfg.patterns || []).map(function (p) {
    return { re: new RegExp("^" + p[0] + "$", "i"), to: p[1] };
  });
  var enabled = cfg.enabled !== false;

  // 不翻譯的區域：程式碼、終端機、使用者輸入、對話內容（agent 的回覆保持原文）
  var SKIP_TAGS = { SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, CODE: 1, PRE: 1, KBD: 1, SAMP: 1, TEXTAREA: 1, INPUT: 1, SVG: 1, MATH: 1 };
  var SKIP_SELECTOR = [
    "[contenteditable]", ".xterm", ".monaco-editor", ".cm-editor", ".markdown", ".markdown-body",
    "[data-agshell-skip]", "[translate='no']", ".notranslate", "[class*='message-content']",
    "[class*='MessageContent']", "[class*='markdown']", "[class*='terminal']", "[class*='code']"
  ].join(",");
  var ATTRS = ["placeholder", "aria-label", "title", "alt"];

  var original = new WeakMap(); // Text 節點 -> 原文
  var seenMissing = Object.create(null);
  var missingQueue = [];

  function normalize(s) {
    return s.replace(/\s+/g, " ").trim().toLowerCase();
  }

  function translateString(s) {
    var key = normalize(s);
    if (!key) return null;
    if (dict[key] !== undefined) return dict[key];
    // 去掉結尾標點再試一次（例如 "Loading..."、"Sign in:"）
    var m = key.match(/^(.*?)([.:…!?]+)$/);
    if (m && dict[m[1]] !== undefined) {
      var p = m[2] === "..." || m[2] === "…" ? "…" : m[2].replace(":", "：").replace("!", "！").replace("?", "？");
      return dict[m[1]] + p;
    }
    var trimmed = s.replace(/\s+/g, " ").trim();
    for (var i = 0; i < patterns.length; i++) {
      if (patterns[i].re.test(trimmed)) return trimmed.replace(patterns[i].re, patterns[i].to);
    }
    return null;
  }

  function looksTranslatable(s) {
    var t = s.trim();
    if (t.length < 2 || t.length > 80) return false;
    if (!/[A-Za-z]{2,}/.test(t)) return false;
    if (/[一-鿿]/.test(t)) return false;
    if (/^[\w.\-\/~]+\.(\w{1,5})$/.test(t)) return false;      // 檔名
    if (/^(https?:|\/|~\/|[A-Z]:\\)/.test(t)) return false;      // 網址、路徑
    if (/^[\w-]+@[\w.-]+$/.test(t)) return false;                 // email
    if (/[{}<>=;$`]/.test(t)) return false;                       // 看起來像程式碼
    return true;
  }

  function reportMissing(s) {
    var t = s.replace(/\s+/g, " ").trim();
    if (seenMissing[t] || !looksTranslatable(t)) return;
    seenMissing[t] = 1;
    missingQueue.push(t);
    if (missingQueue.length === 1) setTimeout(flushMissing, 1500);
  }

  function flushMissing() {
    var batch = missingQueue.splice(0, missingQueue.length);
    try {
      window.webkit.messageHandlers.agshell.postMessage({ type: "missing", strings: batch });
    } catch (e) { /* 不在 App 裡執行（例如測試）就忽略 */ }
  }

  function skipped(el) {
    for (var n = el; n && n.nodeType === 1; n = n.parentElement) {
      if (SKIP_TAGS[n.tagName.toUpperCase()]) return true;
    }
    return !!(el.closest && el.closest(SKIP_SELECTOR));
  }

  function translateTextNode(node) {
    var parent = node.parentElement;
    if (!parent || skipped(parent)) return;
    var src = original.has(node) ? original.get(node) : node.nodeValue;
    if (!src || !src.trim()) return;
    var out = translateString(src);
    if (out === null) {
      if (!original.has(node)) reportMissing(src);
      return;
    }
    if (!original.has(node)) original.set(node, src);
    // 記下原文，讓介面源引擎可以用英文原文比對按鈕
    if (parent.childNodes.length === 1) parent.setAttribute("data-agshell-o", src.trim());
    var lead = src.match(/^\s*/)[0], tail = src.match(/\s*$/)[0];
    var value = lead + out + tail;
    if (node.nodeValue !== value) node.nodeValue = value;
  }

  function translateAttrs(el) {
    if (skipped(el) && el.tagName !== "INPUT" && el.tagName !== "TEXTAREA") return;
    for (var i = 0; i < ATTRS.length; i++) {
      var a = ATTRS[i];
      var store = "data-agshell-" + a;
      var src = el.getAttribute(store) || el.getAttribute(a);
      if (!src) continue;
      var out = translateString(src);
      if (out === null) {
        if (!el.hasAttribute(store)) reportMissing(src);
        continue;
      }
      if (!el.hasAttribute(store)) el.setAttribute(store, src);
      if (el.getAttribute(a) !== out) el.setAttribute(a, out);
    }
  }

  function walk(root) {
    if (!enabled || !root) return;
    if (root.nodeType === 3) { translateTextNode(root); return; }
    if (root.nodeType !== 1 && root.nodeType !== 9 && root.nodeType !== 11) return;
    if (root.nodeType === 1) {
      translateAttrs(root);
      if (SKIP_TAGS[root.tagName.toUpperCase()] && root.tagName !== "INPUT") return;
    }
    var doc = root.ownerDocument || root;
    var tw = doc.createTreeWalker(root, 1 | 4, null); // SHOW_ELEMENT | SHOW_TEXT
    var n;
    while ((n = tw.nextNode())) {
      if (n.nodeType === 3) translateTextNode(n);
      else {
        translateAttrs(n);
        if (n.shadowRoot) walk(n.shadowRoot);
      }
    }
  }

  function restore(root) {
    var doc = root.ownerDocument || root;
    var tw = doc.createTreeWalker(root, 1 | 4, null);
    var n;
    while ((n = tw.nextNode())) {
      if (n.nodeType === 3 && original.has(n)) {
        n.nodeValue = original.get(n);
        original.delete(n);
        if (n.parentElement) n.parentElement.removeAttribute("data-agshell-o");
      } else if (n.nodeType === 1) {
        ATTRS.forEach(function (a) {
          var store = "data-agshell-" + a;
          if (n.hasAttribute(store)) {
            n.setAttribute(a, n.getAttribute(store));
            n.removeAttribute(store);
          }
        });
      }
    }
  }

  var pending = new Set();
  var scheduled = false;
  function schedule(node) {
    pending.add(node);
    if (scheduled) return;
    scheduled = true;
    (window.requestAnimationFrame || setTimeout)(function () {
      scheduled = false;
      var nodes = Array.from(pending);
      pending.clear();
      observer.disconnect();
      nodes.forEach(function (n) { if (n.isConnected !== false) walk(n); });
      observe();
    });
  }

  var observer = new MutationObserver(function (mutations) {
    if (!enabled) return;
    for (var i = 0; i < mutations.length; i++) {
      var m = mutations[i];
      if (m.type === "characterData") {
        original.delete(m.target); // 網頁自己改了文字，以新內容為準
        schedule(m.target);
      } else if (m.type === "attributes") {
        if (m.attributeName.indexOf("data-agshell-") !== 0) {
          m.target.removeAttribute("data-agshell-" + m.attributeName);
          schedule(m.target);
        }
      } else {
        m.addedNodes.forEach(schedule);
      }
    }
  });

  function observe() {
    observer.observe(document.documentElement, {
      subtree: true, childList: true, characterData: true,
      attributes: true, attributeFilter: ATTRS
    });
  }

  function translateTitle() {
    if (!enabled) return;
    var t = translateString(document.title);
    if (t) document.title = t;
  }

  window.__agshellSetEnabled = function (on) {
    enabled = !!on;
    observer.disconnect();
    if (enabled) { walk(document.body); translateTitle(); observe(); }
    else restore(document.body);
  };

  window.__agshellStats = function () {
    return { dict: Object.keys(dict).length, missing: Object.keys(seenMissing).length };
  };

  function start() {
    document.documentElement.setAttribute("lang", "zh-Hant");
    walk(document.body);
    translateTitle();
    observe();
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
})();
