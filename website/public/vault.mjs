const enc = new TextEncoder(),
  dec = new TextDecoder(),
  magic = enc.encode("MCL1");

export const limit = 32 * 1024 * 1024;

function sanitizeFilename(name) {
  const cleaned = String(name || "")
    // Strip ASCII control chars and Unicode Bidi override / directional chars
    .replace(/[\x00-\x1f\x7f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, "")
    .replace(/[\\/:"*?<>|]/g, "_")
    .trim();
  if (!cleaned || cleaned === "." || cleaned === "..") {
    return "unlocked-file";
  }
  return cleaned;
}

async function deriveKey(password, salt) {
  const material = await crypto.subtle.importKey(
    "raw",
    enc.encode(password),
    "PBKDF2",
    false,
    ["deriveKey"],
  );
  return crypto.subtle.deriveKey(
    { name: "PBKDF2", hash: "SHA-256", iterations: 600000, salt },
    material,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"],
  );
}

export async function seal(file, password) {
  if (!file) throw Error("No file selected.");
  if (file.size > limit) throw Error("Vault files are limited to 32 MiB.");
  if (typeof password !== "string" || password.length < 12) {
    throw Error("Use at least 12 characters.");
  }
  const safeName = sanitizeFilename(file.name);
  const h = crypto.getRandomValues(new Uint8Array(32));
  h.set(magic);
  const body = await new Blob([
    enc.encode(safeName),
    new Uint8Array([0]),
    file,
  ]).arrayBuffer();
  const cipher = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv: h.slice(20), additionalData: h },
    await deriveKey(password, h.slice(4, 20)),
    body,
  );
  return new File([h, cipher], crypto.randomUUID() + ".mcl", {
    type: "application/octet-stream",
  });
}

export async function unlock(file, password) {
  if (!file) throw Error("No file selected.");
  if (file.size < 32 + 16 + 2) throw Error("Invalid or truncated vault file.");
  if (file.size > limit + 4096) throw Error("Vault file too large.");
  const bytes = new Uint8Array(await file.arrayBuffer()),
    h = bytes.slice(0, 32);
  if (!magic.every((v, i) => v === h[i])) throw Error("Unknown file format.");
  const plain = new Uint8Array(
    await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: h.slice(20), additionalData: h },
      await deriveKey(password, h.slice(4, 20)),
      bytes.slice(32),
    ),
  );
  const i = plain.indexOf(0);
  if (i < 1) throw Error("Missing filename");
  const originalName = sanitizeFilename(dec.decode(plain.slice(0, i)));
  return new File([plain.slice(i + 1)], originalName);
}
