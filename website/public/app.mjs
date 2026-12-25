import { unlock, seal } from "./vault.mjs";

const $ = (id) => document.getElementById(id),
  demo = ["Personal", "Work", "Family"],
  usage = [10.5, 11.3, 6.6],
  colors = ["#3987fe", "#8672ed", "#20b6b0"];

const client =
  "955738487841-3j97jreejjfl8jfg6tviqfek5dqcqftd.apps.googleusercontent.com";
const folderMime = "application/vnd.google-apps.folder",
  root = "https://www.googleapis.com/drive/v3/";

const HERO_MODES = {
  welcome: {
    img: "/chars/mascot-logo.webp",
    badge: "Interactive",
    speech: "Hi! Tap a mode below or launch the live Drive demo.",
    used: "28.4 GB",
    cap: "of 45 GB used",
  },
  analyst: {
    img: "/chars/analyst.webp",
    badge: "Space Scan",
    speech: "I spot MD5 duplicates & giant files across every connected Drive!",
    used: "3.2 GB",
    cap: "reclaimable waste",
  },
  captain: {
    img: "/chars/captain.webp",
    badge: "Vault Guard",
    speech: "Captain reporting! AES-256-GCM keeps .mcl files locked on-device.",
    used: "600k",
    cap: "PBKDF2 rounds",
  },
  uploader: {
    img: "/chars/uploader.webp",
    badge: "Fast Upload",
    speech: "Drag, encrypt, and beam files straight to Google Drive!",
    used: "0 B",
    cap: "stored on our server",
  },
};

const CREW_INFO = {
  welcome: {
    img: "/chars/mascot-logo.webp",
    title: "Cloudy · Multi-Drive Onboarding",
    desc: "Connects Personal, Work, and Family Google accounts into one unified search view—with zero password sharing.",
    cmd: "reset",
  },
  analyst: {
    img: "/chars/analyst.webp",
    title: "Analyst · Duplicates & Space Audit",
    desc: "Compares MD5 checksums across accounts and ranks your largest files so you can reclaim quota in seconds.",
    cmd: "duplicates",
  },
  captain: {
    img: "/chars/captain.webp",
    title: "Captain · Vault Security Lead",
    desc: "Locks private uploads into .mcl files using PBKDF2-SHA256 (600,000 iterations) and AES-256-GCM before upload.",
    cmd: "vault",
  },
  uploader: {
    img: "/chars/uploader.webp",
    title: "Booster · Encrypted .mcl Uploads",
    desc: "Handles batch drag-and-drop uploads directly from your browser to Google Drive with live progress.",
    cmd: "largest",
  },
  loading: {
    img: "/chars/loading.webp",
    title: "Syncer · Live PBKDF2 & Drive Sync",
    desc: "Tracks pagination, background key derivation, and Drive folder updates without blocking your workspace.",
    cmd: "photos",
  },
  trouble: {
    img: "/chars/trouble.webp",
    title: "Guardian · Session & Error Alerts",
    desc: "Watches for expired OAuth tokens or wrong vault passwords and guides you with one-click recovery.",
    cmd: "audit",
  },
};

let accounts = [],
  selected = null,
  trail = [],
  mode = "",
  timer,
  session = 0,
  action = null,
  authPending = false,
  busyCount = 0;

function el(tag, text = "", cls = "") {
  const n = document.createElement(tag);
  if (cls) n.className = cls;
  if (text !== undefined && text !== null) n.textContent = text;
  return n;
}

function btn(label, fn, cls = "") {
  const b = el("button", label, cls);
  b.type = "button";
  b.onclick = () => run(fn, b);
  return b;
}

function popImage(imgEl, src) {
  if (!imgEl) return;
  if (imgEl.getAttribute("src") !== src) {
    imgEl.setAttribute("src", src);
  }
  imgEl.classList.remove("is-popping");
  void imgEl.offsetWidth;
  imgEl.classList.add("is-popping");
}

function setCopilotState(charKey, title, message) {
  const map = {
    captain: "/chars/captain.webp",
    analyst: "/chars/analyst.webp",
    uploader: "/chars/uploader.webp",
    loading: "/chars/loading.webp",
    trouble: "/chars/trouble.webp",
    peace: "/chars/mascot-logo.webp",
    welcome: "/chars/mascot-logo.webp",
  };
  if ($("ws-mascot")) popImage($("ws-mascot"), map[charKey] || map.captain);
  if ($("copilot-status-title") && title)
    $("copilot-status-title").textContent = title;
  if ($("copilot-message") && message)
    $("copilot-message").textContent = message;
}

function notice(msg, isError = false) {
  clearTimeout(timer);
  $("toast").textContent = msg;
  $("toast").hidden = false;
  if (isError && mode) {
    setCopilotState("trouble", "Guardian Alert", msg);
  }
  timer = setTimeout(() => {
    $("toast").hidden = true;
  }, 5500);
}

function setBusy(text = "") {
  if (text) {
    busyCount++;
    $("busy-text").textContent = text;
    $("busy-bar").hidden = false;
    setCopilotState("loading", "Syncer Working…", text);
  } else {
    busyCount = Math.max(0, busyCount - 1);
    if (busyCount === 0) $("busy-bar").hidden = true;
  }
}

async function run(fn, triggerEl) {
  if (triggerEl) triggerEl.disabled = true;
  try {
    await fn();
  } catch (e) {
    notice(
      e.name === "OperationError"
        ? "Wrong password or damaged vault file."
        : e.message || "Something went wrong.",
      true,
    );
  } finally {
    if (triggerEl) triggerEl.disabled = false;
  }
}

// Hero interactive stage & 3D parallax
const heroKeys = Object.keys(HERO_MODES);
let heroIdx = 0;

function setHeroMode(key) {
  const cfg = HERO_MODES[key] || HERO_MODES.welcome;
  heroIdx = Math.max(0, heroKeys.indexOf(key));
  popImage($("hero-mascot"), cfg.img);
  $("stage-badge").textContent = cfg.badge;
  $("hero-speech").textContent = cfg.speech;
  $("preview-used").textContent = cfg.used;
  $("preview-cap").textContent = cfg.cap;
  document.querySelectorAll("[data-hero-mode]").forEach((b) => {
    b.classList.toggle("is-active", b.dataset.heroMode === key);
  });
}

