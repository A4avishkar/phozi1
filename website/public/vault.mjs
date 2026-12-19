const enc = new TextEncoder(),
  magic = enc.encode("MCL1");
export const limit = 32 * 1024 * 1024;
async function key(password, salt) {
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
  if (file.size > limit) throw Error("Vault files are limited to 32 MiB.");
  if (password.length < 12) throw Error("Use at least 12 characters.");
  const h = crypto.getRandomValues(new Uint8Array(32));
  h.set(magic);
  const body = await new Blob([
    enc.encode(file.name),
    new Uint8Array([0]),
    file,
  ]).arrayBuffer();
  const cipher = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv: h.slice(20), additionalData: h },
    await key(password, h.slice(4, 20)),
    body,
  );
  return new File([h, cipher], crypto.randomUUID() + ".mcl", {
    type: "application/octet-stream",
  });
}
export async function unlock(file, password) {
  if (file.size > limit + 4096) throw Error("Vault file too large.");
  const bytes = new Uint8Array(await file.arrayBuffer()),
    h = bytes.slice(0, 32);
  if (!magic.every((v, i) => v === h[i])) throw Error("Unknown file format.");
  const plain = new Uint8Array(
    await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: h.slice(20), additionalData: h },
      await key(password, h.slice(4, 20)),
      bytes.slice(32),
    ),
  );
  const i = plain.indexOf(0);
  if (i < 1) throw Error("Missing filename");
  return new File(
    [plain.slice(i + 1)],
    new TextDecoder().decode(plain.slice(0, i)).replace(/[\\/]/g, "_"),
  );
}
