import { unlock, seal } from "./vault.mjs";
const $ = (id) => document.getElementById(id),
  demo = ["Personal", "Work", "Family"],
  usage = [10.5, 11.3, 6.6],
  colors = ["#3987fe", "#8672ed", "#20b6b0"];
const client =
  "955738487841-3j97jreejjfl8jfg6tviqfek5dqcqftd.apps.googleusercontent.com";
const folder = "application/vnd.google-apps.folder",
  root = "https://www.googleapis.com/drive/v3/";
let accounts = [],
  selected = null,
  trail = [],
  mode = "",
  timer,
  session = 0,
  action;
function el(tag, text = "", cls = "") {
  let n = document.createElement(tag);
  n.className = cls;
  n.textContent = text;
  return n;
}
function btn(label, fn, cls) {
  let b = el("button", label, cls);
  b.onclick = () => run(fn);
  return b;
}
function notice(msg) {
  clearTimeout(timer);
  $("toast").textContent = msg;
  $("toast").hidden = false;
  timer = setTimeout(() => ($("toast").hidden = true), 6500);
}
async function run(fn) {
  try {
    await fn();
  } catch (e) {
    notice(
      e.name === "OperationError"
        ? "Wrong password or damaged file."
        : e.message,
    );
  }
}
demo.forEach((name, i) => {
  let row = el("div", "", "between"),
    a = el("span", name),
    dot = el("i", "", "dot");
  dot.style.background = colors[i];
  a.prepend(dot);
  row.append(a, el("span", usage[i] + " / 15 GB"));
  $("samples").append(row);
});
function save(file) {
  let a = el("a");
  a.href = URL.createObjectURL(file);
  a.download = file.name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
}
function dialog(title, text, kind = "", fn) {
  $("heading").textContent = title;
  $("details").textContent = text;
  $("form").reset();
  $("picker").hidden = !["local", "upload"].includes(kind);
  $("picker").required = !$("picker").hidden;
  $("toggle").hidden = kind !== "upload";
  $("submit").hidden = !kind;
  $("submit").textContent =
    kind === "upload"
      ? "Upload to Drive"
      : kind === "unlock"
        ? "Decrypt & save"
        : "Save a local copy";
  function update() {
    let active =
      kind === "unlock" ||
      kind === "local" ||
      (kind === "upload" && $("encrypt").checked);
    $("password").hidden = $("warning").hidden = !active;
    $("repeat").hidden =
      !active ||
      kind === "unlock" ||
      (kind === "local" &&
        [...$("picker").files].every((f) => f.name.endsWith(".mcl")));
    for (let id of ["password", "repeat"]) $(id).required = !$(id).hidden;
  }
  $("encrypt").onchange = $("picker").onchange = update;
  update();
  action = fn;
  $("modal").showModal();
}
$("close").onclick = () => $("modal").close();
$("modal").onclose = () => {
  $("form").reset();
  action = null;
};
$("form").onsubmit = (e) => {
  e.preventDefault();
  if (!action) return;
  const pass = $("password").value;
  if (!$("repeat").hidden && (pass.length < 12 || pass !== $("repeat").value)) {
    alert("Enter matching passwords with 12 or more characters.");
    return;
  }
  const fn = action,
    files = [...$("picker").files],
    encrypt = $("encrypt").checked;
  $("modal").close();
  run(async () => {
    notice("Processing…");
    await fn(files, pass, encrypt);
    notice("Done");
  });
};
$("local").onclick = () =>
  dialog(
    "Local vault",
    "Choose a file to encrypt, or an existing .mcl file to decrypt. Nothing is uploaded.",
    "local",
    async (files, p) => {
      for (let f of files)
        save(await (f.name.endsWith(".mcl") ? unlock(f, p) : seal(f, p)));
    },
  );
$("privacy").onclick = () =>
  dialog(
    "Privacy",
    "This site uses Google Drive access to list, search, download, upload, organize and trash files you choose. File content and account details travel directly between your browser and Google. Access tokens and file lists are held in memory until you close the workspace or reload. Cloudflare serves the site and may process network logs. Google provides sign-in. We do not sell your data or use it for ads. Vault passwords stay on this device. File size and upload time remain visible to Google.",
  );
$("help").onclick = () =>
  dialog(
    "Help & account removal",
    "Close the workspace to forget all accounts in this tab. Revoke access at myaccount.google.com/connections. No separate website account is created. Files stay in Drive until you remove them. To recover an encrypted file, choose Local vault and enter the original password. For privacy information, open Privacy in the header.",
  );