document.querySelectorAll("[data-hero-mode]").forEach((b) => {
  b.addEventListener("click", () => setHeroMode(b.dataset.heroMode));
});

$("mascot-arena")?.addEventListener("click", () => {
  heroIdx = (heroIdx + 1) % heroKeys.length;
  setHeroMode(heroKeys[heroIdx]);
});

const stageEl = $("preview");
stageEl?.addEventListener("pointermove", (e) => {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  const r = stageEl.getBoundingClientRect();
  const x = (e.clientX - r.left) / r.width - 0.5;
  const y = (e.clientY - r.top) / r.height - 0.5;
  stageEl.style.transform = `perspective(900px) rotateY(${(x * 5).toFixed(2)}deg) rotateX(${(-y * 5).toFixed(2)}deg)`;
});
stageEl?.addEventListener("pointerleave", () => {
  stageEl.style.transform = "";
});

// Crew showcase interactive switcher
let pendingDemoCmd = "";
function selectCrew(key) {
  const info = CREW_INFO[key] || CREW_INFO.welcome;
  document.querySelectorAll("[data-crew]").forEach((card) => {
    card.classList.toggle("is-selected", card.dataset.crew === key);
  });
  popImage($("spotlight-img"), info.img);
  $("spotlight-name").textContent = info.title;
  $("spotlight-desc").textContent = info.desc;
  pendingDemoCmd = info.cmd;
}

document.querySelectorAll("[data-crew]").forEach((card) => {
  card.addEventListener("click", () => selectCrew(card.dataset.crew));
});

$("crew-try-btn")?.addEventListener("click", () => {
  $("explore").click();
  if (pendingDemoCmd) runCopilotCommand(pendingDemoCmd);
});

// Render landing storage preview list
demo.forEach((name, i) => {
  const row = el("div", "", "between"),
    a = el("span", name),
    dot = el("i", "", "dot");
  dot.style.background = colors[i];
  a.prepend(dot);
  row.append(a, el("span", usage[i] + " / 15 GB"));
  $("samples").append(row);
});

function save(file) {
  const a = el("a");
  a.href = URL.createObjectURL(file);
  a.download = file.name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
}

function fmt(v) {
  if (v == null || Number.isNaN(Number(v))) return "";
  const n = Number(v);
  if (n >= 1e9) return (n / 1e9).toFixed(1) + " GB";
  if (n >= 1e6) return (n / 1e6).toFixed(1) + " MB";
  return Math.max(1, Math.ceil(n / 1024)) + " KB";
}

function fmtDate(iso) {
  if (!iso) return "";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return d.toLocaleDateString(undefined, {
    year: "numeric",
    month: "short",
    day: "numeric",
  });
}

function passwordScore(p) {
  if (!p) return { pct: 0, label: "", color: "#cbd5e1" };
  let s = 0;
  if (p.length >= 12) s += 2;
  if (p.length >= 16) s += 1;
  if (/[a-z]/.test(p) && /[A-Z]/.test(p)) s += 1;
  if (/\d/.test(p)) s += 1;
  if (/[^A-Za-z0-9]/.test(p)) s += 1;
  if (p.length < 12) {
    return {
      pct: Math.min(35, Math.round((p.length / 12) * 35)),
      label: `${p.length}/12 characters minimum`,
      color: "#d93025",
    };
  }
  if (s <= 3) return { pct: 60, label: "Good password", color: "#e37400" };
  if (s <= 5) return { pct: 82, label: "Strong password", color: "#1e8e3e" };
  return { pct: 100, label: "Very strong passphrase", color: "#137333" };
}

function showFormError(msg) {
  $("form-error").textContent = msg;
  $("form-error").hidden = !msg;
}

function dialog(config, fn) {
  const {
    title,
    text = "",
    kind = "",
    submitLabel = "Save",
    danger = false,
    showAccountSelect = false,
    textLabel = "Name",
    textValue = "",
    textPlaceholder = "",
  } = typeof config === "string"
    ? { title: config, text: fn, kind: "" }
    : config;

  $("heading").textContent = title;
  $("details").textContent = text;
  $("form").reset();
  showFormError("");

  $("password").type = "password";
  $("repeat").type = "password";
  $("toggle-pass").textContent = "Show";

  const hasPicker = kind === "local" || kind === "upload";
  $("picker-wrap").hidden = !hasPicker;
  $("picker").required = hasPicker;
  $("toggle").hidden = kind !== "upload";

  $("account-select-wrap").hidden = !showAccountSelect;
  if (showAccountSelect) {
    $("account-select").replaceChildren(
      ...accounts.map((a, idx) => {
        const opt = el("option", a.email);
        opt.value = String(idx);
        return opt;
      }),
    );
  }

  const hasTextInput = kind === "prompt";
  $("text-input-wrap").hidden = !hasTextInput;
  $("text-input").required = hasTextInput;
  if (hasTextInput) {
    $("text-input-label").textContent = textLabel;
    $("text-input").value = textValue;
    $("text-input").placeholder = textPlaceholder;
  }

  const hasSubmit = Boolean(kind);
  $("submit").hidden = !hasSubmit;
  $("cancel-btn").hidden = !hasSubmit;
  $("submit").className = danger ? "danger-btn" : "blue";
  $("submit").textContent = submitLabel;

  function update() {
    const files = [...$("picker").files];
    if (files.length === 1) {
      $("picked-summary").textContent =
        `${files[0].name} (${fmt(files[0].size)})`;
    } else if (files.length > 1) {
      const totalBytes = files.reduce((n, f) => n + f.size, 0);
      $("picked-summary").textContent =
        `${files.length} files selected (${fmt(totalBytes)})`;
    } else {
      $("picked-summary").textContent =
        kind === "local"
          ? "Choose any file to encrypt, or a .mcl file to decrypt"
          : "Max 32 MiB per encrypted .mcl file";
    }

    const active =
      kind === "unlock" ||
      kind === "local" ||
      (kind === "upload" && $("encrypt").checked);
    $("pass-fields").hidden = !active;

    const allMcl =
      kind === "local" &&
      files.length > 0 &&
      files.every((f) => f.name.endsWith(".mcl"));
    const needsConfirm =
      active && kind !== "unlock" && !(kind === "local" && allMcl);
    $("repeat").hidden = !needsConfirm;
    $("strength").hidden = !needsConfirm;
    $("password").required = active;
    $("repeat").required = needsConfirm;

    if (needsConfirm) {
      const sc = passwordScore($("password").value);
      $("strength-fill").style.width = sc.pct + "%";
      $("strength-fill").style.background = sc.color;
      $("strength-text").textContent = sc.label;
    }
    showFormError("");
  }

  $("encrypt").onchange = $("picker").onchange = $("password").oninput = update;
  update();

  action = typeof config === "string" ? null : fn;
  $("modal").showModal();
  if (hasTextInput) $("text-input").focus();
}

