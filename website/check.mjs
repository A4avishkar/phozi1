import { chromium } from "playwright-core";
import { createServer } from "node:http";
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";

fs.mkdirSync("build", { recursive: true });
const publicDir = path.resolve("public");
const mimeTypes = {
  html: "text/html; charset=utf-8",
  mjs: "text/javascript; charset=utf-8",
  css: "text/css; charset=utf-8",
  webp: "image/webp",
  jpg: "image/jpeg",
  png: "image/png",
  svg: "image/svg+xml",
  txt: "text/plain; charset=utf-8",
  xml: "application/xml; charset=utf-8",
  webmanifest: "application/manifest+json; charset=utf-8",
};

const server = createServer((req, res) => {
  const urlPath = decodeURIComponent((req.url || "/").split("?")[0]);
  const rel = urlPath === "/" ? "index.html" : urlPath.replace(/^\/+/, "");
  let filePath = path.resolve(publicDir, rel);
  if (
    filePath.startsWith(publicDir + path.sep) &&
    !fs.existsSync(filePath) &&
    fs.existsSync(filePath + ".html")
  ) {
    filePath += ".html";
  }
  if (
    !filePath.startsWith(publicDir + path.sep) ||
    !fs.existsSync(filePath) ||
    fs.statSync(filePath).isDirectory()
  ) {
    res.writeHead(404, { "content-type": "text/html; charset=utf-8" });
    res.end(fs.readFileSync(path.join(publicDir, "404.html")));
    return;
  }
  const ext = path.extname(filePath).slice(1).toLowerCase();
  res.setHeader("content-type", mimeTypes[ext] || "application/octet-stream");
  res.end(fs.readFileSync(filePath));
}).listen(0, "127.0.0.1");

async function launchBrowser() {
  const opts = { headless: true };
  if (process.env.PW_CHANNEL) opts.channel = process.env.PW_CHANNEL;
  try {
    return await chromium.launch(opts);
  } catch {
    try {
      return await chromium.launch({ ...opts, channel: "msedge" });
    } catch {
      const cacheDir = path.join(
        process.env.HOME || "",
        ".cache/ms-playwright",
      );
      if (fs.existsSync(cacheDir)) {
        for (const entry of fs.readdirSync(cacheDir)) {
          const bin = path.join(cacheDir, entry, "chrome-linux/chrome");
          if (fs.existsSync(bin)) {
            return await chromium.launch({ ...opts, executablePath: bin });
          }
        }
      }
      throw new Error(
        "No Chromium or Edge browser binary found for Playwright.",
      );
    }
  }
}

