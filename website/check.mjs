import { chromium } from "playwright-core";
import { createServer } from "node:http";
import fs from "node:fs";
import assert from "node:assert/strict";
fs.mkdirSync("build", { recursive: true });
const server = createServer((req, res) => {
  let path = req.url === "/" ? "index.html" : req.url.slice(1);
  if (
    !["index.html", "app.mjs", "vault.mjs", "style.css", "sky.png"].includes(
      path,
    )
  ) {
    res.writeHead(404);
    res.end();
    return;
  }
  res.setHeader(
    "content-type",
    {
      mjs: "text/javascript",
      html: "text/html",
      css: "text/css",
      png: "image/png",
    }[path.split(".").pop()] + "; charset=utf-8",
  );
  res.end(fs.readFileSync(new URL("public/" + path, import.meta.url)));
}).listen(0, "127.0.0.1");
const b = await chromium.launch({ channel: "msedge", headless: true });
try {
  const p = await b.newPage({ viewport: { width: 1300, height: 820 } });
  p.on("pageerror", (e) => console.error(e));
  await p.route("https://accounts.google.com/**", (r) => r.abort());
  await p.goto(process.argv[2] || "http://127.0.0.1:" + server.address().port);
  await p.screenshot({ path: "build/cloud.png" });
  await p.click("#explore", { timeout: 5000 });
  await p.click("#accounts button:nth-child(2)");
  await p.click("#upload");
  await p.setInputFiles("#picker", {
    name: "file.txt",
    mimeType: "text/plain",
    buffer: Buffer.from("clouds"),
  });
  await p.check("#encrypt");
  await p.fill("#password", "test-pass-123");
  await p.fill("#repeat", "test-pass-123");
  await p.click("#submit");
  await p
    .getByText("Decrypt", { exact: true })
    .first()
    .click({ timeout: 8000 });
  await p.fill("#password", "test-pass-123");
  const download = p.waitForEvent("download", { timeout: 8000 });
  await p.click("#submit");
  assert.equal(
    fs.readFileSync(await (await download).path(), "utf8"),
    "clouds",
  );
  await p.click("#leave");
  await p.setViewportSize({ width: 390, height: 844 });
  await p.screenshot({ path: "build/cloud-mobile.png", fullPage: true });
  assert(await p.evaluate(() => document.body.scrollWidth <= innerWidth));
  await p.route("https://www.googleapis.com/**", async (r) => {
    const req = r.request();
    const url = new URL(req.url());
    assert.equal(req.headers().authorization, "Bearer simulated");
    const data = url.pathname.endsWith("/about")
      ? {
          user: { emailAddress: "sample@example.com" },
          storageQuota: { usage: "1000000000", limit: "15000000000" },
        }
      : {
          files: [
            {
              name: "Example.txt",
              id: "123",
              mimeType: "text/plain",
              size: 123,
            },
          ],
        };
    await r.fulfill({
      json: data,
      headers: { "Access-Control-Allow-Origin": "*" },
    });
  });
  await p.evaluate(() => {
    window.google = {
      accounts: {
        oauth2: {
          initTokenClient: ({ callback }) => ({
            requestAccessToken: () =>
              callback({ access_token: "simulated", expires_in: 3600 }),
          }),
        },
      },
    };
  });
  await p.click("#login");
  await p.getByText("Example.txt").waitFor({ timeout: 5000 });
  assert.equal(await p.textContent("#total"), "1.0 GB used of 15.0 GB");
  console.log("Browser encryption, download and mobile width OK");
} finally {
  await b.close();
  server.close();
}