$("toggle-pass").onclick = () => {
  const show = $("password").type === "password";
  $("password").type = show ? "text" : "password";
  $("repeat").type = show ? "text" : "password";
  $("toggle-pass").textContent = show ? "Hide" : "Show";
};

// Drag & drop support for file picker dropzone
const dropzone = $("picker-wrap");
["dragenter", "dragover"].forEach((ev) =>
  dropzone.addEventListener(ev, (e) => {
    e.preventDefault();
    dropzone.classList.add("dragover");
  }),
);
["dragleave", "drop"].forEach((ev) =>
  dropzone.addEventListener(ev, (e) => {
    e.preventDefault();
    dropzone.classList.remove("dragover");
  }),
);
dropzone.addEventListener("drop", (e) => {
  if (e.dataTransfer?.files?.length) {
    $("picker").files = e.dataTransfer.files;
    $("picker").dispatchEvent(new Event("change"));
  }
});

$("close").onclick = $("cancel-btn").onclick = () => $("modal").close();
$("modal").onclose = () => {
  $("form").reset();
  showFormError("");
  action = null;
};

$("form").onsubmit = (e) => {
  e.preventDefault();
  if (!action) return;
  showFormError("");

  if (!$("picker-wrap").hidden && !$("picker").files.length) {
    showFormError("Choose at least one file first.");
    return;
  }

  if (!$("text-input-wrap").hidden && !$("text-input").value.trim()) {
    showFormError("Please enter a valid name.");
    return;
  }

  const pass = $("password").value;
  if (!$("repeat").hidden && (pass.length < 12 || pass !== $("repeat").value)) {
    showFormError(
      pass.length < 12
        ? "Password must be at least 12 characters."
        : "Passwords do not match.",
    );
    return;
  }
  if ($("password").required && !pass) {
    showFormError("Enter your vault password.");
    return;
  }

  const fn = action,
    files = [...$("picker").files],
    encrypt = $("encrypt").checked,
    textVal = $("text-input").value.trim(),
    acctIdx = Number($("account-select").value || 0);

  $("modal").close();
  run(async () => {
    setBusy("Processing…");
    try {
      await fn({ files, pass, encrypt, textVal, acctIdx });
    } finally {
      setBusy("");
    }
  });
};

$("local").onclick = () =>
  dialog(
    {
      title: "Local vault",
      text: "Encrypt any file into a .mcl vault, or select an existing .mcl file to decrypt it. Everything stays on your device.",
      kind: "local",
      submitLabel: "Save a local copy",
    },
    async ({ files, pass }) => {
      let ok = 0;
      for (const f of files) {
        setBusy(`Processing ${f.name}…`);
        const out = await (f.name.endsWith(".mcl")
          ? unlock(f, pass)
          : seal(f, pass));
        save(out);
        ok++;
      }
      notice(`Saved ${ok} ${ok === 1 ? "file" : "files"} locally.`);
    },
  );

$("privacy").onclick = () =>
  dialog({
    title: "Privacy",
    text: "This site uses Google Drive access to list, search, download, upload, organize, rename, and trash files you choose. File content and account details travel directly between your browser and Google.\n\nOAuth access tokens and file lists are held strictly in tab memory until you disconnect, close the workspace, or reload. Read our full Privacy Policy at /privacy.html and Terms at /terms.html.",
  });

$("help").onclick = () =>
  dialog({
    title: "Help & account removal",
    text: "Close the workspace or click Disconnect to forget accounts in this tab. Revoke MyCloudList permissions anytime at myaccount.google.com/connections.\n\nNo separate website account is created. Encrypted .mcl files stay in your Drive until you remove them. To decrypt a local .mcl file offline, open Local vault and enter the original password.",
  });

function isExpired(a) {
  return Boolean(a.exp && Date.now() > a.exp - 30000);
}

async function api(a, path, options = {}, binary = false) {
  if (!a.token || isExpired(a)) {
    throw Error("Session expired for " + a.email + ". Reconnect to continue.");
  }
  const res = await fetch(
    path.startsWith("upload/")
      ? "https://www.googleapis.com/" + path
      : root + path,
    {
      ...options,
      headers: { ...options.headers, Authorization: "Bearer " + a.token },
    },
  );
  if (!res.ok) {
    if (res.status === 401) {
      a.exp = Date.now() - 1000;
      render();
      throw Error(
        "Session expired for " + a.email + ". Reconnect to continue.",
      );
    }
    throw Error(
      "Drive request failed (" + res.status + "). Check account permissions.",
    );
  }
  if (res.status === 204) return null;
  return binary ? res.blob() : res.json();
}

async function load(a, reset = false) {
  if (a.loading) return;
  a.loading = true;
  try {
    if (reset) {
      a.files = [];
      a.next = null;
    }
    const params = new URLSearchParams({
      fields:
        "nextPageToken,files(id,name,size,mimeType,parents,trashed,md5Checksum,modifiedTime)",
      pageSize: "500",
      orderBy: "modifiedTime desc",
      q: "'me' in owners",
    });
    if (a.next) params.set("pageToken", a.next);
    const data = await api(a, "files?" + params);
    if (reset) a.files = [];
    a.files.push(...(data.files || []));
    a.next = data.nextPageToken || null;
  } finally {
    a.loading = false;
  }
}

async function ensureGsiReady(maxWaitMs = 3500) {
  if (window.google?.accounts?.oauth2) return true;
  const start = Date.now();
  while (Date.now() - start < maxWaitMs) {
    await new Promise((r) => setTimeout(r, 150));
    if (window.google?.accounts?.oauth2) return true;
  }
  return false;
}