function fmt(v) {
  return v == null
    ? ""
    : v >= 1e9
      ? (v / 1e9).toFixed(1) + " GB"
      : v >= 1e6
        ? (v / 1e6).toFixed(1) + " MB"
        : Math.ceil(v / 1024) + " KB";
}
async function api(a, path, options = {}, binary = false) {
  if (!a.token || Date.now() > a.exp)
    throw Error("Reconnect " + a.email + " to continue.");
  let res = await fetch(
    path.startsWith("upload/")
      ? "https://www.googleapis.com/" + path
      : root + path,
    {
      ...options,
      headers: { ...options.headers, Authorization: "Bearer " + a.token },
    },
  );
  if (!res.ok)
    throw Error(
      res.status === 401
        ? "Session expired. Reconnect Google Drive."
        : "Drive request failed (" +
            res.status +
            "). Check account permissions.",
    );
  return binary ? res.blob() : res.json();
}
async function load(a, reset = false) {
  if (reset) {
    a.files = [];
    a.next = null;
  }
  let params = new URLSearchParams({
    fields:
      "nextPageToken,files(id,name,size,mimeType,parents,trashed,md5Checksum,modifiedTime)",
    pageSize: "500",
    orderBy: "modifiedTime desc",
    q: "'me' in owners",
  });
  if (a.next) params.set("pageToken", a.next);
  let data = await api(a, "files?" + params);
  a.files.push(...(data.files || []));
  a.next = data.nextPageToken;
}
async function connect() {
  if (!window.google?.accounts?.oauth2) {
    notice("Google sign-in unavailable. Allow accounts.google.com and retry.");
    return;
  }
  const epoch = session;
  google.accounts.oauth2
    .initTokenClient({
      client_id: client,
      scope: "https://www.googleapis.com/auth/drive",
      include_granted_scopes: false,
      error_callback: () =>
        notice("Sign-in closed or blocked. Allow popups and retry."),
      callback: (r) =>
        run(async () => {
          if (!r.access_token) throw Error("Google access was not granted.");
          let a = {
            token: r.access_token,
            exp: Date.now() + r.expires_in * 1000,
          };
          const info = await api(
            a,
            "about?fields=user(emailAddress),storageQuota",
          );
          a.email = info.user.emailAddress;
          setQuota(a, info.storageQuota);
          await load(a, true);
          if (epoch !== session) return;
          accounts = accounts.filter((x) => x.token && x.email !== a.email);
          accounts.push(a);
          mode = "drive";
          choose(a);
        }),
    })
    .requestAccessToken({ prompt: "select_account" });
}
$("login").onclick = $("connect").onclick = () => run(connect);
$("explore").onclick = () => {
  mode = "demo";
  accounts = demo.map((email, i) => ({
    email,
    used: usage[i] * 1e9,
    capacity: 15e9,
    storage: usage[i] + " / 15 GB",
    files: ["Travel notes", "Project outline", "Recipes"].map((n, j) => {
      let f = new File(["MyCloudList sample • " + email + " " + n], n + ".txt");
      return {
        id: crypto.randomUUID(),
        name: f.name,
        size: f.size,
        local: f,
        md5Checksum: n,
        mimeType: "text/plain",
      };
    }),
  }));
  choose(null);
};
function choose(a) {
  selected = a;
  trail = [];
  $("search").value = "";
  $("view").value = "All files";
  render();
}
$("leave").onclick = () => {
  session++;
  accounts.forEach((a) => (a.token = null));
  accounts = [];
  mode = "";
  choose(null);
};
$("search").oninput = render;
$("view").onchange = render;
$("back").onclick = () => {
  trail.pop();
  render();
};
$("more").onclick = () =>
  run(async () => {
    for (let a of scope()) if (a.next) await load(a);
    render();
  });
const scope = () => (selected ? [selected] : accounts);
function setQuota(a, q) {
  a.used = Number(q.usage || 0);
  a.capacity = Number(q.limit || 0);
  a.storage = fmt(a.used) + (a.capacity ? " / " + fmt(a.capacity) : " used");
}
$("reload").onclick = () =>
  run(async () => {
    for (const a of scope()) if (a.token) await refresh(a);
    render();
  });
