// 讀取使用者在延伸功能彈出視窗裡的設定（翻譯開關、核准面板開關）。
// 設定改變時即時套用，不用重新整理。
(function () {
  "use strict";
  var api = typeof browser !== "undefined" ? browser : (typeof chrome !== "undefined" ? chrome : null);
  window.__AGPREFS = { translate: true, overlay: true };
  if (!api || !api.storage || !api.storage.local) return;
  api.storage.local.get(["translate", "overlay"]).then(function (v) {
    if (v.translate === false) {
      window.__AGPREFS.translate = false;
      if (window.__agshellSetEnabled) window.__agshellSetEnabled(false);
      else if (window.__AGSHELL) window.__AGSHELL.enabled = false;
    }
    if (v.overlay === false) {
      window.__AGPREFS.overlay = false;
      if (window.__agoverlaySetEnabled) window.__agoverlaySetEnabled(false);
    }
  }).catch(function () {});
  api.storage.onChanged.addListener(function (changes) {
    if (changes.translate && window.__agshellSetEnabled) window.__agshellSetEnabled(changes.translate.newValue !== false);
    if (changes.overlay && window.__agoverlaySetEnabled) window.__agoverlaySetEnabled(changes.overlay.newValue !== false);
  });
})();