async function connect(loginHint = "") {
  if (authPending) {
    notice("Google sign-in is already open.");
    return;
  }
  if (!(await ensureGsiReady())) {
    notice(
      "Google sign-in unavailable. Allow accounts.google.com and retry.",
      true,
    );
    return;
  }
  authPending = true;
  const epoch = session;
  try {
    const tokenClient = google.accounts.oauth2.initTokenClient({
      client_id: client,
      scope: "https://www.googleapis.com/auth/drive",
      include_granted_scopes: false,
      error_callback: (err) => {
        authPending = false;
        const msg =
          err?.type === "popup_failed_to_open"
            ? "Pop-up was blocked. Allow pop-ups for mycloudlist.com and retry."
            : err?.type === "popup_closed"
              ? "Sign-in window was closed before completing."
              : "Sign-in closed or blocked. Allow pop-ups and retry.";
        notice(msg, true);
      },
      callback: (r) => {
        authPending = false;
        run(async () => {
          if (!r?.access_token) throw Error("Google access was not granted.");
          const ttlSec = Number(r.expires_in) || 3600;
          const a = {
            token: r.access_token,
            exp: Date.now() + ttlSec * 1000,
          };
          setBusy("Loading Google Drive account…");
          try {
            const info = await api(
              a,
              "about?fields=user(emailAddress,displayName,photoLink),storageQuota",
            );
            a.email = info.user.emailAddress;
            a.name = info.user.displayName || a.email.split("@")[0];
            a.photo = info.user.photoLink;
            setQuota(a, info.storageQuota);
            await load(a, true);
            if (epoch !== session) return;
            accounts = accounts.filter((x) => x.token && x.email !== a.email);
            accounts.push(a);
            mode = "drive";
            choose(a);
            window.scrollTo(0, 0);
            setCopilotState(
              "peace",
              "Connected!",
              `Synced ${a.email}. Ask me to sort largest files or check duplicates.`,
            );
            notice("Connected " + a.email);
          } finally {
            setBusy("");
          }
        });
      },
    });
    tokenClient.requestAccessToken({
      prompt: loginHint ? "" : "select_account",
      ...(loginHint ? { login_hint: loginHint } : {}),
    });
  } catch (e) {
    authPending = false;
    throw e;
  }
}

$("login").onclick =
  $("connect").onclick =
  $("add-account").onclick =
    () => run(() => connect());

$("explore").onclick = () => {
  mode = "demo";
  const now = Date.now();
  accounts = demo.map((email, i) => {
    const folderId = "demo-folder-" + i;
    const files = [
      {
        id: folderId,
        name: email + " Docs",
        mimeType: folderMime,
        modifiedTime: new Date(now - 3600e3 * (i + 1)).toISOString(),
      },
      ...["Travel notes", "Project outline", "Recipes"].map((n, j) => {
        const f = new File(
          ["MyCloudList sample • " + email + " " + n],
          n + ".txt",
          { type: "text/plain" },
        );
        return {
          id: crypto.randomUUID(),
          name: f.name,
          size: f.size,
          local: f,
          parents: j === 1 ? [folderId] : undefined,
          md5Checksum:
            n === "Recipes" ? "shared-recipes-md5" : "md5-" + i + "-" + j,
          mimeType: "text/plain",
          modifiedTime: new Date(now - 86400e3 * (j + 1)).toISOString(),
        };
      }),
      {
        id: crypto.randomUUID(),
        name: i === 0 ? "Sunset_Beach.jpg" : "Team_Photo.jpg",
        size: (i + 2) * 2_400_000,
        mimeType: "image/jpeg",
        md5Checksum: "photo-" + i,
        local: new File(
          ["sample image data"],
          i === 0 ? "Sunset_Beach.jpg" : "Team_Photo.jpg",
          { type: "image/jpeg" },
        ),
        modifiedTime: new Date(now - 86400e3 * 5).toISOString(),
      },
    ];
    return {
      email,
      used: usage[i] * 1e9,
      capacity: 15e9,
      storage: usage[i] + " / 15 GB",
      files,
    };
  });
  choose(null);
  setCopilotState(
    "captain",
    "Demo Workspace Ready",
    "Try asking for 'duplicates', 'largest files', or click Run Space Audit!",
  );
};

function choose(a) {
  selected = a;
  trail = [];
  $("search").value = "";
  $("view").value = "All files";
  render();
}

function disconnectAccount(a) {
  if (a.token && window.google?.accounts?.oauth2?.revoke) {
    try {
      google.accounts.oauth2.revoke(a.token, () => {});
    } catch {
      // Ignore revoke errors on already-expired tokens
    }
  }
  a.token = null;
  accounts = accounts.filter((x) => x !== a);
  if (!accounts.length) {
    session++;
    mode = "";
    choose(null);
    return;
  }
  if (selected === a) selected = null;
  trail = [];
  render();
  notice("Disconnected " + a.email);
}

$("leave").onclick = () => {
  session++;
  accounts.forEach((a) => (a.token = null));
  accounts = [];
  mode = "";
  clearTimeout(timer);
  $("toast").hidden = true;
  choose(null);
};

$("search").oninput = render;
$("view").onchange = () => {
  const v = $("view").value;
  if (v === "Duplicates") {
    setCopilotState(
      "analyst",
      "Duplicate Detective",
      "Grouping identical MD5 checksums across loaded files.",
    );
  } else if (v === "Vault") {
    setCopilotState(
      "captain",
      "Vault Guard",
      "Showing client-side AES-256-GCM encrypted .mcl files.",
    );
  } else if (v === "Trash") {
    setCopilotState(
      "trouble",
      "Trash Inspector",
      "Restore files or Delete forever to reclaim Drive storage.",
    );
  } else {
    setCopilotState(
      "captain",
      "Cloud Copilot Ready",
      "Ask me to sort largest files, spot duplicates, or open your vault.",
    );
  }
  render();
};
$("sort").onchange = render;
$("back").onclick = () => {
  trail.pop();
  render();
};