const b = await launchBrowser();
try {
  const p = await b.newPage({ viewport: { width: 1300, height: 820 } });
  const errors = [];
  let limited = false;
  p.on("pageerror", (e) => errors.push("pageerror: " + e.message));
  p.on("console", (msg) => {
    if (limited && msg.location().url.startsWith("https://www.googleapis.com/drive/v3/files") && msg.text().includes("429")) return;
    if (msg.type() === "error") errors.push("console: " + msg.text());
  });

  await p.route("https://accounts.google.com/**", (r) =>
    r.fulfill({ status: 200, contentType: "application/javascript", body: "" }),
  );
  const baseUrl =
    process.argv[2] || "http://127.0.0.1:" + server.address().port;
  await p.goto(baseUrl, { waitUntil: "networkidle" });

  // Verify SEO tags and static SEO files
  const seo = await p.evaluate(() => ({
    title: document.title,
    desc: document.querySelector('meta[name="description"]')?.content,
    canonical: document.querySelector('link[rel="canonical"]')?.href,
    ogImage: document.querySelector('meta[property="og:image"]')?.content,
    jsonLd: document.querySelector('script[type="application/ld+json"]')
      ?.textContent,
  }));
  assert(seo.title.includes("MyCloudList"));
  assert(!seo.title.includes("AI "), "Title must not claim generative AI");
  const bodyText = (await p.textContent("body")).replace(/\s+/g, " ");
  assert(
    bodyText.includes("Non-Consensual Intimate Imagery (NCII)"),
    "Home page must explicitly state anti-NCII & no generative AI compliance",
  );
  assert(seo.desc && seo.desc.length > 80);
  assert.equal(seo.canonical, "https://mycloudlist.com/");
  assert.equal(seo.ogImage, "https://mycloudlist.com/og-image.jpg");
  assert(JSON.parse(seo.jsonLd)["@graph"].length >= 2);

  if (!process.argv[2]) {
    const robotsRes = await p.request.get(baseUrl + "/robots.txt");
    assert.equal(robotsRes.status(), 200);
    assert(
      (await robotsRes.text()).includes(
        "Sitemap: https://mycloudlist.com/sitemap.xml",
      ),
    );
    const sitemapRes = await p.request.get(baseUrl + "/sitemap.xml");
    assert.equal(sitemapRes.status(), 200);
    const privacyRes = await p.request.get(baseUrl + "/privacy.html");
    assert.equal(privacyRes.status(), 200);
    assert((await privacyRes.text()).includes("Limited Use"));
    const termsRes = await p.request.get(baseUrl + "/terms.html");
    assert.equal(termsRes.status(), 200);
    const redirectRes = await p.request.get(baseUrl + "/phozi/redirect.html");
    assert.equal(redirectRes.status(), 200);
    const notFoundRes = await p.request.get(baseUrl + "/nonexistent-page");
    assert.equal(notFoundRes.status(), 404);
  }

  await p.screenshot({ path: "build/cloud.png", fullPage: true });

  assert.equal(await p.locator("#explore, #crew, #preview").count(), 0);
  assert(await p.isHidden("#workspace"));
  assert(await p.isVisible("#login"));
  await p.click("#local");
  await p.setInputFiles("#picker", {
    name: "file.txt",
    mimeType: "text/plain",
    buffer: Buffer.from("clouds"),
  });
  await p.fill("#password", "test-pass-123");
  await p.fill("#repeat", "test-pass-123");
  const encrypted = p.waitForEvent("download", { timeout: 10000 });
  await p.click("#submit");
  const sealed = await encrypted;
  await p.click("#local");
  await p.setInputFiles("#picker", {
    name: sealed.suggestedFilename(),
    mimeType: "application/octet-stream",
    buffer: fs.readFileSync(await sealed.path()),
  });
  await p.fill("#password", "test-pass-123");
  const restored = p.waitForEvent("download", { timeout: 10000 });
  await p.click("#submit");
  assert.equal(
    fs.readFileSync(await (await restored).path(), "utf8"),
    "clouds",
  );
  assert(await p.isHidden("#busy-bar"));
  await p.setViewportSize({ width: 390, height: 844 });
  await p.screenshot({ path: "build/cloud-mobile.png", fullPage: true });
  assert(await p.evaluate(() => document.body.scrollWidth <= innerWidth));

  let second = false;
  p.on("request", req => {
    if (req.headers().authorization && new URL(req.url()).origin !== "https://www.googleapis.com") errors.push("Unexpected token destination");
  });
  // Simulated Google sign-in flow
  await p.route("https://www.googleapis.com/**", async (r) => {
    const req = r.request();
    const url = new URL(req.url());
    assert.equal(req.headers().authorization, "Bearer simulated");
    if (limited && url.pathname.endsWith("/files")) {
      return r.fulfill({status:429,json:{},headers:{"Access-Control-Allow-Origin":"*"}});
    }
    const data = url.pathname.endsWith("/about")
      ? {
          user: second
            ? { emailAddress: "work@example.com", displayName: "Work Profile" }
            : {
                emailAddress: "sample@example.com",
                displayName: "Alex Jones",
                photoLink: "https://lh3.googleusercontent.com/test-avatar",
              },
          storageQuota: { usage: "1000000000", limit: "15000000000" },
        }
      : {
          files: [
            {
              name: "Projects",
              id: "fld-1",
              mimeType: "application/vnd.google-apps.folder",
              modifiedTime: "2026-12-18T11:00:00Z",
            },
            {
              name: "Design Assets",
              id: "fld-2",
              mimeType: "application/vnd.google-apps.folder",
              modifiedTime: "2026-12-18T10:30:00Z",
            },
            {
              name: "Example.txt",
              id: "123",
              mimeType: "text/plain",
              size: 123,
              modifiedTime: "2026-12-18T10:00:00Z",
            },
            {
              name: "Backup.pdf.mcl",
              id: "456",
              mimeType: "application/octet-stream",
              size: 4096,
              modifiedTime: "2026-12-18T09:00:00Z",
            },
            {
              name: "Spec.pdf",
              id: "789",
              mimeType: "application/pdf",
              size: 2048,
              parents: ["fld-1"],
              modifiedTime: "2026-12-18T08:00:00Z",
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
  await p.route("https://lh3.googleusercontent.com/test-avatar", (r) =>
    r.fulfill({ path: path.join(publicDir, "favicon.png") }),
  );
  await p.click("#login");
  await p.getByText("Example.txt").waitFor({ timeout: 5000 });
  assert.equal(await p.textContent("#total"), "1.0 GB used of 15.0 GB");
  await p.waitForFunction(()=>document.querySelector("#profile img")?.naturalWidth>0);
  limited=true;
  await p.click("#reload");
  await p.waitForFunction(()=>document.querySelector("#toast").textContent.includes("request limit reached"),null,{timeout:5000});
  await p.click("#accounts button:first-child");
  assert(await p.getByText("Example.txt").isVisible());
  limited=false;
  second=true;
  await p.click("#profile");
  await p.click("#another");
  await p.getByText("Welcome, Work").waitFor({ timeout: 5000 });
  assert.equal(await p.textContent("#profile .portrait"), "WP");
  await p.screenshot({ path: "build/dashboard-mobile.png", fullPage: true });
  await p.click("#profile");
  await p.click("#profiles button:first-child");
  assert.equal(await p.textContent("#total"), "2.0 GB used of 30.0 GB");
  await p.click("#profile");
  await p.click("#profiles button:nth-child(2)");
  assert.equal(await p.textContent("#title"), "Welcome, Alex");
  await p.click("#run-audit");
  await p.setViewportSize({ width: 1280, height: 800 });
  await p.screenshot({ path: "build/dashboard-desktop.png", fullPage: true });
  await p.getByRole("button", { name: "Open", exact: true }).first().click();
  await p.getByText("Spec.pdf").waitFor({ timeout: 5000 });
  const crumbColor = await p
    .locator("#breadcrumbs .crumb")
    .first()
    .evaluate((el) => getComputedStyle(el).color);
  assert.notEqual(crumbColor, "rgb(255, 255, 255)");
  await p.screenshot({ path: "build/dashboard-folder.png", fullPage: true });
  await p.click("#back");
  await p.click("#export");
  await p.getByRole("button", { name: "Disconnect", exact: true }).click();
  assert.equal(await p.locator("#accounts button").count(), 2);
  await p.click("#leave");
  assert(await p.isHidden("#profile"));
  assert.equal(await p.textContent("#total"),"");
  assert.equal(await p.textContent("#files"),"");
  assert.equal(
    errors.length,
    0,
    "Unexpected browser errors: " + errors.join("; "),
  );
  console.log("All SEO, encryption, workspace, mobile & error checks PASSED");
} finally {
  await b.close();
  server.close();
}