function render() {
  $("welcome").hidden = !!mode;
  $("workspace").hidden = !mode;
  if (!mode) return;
  $("title").textContent =
    mode === "demo" ? "Demo · Changes stay in this tab" : "My files";
  const used = scope().reduce((n, a) => n + a.used, 0);
  const capacity = scope().every((a) => a.capacity)
    ? scope().reduce((n, a) => n + a.capacity, 0)
    : 0;
  $("total").textContent =
    fmt(used) + " used" + (capacity ? " of " + fmt(capacity) : "");
  $("usage").hidden = !capacity;
  $("usage").max = capacity || 1;
  $("usage").value = used;
  $("accounts").replaceChildren(
    ...[null, ...accounts].map((a) =>
      btn(
        a ? a.email + " · " + a.storage : "All accounts",
        () => choose(a),
        a === selected ? "active" : "",
      ),
    ),
  );
  const parent = trail.at(-1),
    view = $("view").value,
    term = $("search").value.toLowerCase();
  $("location").textContent = parent
    ? trail.map((f) => f.name).join(" / ")
    : selected
      ? "All loaded files"
      : "Select an account to upload or create a folder.";
  $("back").hidden = !parent;
  $("more").hidden = !scope().some((a) => a.next);
  const rows = scope().flatMap((a) => a.files.map((f) => ({ a, f }))),
    counts = new Map();
  for (let { f } of rows)
    if (!f.trashed && f.md5Checksum)
      counts.set(f.md5Checksum, (counts.get(f.md5Checksum) || 0) + 1);
  $("files").replaceChildren();
  for (let { a, f } of rows) {
    if (
      Boolean(f.trashed) !== (view === "Trash") ||
      !f.name.toLowerCase().includes(term) ||
      (parent && !f.parents?.includes(parent.id))
    )
      continue;
    let vault = f.name.endsWith(".mcl"),
      dir = f.mimeType === folder;
    if (
      (view === "Vault" && !vault) ||
      (view === "Photos" && !f.mimeType?.startsWith("image/")) ||
      (view === "Videos" && !f.mimeType?.startsWith("video/")) ||
      (view === "Duplicates" && !(counts.get(f.md5Checksum) > 1))
    )
      continue;
    let row = el("div", "", "file between"),
      info = el("div");
    info.append(
      el("b", (dir ? "📁 " : vault ? "🔒 " : "") + f.name),
      el("br"),
      el("small", a.email + "  " + fmt(f.size)),
    );
    row.append(info);
    if (!f.trashed) {
      if (dir)
        row.append(
          btn("Open", () => {
            selected = a;
            trail.push(f);
            $("search").value = "";
            render();
          }),
        );
      else if (f.mimeType?.startsWith("application/vnd.google-apps."))
        row.append(
          btn("Open in Drive", () =>
            window.open(
              "https://drive.google.com/open?id=" + encodeURIComponent(f.id),
              "_blank",
              "noopener",
            ),
          ),
        );
      else
        row.append(
          btn(vault ? "Decrypt" : "Download", async () => {
            const download = async () =>
              f.local ||
              new File(
                [
                  await api(
                    a,
                    "files/" + encodeURIComponent(f.id) + "?alt=media",
                    {},
                    true,
                  ),
                ],
                f.name,
              );
            if (vault)
              dialog(
                "Unlock file",
                "Enter the password used at upload.",
                "unlock",
                async (_, p) => save(await unlock(await download(), p)),
              );
            else save(await download());
          }),
        );
    }
    row.append(
      btn(f.trashed ? "Restore" : "Trash", async () => {
        if (!f.trashed && !confirm("Move " + f.name + " to Trash?")) return;
        if (a.token)
          await api(a, "files/" + encodeURIComponent(f.id), {
            method: "PATCH",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ trashed: !f.trashed }),
          });
        f.trashed = !f.trashed;
        render();
      }),
    );
    $("files").append(row);
  }
  if (!$("files").childElementCount)
    $("files").append(el("p", "No matching files in the loaded results."));
}
async function put(a, name, file, destination = trail.at(-1)?.id) {
  if (!accounts.includes(a)) throw Error("Workspace closed.");
  const meta = {
    name,
    ...(destination ? { parents: [destination] } : {}),
    ...(!file ? { mimeType: folder } : {}),
  };
  if (mode === "demo") {
    a.files.unshift({
      ...meta,
      local: file,
      id: crypto.randomUUID(),
      size: file?.size,
      mimeType: file?.type || meta.mimeType,
    });
    return;
  }
  if (!file) {
    await api(a, "files", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(meta),
    });
    return;
  }
  const b = crypto.randomUUID(),
    type = "multipart/related; boundary=" + b;
  const body = new Blob(
    [
      "--" + b + "\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n",
      JSON.stringify(meta),
      "\r\n--" +
        b +
        "\r\nContent-Type: " +
        (file.type || "application/octet-stream") +
        "\r\n\r\n",
      file,
      "\r\n--" + b + "--\r\n",
    ],
    { type },
  );
  await api(a, "upload/drive/v3/files?uploadType=multipart", {
    method: "POST",
    body,
  });
}
async function refresh(a) {
  if (a.token) {
    await load(a, true);
    setQuota(a, (await api(a, "about?fields=storageQuota")).storageQuota);
  }
  $("view").value = "All files";
  $("search").value = "";
  render();
}
$("folder").onclick = () =>
  run(async () => {
    const a = selected;
    if (!a) return notice("Choose an account first.");
    let name = prompt("Folder name")?.trim();
    if (name) {
      await put(a, name);
      await refresh(a);
    }
  });
$("upload").onclick = () => {
  const a = selected,
    destination = trail.at(-1)?.id;
  if (!a) return notice("Choose an account first.");
  dialog(
    "Upload files",
    mode === "demo"
      ? "Demo only. Files disappear when you close this tab."
      : "Destination: " + a.email,
    "upload",
    async (files, p, encrypt) => {
      for (let file of files) {
        const f = encrypt ? await seal(file, p) : file;
        if (!accounts.includes(a)) throw Error("Workspace closed.");
        await put(a, f.name, f, destination || null);
      }
      await refresh(a);
    },
  );
};