// Workspace On-Device AI Copilot command parser
function runSpaceAudit() {
  const rows = scope().flatMap((a) => a.files);
  const md5Counts = new Map();
  let totalBytes = 0,
    dupWasted = 0,
    trashBytes = 0,
    vaultCount = 0,
    bigCount = 0;

  for (const f of rows) {
    const sz = Number(f.size || 0);
    if (f.trashed) {
      trashBytes += sz;
      continue;
    }
    totalBytes += sz;
    if (f.name.endsWith(".mcl")) vaultCount++;
    if (sz >= 5_000_000) bigCount++;
    if (f.md5Checksum) {
      const list = md5Counts.get(f.md5Checksum) || [];
      list.push(sz);
      md5Counts.set(f.md5Checksum, list);
    }
  }
  for (const list of md5Counts.values()) {
    if (list.length > 1) dupWasted += list[0] * (list.length - 1);
  }
  const msg = `Audit complete: ${rows.length} items scanned (${fmt(totalBytes) || "0 KB"} active). Found ${fmt(dupWasted) || "0 KB"} duplicate waste, ${bigCount} big files (>5 MB), ${vaultCount} encrypted .mcl files, and ${fmt(trashBytes) || "0 KB"} in Trash.`;
  setCopilotState("analyst", "Space Audit Complete", msg);
}

function runCopilotCommand(rawInput) {
  const q = String(rawInput || "")
    .trim()
    .toLowerCase();
  if (!q) return;
  if (q.includes("audit") || q.includes("scan") || q.includes("report")) {
    runSpaceAudit();
    return;
  }
  if (q.includes("dup") || q.includes("same") || q.includes("copy")) {
    $("view").value = "Duplicates";
    $("search").value = "";
    setCopilotState(
      "analyst",
      "Duplicate Detective",
      "Switched to Duplicates view sorted by reclaimable space.",
    );
    render();
    return;
  }
  if (
    q.includes("large") ||
    q.includes("big") ||
    q.includes("size") ||
    q.includes("heavy") ||
    q.includes("bade")
  ) {
    $("view").value = "All files";
    $("sort").value = "size-desc";
    $("search").value = "";
    setCopilotState(
      "analyst",
      "Largest Files First",
      "Sorted your loaded files from largest to smallest.",
    );
    render();
    return;
  }
  if (
    q.includes("vault") ||
    q.includes("encrypt") ||
    q.includes("mcl") ||
    q.includes("lock")
  ) {
    $("view").value = "Vault";
    $("search").value = "";
    setCopilotState(
      "captain",
      "Vault Guard",
      "Filtered to encrypted .mcl vault files.",
    );
    render();
    return;
  }
  if (q.includes("photo") || q.includes("image") || q.includes("pic")) {
    $("view").value = "Photos";
    $("search").value = "";
    setCopilotState(
      "peace",
      "Photos Filter",
      "Showing image files across accounts.",
    );
    render();
    return;
  }
  if (q.includes("video") || q.includes("movie")) {
    $("view").value = "Videos";
    $("search").value = "";
    setCopilotState(
      "peace",
      "Videos Filter",
      "Showing video files across accounts.",
    );
    render();
    return;
  }
  if (q.includes("trash") || q.includes("delete")) {
    $("view").value = "Trash";
    $("search").value = "";
    setCopilotState(
      "trouble",
      "Trash View",
      "Showing items currently in Trash.",
    );
    render();
    return;
  }
  if (q.includes("export") || q.includes("csv")) {
    $("export").click();
    return;
  }
  if (q.includes("reset") || q.includes("all") || q.includes("clear")) {
    $("view").value = "All files";
    $("sort").value = "modified-desc";
    $("search").value = "";
    trail = [];
    setCopilotState(
      "captain",
      "All Files Restored",
      "Cleared filters and sorted by newest first.",
    );
    render();
    return;
  }

  $("view").value = "All files";
  $("search").value = rawInput.trim();
  setCopilotState(
    "analyst",
    "Smart Search",
    `Filtered files matching "${rawInput.trim()}".`,
  );
  render();
}

$("ai-form")?.addEventListener("submit", (e) => {
  e.preventDefault();
  runCopilotCommand($("ai-prompt").value);
});

document.querySelectorAll("[data-cmd]").forEach((chip) => {
  chip.addEventListener("click", () => {
    $("ai-prompt").value = "";
    runCopilotCommand(chip.dataset.cmd);
  });
});

$("run-audit")?.addEventListener("click", runSpaceAudit);

$("more").onclick = () =>
  run(async () => {
    setBusy("Loading more files…");
    try {
      for (const a of scope()) if (a.next) await load(a);
      render();
      setCopilotState(
        "peace",
        "Loaded More Files",
        "Finished fetching the next batch.",
      );
    } finally {
      setBusy("");
    }
  }, $("more"));

const scope = () => (selected ? [selected] : accounts);

function setQuota(a, q) {
  a.used = Number(q.usage || 0);
  a.capacity = Number(q.limit || 0);
  a.storage = fmt(a.used) + (a.capacity ? " / " + fmt(a.capacity) : " used");
}

$("reload").onclick = () =>
  run(async () => {
    setBusy("Refreshing Drive data…");
    try {
      for (const a of scope()) if (a.token) await refresh(a, false);
      render();
      setCopilotState(
        "peace",
        "Drive Synced",
        "Your file list and quota are up to date.",
      );
      notice("Refreshed.");
    } finally {
      setBusy("");
    }
  }, $("reload"));

function svgIcon(paths) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  svg.setAttribute("width", "18");
  svg.setAttribute("height", "18");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("fill", "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", "2");
  svg.setAttribute("stroke-linecap", "round");
  svg.setAttribute("stroke-linejoin", "round");
  svg.setAttribute("aria-hidden", "true");
  for (const d of paths) {
    const p = document.createElementNS(ns, "path");
    p.setAttribute("d", d);
    svg.append(p);
  }
  return svg;
}

function fileVisual(f) {
  if (f.mimeType === folderMime) {
    return {
      cls: "dir",
      color: "#b76e00",
      paths: [
        "M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z",
      ],
    };
  }
  if (f.name.endsWith(".mcl")) {
    return {
      cls: "vault",
      color: "#5b3fd6",
      paths: [
        "M7 11V7a5 5 0 0 1 10 0v4",
        "M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2z",
      ],
    };
  }
  if (f.mimeType?.startsWith("image/")) {
    return {
      cls: "",
      color: "#1b64d6",
      paths: [
        "M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z",
        "M21 15l-5-5L5 21",
        "M8.5 8.5h.01",
      ],
    };
  }
  if (f.mimeType?.startsWith("video/")) {
    return {
      cls: "",
      color: "#1b64d6",
      paths: [
        "M23 7l-7 5 7 5V7z",
        "M3 5h11a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z",
      ],
    };
  }
  return {
    cls: "",
    color: "#2b5ba8",
    paths: [
      "M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z",
      "M14 2v6h6",
      "M8 13h8",
      "M8 17h5",
    ],
  };
}

