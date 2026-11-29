// AG 遙控：讓官方網頁在手機上比較好用的樣式調整。
(function () {
  "use strict";
  if (window.__agshellMobileLoaded) return;
  window.__agshellMobileLoaded = true;

  var css = [
    // 輸入框字小於 16px 時 iOS 會自動放大畫面，固定 16px 避免跳動
    "input, textarea, select, [contenteditable] { font-size: max(16px, 1em) !important; }",
    // 中文字型
    "html { -webkit-text-size-adjust: 100%; }",
    "body { font-family: -apple-system, 'PingFang TC', 'Heiti TC', system-ui, sans-serif; }",
    "code, pre, kbd, samp, .xterm { font-family: ui-monospace, 'SF Mono', Menlo, monospace !important; }",
    // 點擊時不要出現灰色閃爍，改由按鈕自己的狀態表示
    "* { -webkit-tap-highlight-color: transparent; }",
    // 長路徑、長指令不撐破畫面
    "pre, code { white-space: pre-wrap; word-break: break-word; }",
    "img, video { max-width: 100%; height: auto; }",
    // 底部固定的輸入列避開 Home 指示條
    "footer, [class*='composer'], [class*='Composer'], [class*='input-bar'] { padding-bottom: max(env(safe-area-inset-bottom), 0px); }"
  ].join("\n");

  function inject() {
    if (document.getElementById("agshell-mobile-css")) return;
    var style = document.createElement("style");
    style.id = "agshell-mobile-css";
    style.textContent = css;
    (document.head || document.documentElement).appendChild(style);

    var vp = document.querySelector("meta[name=viewport]");
    if (!vp) {
      vp = document.createElement("meta");
      vp.name = "viewport";
      (document.head || document.documentElement).appendChild(vp);
    }
    var content = vp.getAttribute("content") || "width=device-width, initial-scale=1";
    if (content.indexOf("viewport-fit") < 0) content += ", viewport-fit=cover";
    vp.setAttribute("content", content);
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", inject);
  else inject();
})();
