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
  p.on("pageerror", (e) => errors.push("pageerror: " + e.message));
  p.on("console", (msg) => {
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

  // Verify interactive animated hero mascot & crew showcase
  const brokenImgs = await p.evaluate(() =>
    [...document.querySelectorAll("img")]
      .filter((img) => !img.complete || img.naturalWidth === 0)
      .map((img) => img.getAttribute("src")),
  );
  assert.deepEqual(
    brokenImgs,
    [],
    "Broken images found: " + brokenImgs.join(", "),
  );

  await p.click('[data-hero-mode="analyst"]');
  assert(
    (await p.getAttribute("#hero-mascot", "src")).includes("analyst.webp"),
  );
  assert((await p.textContent("#hero-speech")).includes("duplicates"));

  await p.click('[data-crew="captain"]');
  assert((await p.textContent("#spotlight-name")).includes("Captain"));

  // Test Explore demo + AI Copilot + encryption + decryption + workspace actions
  await p.click("#explore", { timeout: 5000 });
  await p.screenshot({ path: "build/cloud-workspace.png" });

  // Test workspace AI Copilot commands & Space Audit
  await p.fill("#ai-prompt", "find duplicates");
  await p.click("#ai-go");
  assert.equal(await p.inputValue("#view"), "Duplicates");
  assert((await p.getAttribute("#ws-mascot", "src")).includes("analyst.webp"));
  await p.click("#run-audit");
  assert((await p.textContent("#copilot-message")).includes("Audit complete:"));
  await p.click('[data-cmd="reset"]');
  assert.equal(await p.inputValue("#view"), "All files");

  await p.click("#accounts button:nth-child(2)");

  // Test New folder modal
  await p.click("#folder");
  await p.fill("#text-input", "Vault Backups");
  await p.click("#submit");
  await p
    .getByText("Vault Backups", { exact: true })
    .waitFor({ timeout: 5000 });

  // Test encrypted upload & decrypt download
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

  // Test Duplicates view
  await p.click("#accounts button:nth-child(1)");
  await p.selectOption("#view", "Duplicates");
  await p.locator(".dup-banner").waitFor({ timeout: 5000 });

  // Test Sort largest first & CSV export
  await p.selectOption("#view", "All files");
  await p.selectOption("#sort", "size-desc");
  const csvDownload = p.waitForEvent("download", { timeout: 5000 });
  await p.click("#export");
  const csvText = fs.readFileSync(await (await csvDownload).path(), "utf8");
  assert(csvText.includes('"Account","Name","SizeBytes"'));

  // Leave workspace and check mobile layout
  await p.click("#leave");
  await p.setViewportSize({ width: 390, height: 844 });
  await p.screenshot({ path: "build/cloud-mobile.png", fullPage: true });
  assert(await p.evaluate(() => document.body.scrollWidth <= innerWidth));

  let second = false;
  // Simulated Google sign-in flow
  await p.route("https://www.googleapis.com/**", async (r) => {
    const req = r.request();
    const url = new URL(req.url());
    assert.equal(req.headers().authorization, "Bearer simulated");
    const data = url.pathname.endsWith("/about")
      ? {
          user: second ? {emailAddress:"work@example.com",displayName:"Work Profile"} : {emailAddress:"sample@example.com",displayName:"Alex Jones", photoLink:"https://lh3.googleusercontent.com/test-avatar"},
          storageQuota: { usage: "1000000000", limit: "15000000000" },
        }
      : {
          files: [
            {
              name: "Example.txt",
              id: "123",
              mimeType: "text/plain",
              size: 123,
              modifiedTime: "2026-12-18T10:00:00Z",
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
  await p.route("https://lh3.googleusercontent.com/test-avatar",r=>r.fulfill({path:path.join(publicDir,"favicon.png")}));
  await p.click("#login");
  await p.getByText("Example.txt").waitFor({ timeout: 5000 });
  assert.equal(await p.textContent("#total"), "1.0 GB used of 15.0 GB");
  await p.waitForFunction(()=>document.querySelector("#profile img")?.naturalWidth>0);
  second=true;
  await p.click("#profile");
  await p.click("#another");
  await p.getByText("Welcome, Work").waitFor({timeout:5000});
  assert.equal(await p.textContent("#profile .portrait"),"WP");
  await p.screenshot({path:"build/dashboard-mobile.png",fullPage:true});
  await p.click("#profile");
  await p.click("#profiles button:first-child");
  assert.equal(await p.textContent("#total"),"2.0 GB used of 30.0 GB");
  await p.click("#profile");
  await p.click("#profiles button:nth-child(2)");
  assert.equal(await p.textContent("#title"),"Welcome, Alex");
  await p.click("#leave");
  assert(await p.isHidden("#profile"));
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