function getFilteredRows() {
  const parent = trail.at(-1),
    view = $("view").value,
    term = $("search").value.trim().toLowerCase(),
    sortBy = $("sort").value;

  const allScopeRows = scope().flatMap((a) => a.files.map((f) => ({ a, f })));
  const counts = new Map();
  for (const { f } of allScopeRows) {
    if (!f.trashed && f.md5Checksum) {
      counts.set(f.md5Checksum, (counts.get(f.md5Checksum) || 0) + 1);
    }
  }

  const matched = [];
  for (const { a, f } of allScopeRows) {
    if (Boolean(f.trashed) !== (view === "Trash")) continue;
    if (term && !f.name.toLowerCase().includes(term)) continue;
    if (parent && !f.parents?.includes(parent.id)) continue;

    const isVault = f.name.endsWith(".mcl");
    if (
      (view === "Vault" && !isVault) ||
      (view === "Photos" && !f.mimeType?.startsWith("image/")) ||
      (view === "Videos" && !f.mimeType?.startsWith("video/")) ||
      (view === "Duplicates" && !(counts.get(f.md5Checksum) > 1))
    ) {
      continue;
    }
    matched.push({ a, f });
  }

  matched.sort((x, y) => {
    const aDir = x.f.mimeType === folderMime ? 0 : 1;
    const bDir = y.f.mimeType === folderMime ? 0 : 1;
    if (sortBy === "modified-desc" && aDir !== bDir && !term) {
      return aDir - bDir;
    }
    if (sortBy === "size-desc") {
      return Number(y.f.size || 0) - Number(x.f.size || 0);
    }
    if (sortBy === "size-asc") {
      return Number(x.f.size || 0) - Number(y.f.size || 0);
    }
    if (sortBy === "name-asc") {
      return x.f.name.localeCompare(y.f.name);
    }
    return (
      new Date(y.f.modifiedTime || 0).getTime() -
      new Date(x.f.modifiedTime || 0).getTime()
    );
  });

  return { matched, counts, allScopeRows };
}

function renderFileRow(a, f) {
  const isVault = f.name.endsWith(".mcl"),
    isDir = f.mimeType === folderMime,
    vis = fileVisual(f);

  const row = el("div", "", "file between"),
    main = el("div", "", "file-main"),
    badge = el("span", "", "file-badge " + vis.cls),
    meta = el("div", "", "file-meta");
  badge.style.color = vis.color;
  badge.append(svgIcon(vis.paths));

  const subParts = [a.email];
  if (f.size != null) subParts.push(fmt(f.size));
  const dateStr = fmtDate(f.modifiedTime);
  if (dateStr) subParts.push(dateStr);
  if (isVault) subParts.push("Encrypted .mcl");

  meta.append(
    el("b", f.name, "file-name"),
    el("small", subParts.join(" · "), "file-sub"),
  );
  main.append(badge, meta);
  row.append(main);

  const actions = el("div", "", "file-actions");

  if (!f.trashed) {
    if (isDir) {
      actions.append(
        btn("Open", () => {
          selected = a;
          trail.push(f);
          $("search").value = "";
          render();
        }),
      );
    } else if (f.mimeType?.startsWith("application/vnd.google-apps.")) {
      actions.append(
        btn("Open in Drive", () =>
          window.open(
            "https://drive.google.com/open?id=" + encodeURIComponent(f.id),
            "_blank",
            "noopener,noreferrer",
          ),
        ),
      );
    } else {
      actions.append(
        btn(isVault ? "Decrypt" : "Download", async () => {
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
          if (isVault) {
            dialog(
              {
                title: "Unlock file",
                text: `Enter the password used to encrypt ${f.name}.`,
                kind: "unlock",
                submitLabel: "Decrypt & save",
              },
              async ({ pass }) => {
                const unlocked = await unlock(await download(), pass);
                save(unlocked);
                setCopilotState(
                  "peace",
                  "Unlocked!",
                  `Decrypted ${unlocked.name} safely on-device.`,
                );
              },
            );
          } else {
            setBusy(`Downloading ${f.name}…`);
            try {
              save(await download());
              setCopilotState(
                "peace",
                "Downloaded",
                `Saved ${f.name} to your device.`,
              );
            } finally {
              setBusy("");
            }
          }
        }),
      );
    }

    actions.append(
      btn("Rename", () => {
        dialog(
          {
            title: "Rename item",
            text: `Choose a new name for "${f.name}".`,
            kind: "prompt",
            textLabel: "New name",
            textValue: f.name,
            submitLabel: "Rename",
          },
          async ({ textVal }) => {
            if (textVal === f.name) return;
            if (a.token) {
              await api(a, "files/" + encodeURIComponent(f.id), {
                method: "PATCH",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ name: textVal }),
              });
            }
            f.name = textVal;
            render();
            notice("Renamed.");
          },
        );
      }),
    );

    actions.append(
      btn("Trash", () => {
        dialog(
          {
            title: "Move to Trash?",
            text: `"${f.name}" will be moved to Google Drive Trash. You can restore it from the Trash view.`,
            kind: "confirm",
            submitLabel: "Move to Trash",
            danger: true,
          },
          async () => {
            if (a.token) {
              await api(a, "files/" + encodeURIComponent(f.id), {
                method: "PATCH",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ trashed: true }),
              });
            }
            f.trashed = true;
            render();
            notice("Moved to Trash.");
          },
        );
      }),
    );
  } else {
    actions.append(
      btn("Restore", async () => {
        if (a.token) {
          await api(a, "files/" + encodeURIComponent(f.id), {
            method: "PATCH",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ trashed: false }),
          });
        }
        f.trashed = false;
        render();
        notice("Restored from Trash.");
      }),
      btn(
        "Delete forever",
        () => {
          dialog(
            {
              title: "Delete forever?",
              text: `"${f.name}" will be permanently deleted and cannot be recovered.`,
              kind: "confirm",
              submitLabel: "Delete forever",
              danger: true,
            },
            async () => {
              if (a.token) {
                await api(a, "files/" + encodeURIComponent(f.id), {
                  method: "DELETE",
                });
              } else if (f.size) {
                a.used = Math.max(0, a.used - Number(f.size));
                setQuota(a, { usage: a.used, limit: a.capacity });
              }
              a.files = a.files.filter((x) => x !== f);
              render();
              notice("Permanently deleted.");
            },
          );
        },
        "danger-btn",
      ),
    );
  }

  row.append(actions);
  return row;
}

