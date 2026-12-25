const params = new URLSearchParams(window.location.search);
history.replaceState(null, "", location.pathname);
const q = new URLSearchParams();

for (const key of ["code", "state", "error"]) {
  const val = params.get(key);
  if (val) q.set(key, val);
}

const target =
  "phozi://oauth2redirect" + (q.toString() ? "?" + q.toString() : "");

function tryOpenApp() {
  window.location.assign(target);
}

const btn = document.getElementById("openBtn");
if (btn) btn.addEventListener("click", tryOpenApp);

setTimeout(tryOpenApp, 350);
