(function () {
  "use strict";
  var api = typeof browser !== "undefined" ? browser : chrome;
  ["translate", "overlay"].forEach(function (key) {
    var box = document.getElementById(key);
    api.storage.local.get(key).then(function (v) { box.checked = v[key] !== false; });
    box.addEventListener("change", function () {
      var o = {}; o[key] = box.checked;
      api.storage.local.set(o);
    });
  });
})();