function avatar(a) {
  const initials = a ? (a.name || a.email).trim().split(/\s+/).slice(0,2).map(part=>part[0]).join("").toUpperCase() : "All";
  const circle = el("span", initials, "portrait");
  circle.setAttribute("aria-hidden","true");
  if (/^https:\/\/[a-z0-9.-]+\.googleusercontent\.com\//i.test(a?.photo || "")) {
    const img = new Image();
    img.alt = "";
    img.referrerPolicy = "no-referrer";
    img.onerror = () => img.remove();
    img.src = a.photo;
    circle.append(img);
  }
  return circle;
}

function accountTile(a) {
  const tile = btn("", () => {
    $("switcher").close();
    choose(a);
  }, "drive-tile");
  tile.setAttribute("aria-pressed", String(a === selected));
  const label = el("span","","identity");
  label.append(el("b",a ? a.name || a.email : "All accounts"));
  if (a?.name) label.append(el("small",a.email));
  label.append(el("small",a ? (a.token && isExpired(a) ? "Reconnect required" : a.storage) : accounts.length+" connected"));
  tile.append(avatar(a),label);
  return tile;
}

$("profile").onclick = () => {
  $("profiles").replaceChildren(...[null,...accounts].map(accountTile));
  $("switcher").showModal();
};
$("dismiss").onclick = () => $("switcher").close();
$("another").onclick = () => {
  $("switcher").close();
  run(() => connect());
};

function render() {
  $("landing").hidden = !!mode;
  $("welcome").hidden = !!mode;
  $("workspace").hidden = !mode;
  document.querySelector("header nav").hidden = mode === "drive";
  $("profile").hidden = mode !== "drive";
  $("profile").replaceChildren();
  if(mode==="drive") $("profile").append(avatar(selected || accounts[0]),el("span","Accounts"));
  if (!mode) {
    $("switcher").close();
    for (const id of ["profiles","accounts","account-bar","files"]) $(id)?.replaceChildren();
    return;
  }

  $("title").textContent =
    mode === "demo" ? "Demo · Changes stay in this tab" : selected ? "Welcome, " + selected.name.split(" ")[0] : "Your dashboard";
  $("workspace-sub").textContent =
    mode === "demo"
      ? "Interactive sandbox with local sample files"
      : `${accounts.length} connected ${accounts.length === 1 ? "Google account" : "Google accounts"} · In-memory session`;
  $("add-account").hidden = mode === "demo";

  const used = scope().reduce((n, a) => n + a.used, 0);
  const capacity = scope().every((a) => a.capacity)
    ? scope().reduce((n, a) => n + a.capacity, 0)
    : 0;
  $("total").textContent =
    fmt(used) + " used" + (capacity ? " of " + fmt(capacity) : "");
  $("usage").hidden = !capacity;
  $("usage").max = capacity || 1;
  $("usage").value = used;
  const pct = capacity ? Math.min(100, Math.round((used / capacity) * 100)) : 0;
  $("usage-fill").style.width = pct + "%";
  $("usage-pct").textContent = capacity ? pct + "% full" : "";

  $("accounts").replaceChildren(...[null,...accounts].map(accountTile));

  if (selected && mode === "drive") {
    $("account-bar").hidden = false;
    const expired = isExpired(selected);
    const left = el(
      "span",
      expired
        ? `Session expired for ${selected.email}. Reconnect to upload or download.`
        : `Active account: ${selected.email}`,
    );
    const right = el("div", "", "row compact-row");
    if (expired) {
      right.append(btn("Reconnect", () => connect(selected.email), "blue"));
    }
    right.append(
      btn("Disconnect", () => disconnectAccount(selected), "ghost-dark"),
    );
    $("account-bar").replaceChildren(left, right);
  } else {
    $("account-bar").hidden = true;
  }

  const parent = trail.at(-1);
  $("back").hidden = !parent;
  if (parent) {
    const crumbs = [
      btn(
        selected ? selected.email : "All files",
        () => {
          trail = [];
          render();
        },
        "crumb",
      ),
    ];
    trail.forEach((folder, idx) => {
      crumbs.push(el("span", "/", "crumb-sep"));
      crumbs.push(
        btn(
          folder.name,
          () => {
            trail = trail.slice(0, idx + 1);
            render();
          },
          "crumb",
        ),
      );
    });
    $("breadcrumbs").replaceChildren(...crumbs);
    $("location").textContent = "";
  } else {
    $("breadcrumbs").replaceChildren();
    $("location").textContent = selected
      ? "All loaded files"
      : "Viewing all connected accounts";
  }

  $("more").hidden = !scope().some((a) => a.next);

  const { matched, counts, allScopeRows } = getFilteredRows();

  let activeCount = 0,
    photoCount = 0,
    videoCount = 0,
    vaultCount = 0,
    dupCount = 0;
  for (const { f } of allScopeRows) {
    if (f.trashed) continue;
    activeCount++;
    if (f.mimeType?.startsWith("image/")) photoCount++;
    if (f.mimeType?.startsWith("video/")) videoCount++;
    if (f.name.endsWith(".mcl")) vaultCount++;
    if (f.md5Checksum && counts.get(f.md5Checksum) > 1) dupCount++;
  }
  $("breakdown").replaceChildren(
    el("span", `${activeCount} files loaded`, "stat-chip"),
    el("span", `${photoCount} photos`, "stat-chip"),
    el("span", `${videoCount} videos`, "stat-chip"),
    el("span", `${vaultCount} vault`, "stat-chip"),
    el("span", `${dupCount} duplicates`, "stat-chip"),
  );

  $("result-count").textContent =
    `${matched.length} ${matched.length === 1 ? "item" : "items"}`;

  $("files").replaceChildren();
  const view = $("view").value;

  if (view === "Duplicates" && matched.length > 0) {
    const groups = new Map();
    for (const item of matched) {
      const k = item.f.md5Checksum;
      if (!groups.has(k)) groups.set(k, []);
      groups.get(k).push(item);
    }
    const sortedGroups = [...groups.values()].sort((g1, g2) => {
      const w1 = Number(g1[0].f.size || 0) * (g1.length - 1);
      const w2 = Number(g2[0].f.size || 0) * (g2.length - 1);
      return w2 - w1;
    });
    const totalWasted = sortedGroups.reduce(
      (sum, g) => sum + Number(g[0].f.size || 0) * (g.length - 1),
      0,
    );
    $("files").append(
      el(
        "div",
        `${sortedGroups.length} duplicate ${sortedGroups.length === 1 ? "group" : "groups"} found · ${fmt(totalWasted) || "0 KB"} reclaimable`,
        "dup-banner",
      ),
    );
    for (const group of sortedGroups) {
      const wasted = Number(group[0].f.size || 0) * (group.length - 1);
      const hdr = el(
        "div",
        `${group.length} identical copies · ${fmt(wasted) || "0 KB"} extra`,
        "dup-group-header",
      );
      $("files").append(hdr);
      for (const { a, f } of group) {
        $("files").append(renderFileRow(a, f));
      }
    }
    return;
  }

  for (const { a, f } of matched) {
    $("files").append(renderFileRow(a, f));
  }

  if (!$("files").childElementCount) {
    const empty = el("div", "", "empty-state");
    empty.append(
      el("strong", "No matching files"),
      el(
        "p",
        scope().some((a) => a.next)
          ? "Try clearing your search or click Load more files below to scan older items."
          : "Try another search term, category filter, or upload a new file.",
      ),
    );
    $("files").append(empty);
  }
}

$("export").onclick = () => {
  const { matched } = getFilteredRows();
  if (!matched.length) {
    notice("No files to export.");
    return;
  }
  const esc = (v) => '"' + String(v ?? "").replace(/"/g, '""') + '"';
  const lines = [
    [
      "Account",
      "Name",
      "SizeBytes",
      "MimeType",
      "ModifiedTime",
      "Trashed",
      "Id",
    ]
      .map(esc)
      .join(","),
  ];
  for (const { a, f } of matched) {
    lines.push(
      [
        a.email,
        f.name,
        f.size ?? "",
        f.mimeType ?? "",
        f.modifiedTime ?? "",
        Boolean(f.trashed),
        f.id,
      ]
        .map(esc)
        .join(","),
    );
  }
  const file = new File(
    [lines.join("\n")],
    `mycloudlist-export-${new Date().toISOString().slice(0, 10)}.csv`,
    { type: "text/csv;charset=utf-8" },
  );
  save(file);
  setCopilotState(
    "peace",
    "Exported CSV",
    `Saved ${matched.length} file records to CSV.`,
  );
  notice(`Exported ${matched.length} rows to CSV.`);
};

async function put(a, name, file, destination = trail.at(-1)?.id) {
  if (!accounts.includes(a)) throw Error("Workspace closed.");
  const meta = {
    name,
    ...(destination ? { parents: [destination] } : {}),
    ...(!file ? { mimeType: folderMime } : {}),
  };
  if (mode === "demo") {
    a.files.unshift({
      ...meta,
      local: file,
      id: crypto.randomUUID(),
      size: file?.size,
      mimeType: file?.type || meta.mimeType,
      modifiedTime: new Date().toISOString(),
    });
    if (file?.size) {
      a.used += Number(file.size);
      setQuota(a, { usage: a.used, limit: a.capacity });
    }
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
    type = "multipart/related; boundary=" + b,
    safeMime = (file.type || "application/octet-stream").replace(
      /[\r\n]+/g,
      "",
    );
  const body = new Blob(
    [
      "--" + b + "\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n",
      JSON.stringify(meta),
      "\r\n--" + b + "\r\nContent-Type: " + safeMime + "\r\n\r\n",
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

async function refresh(a, resetView = false) {
  if (a.token) {
    await load(a, true);
    setQuota(a, (await api(a, "about?fields=storageQuota")).storageQuota);
  }
  if (resetView) {
    $("view").value = "All files";
    $("search").value = "";
  }
  render();
}

$("folder").onclick = () => {
  if (!accounts.length) return notice("Connect an account first.");
  const target = selected || (accounts.length === 1 ? accounts[0] : null);
  dialog(
    {
      title: "New folder",
      text: target
        ? `Create a folder in ${target.email}`
        : "Select the account for the new folder.",
      kind: "prompt",
      textLabel: "Folder name",
      textPlaceholder: "e.g. Tax Receipts 2026",
      showAccountSelect: !target,
      submitLabel: "Create folder",
    },
    async ({ textVal, acctIdx }) => {
      const a = target || accounts[acctIdx];
      if (!a) return;
      await put(a, textVal);
      await refresh(a, false);
      notice(`Created folder "${textVal}".`);
    },
  );
};

$("upload").onclick = () => {
  if (!accounts.length) return notice("Connect an account first.");
  const target = selected || (accounts.length === 1 ? accounts[0] : null),
    destination = trail.at(-1)?.id;
  dialog(
    {
      title: "Upload files",
      text:
        mode === "demo"
          ? "Demo sandbox: uploaded files stay only in this browser tab."
          : target
            ? "Destination: " + target.email
            : "Choose which Google account should receive these files.",
      kind: "upload",
      showAccountSelect: !target,
      submitLabel: "Upload to Drive",
    },
    async ({ files, pass, encrypt, acctIdx }) => {
      const a = target || accounts[acctIdx];
      if (!a) return;
      for (let i = 0; i < files.length; i++) {
        const file = files[i];
        setBusy(
          `${encrypt ? "Encrypting & uploading" : "Uploading"} ${i + 1} of ${files.length}: ${file.name}…`,
        );
        const f = encrypt ? await seal(file, pass) : file;
        if (!accounts.includes(a)) throw Error("Workspace closed.");
        await put(a, f.name, f, destination || null);
      }
      await refresh(a, false);
      setCopilotState(
        "uploader",
        "Upload Complete!",
        `Uploaded ${files.length} ${files.length === 1 ? "file" : "files"}${encrypt ? " (AES-256-GCM encrypted)" : ""}.`,
      );
      notice(
        `Uploaded ${files.length} ${files.length === 1 ? "file" : "files"}.`,
      );
    },
  );
};
