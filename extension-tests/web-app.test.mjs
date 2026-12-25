// The built web app, served from a folder of a site as on GitHub Pages, at the size of an iPhone
// and an iPad. Nothing stands in for the browser here: storage and service worker are its own.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import http from "node:http";
import path from "node:path";
import { after, before, describe, test } from "node:test";
import { chromium, webkit } from "playwright";
import { buildWebApp } from "./load-backend.mjs";
import { makePDF } from "./make-pdf.mjs";
import { card, marks, paint, pen } from "./page-helpers.mjs";

const TYPES = {
  ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".json": "application/json",
  ".wasm": "application/wasm", ".png": "image/png", ".webmanifest": "application/manifest+json"
};
const pdf = (name, ...pages) => ({ name, mimeType: "application/pdf", buffer: makePDF(pages.map((lines) => ({ lines }))) });
const story = pdf("Old story.pdf", ["He saw an ancient refuge near the river."], ["The second page has an oak."], ["The third page has a meadow."]);
const other = pdf("Other.pdf", ["She found an ancient oak."]);

let app;
before(() => { app = buildWebApp(); });
after(() => app.remove());

/// Serves the build under /highlight/; `stop` cuts every connection, as losing the network does.
async function serve() {
  const server = http.createServer((request, response) => {
    const address = decodeURIComponent(request.url.replace(/\?.*$/, ""));
    if (!address.startsWith("/highlight/")) return response.writeHead(404).end();
    const file = address.slice("/highlight/".length) || "index.html";
    try {
      const body = readFileSync(path.join(app.output, path.normalize(file)));
      response.setHeader("content-type", TYPES[path.extname(file)] || "application/octet-stream").end(body);
    } catch (_error) {
      response.writeHead(404).end();
    }
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  return {
    address: `http://127.0.0.1:${server.address().port}/highlight/`,
    stop: () => new Promise((resolve) => { server.close(resolve); server.closeAllConnections(); })
  };
}

for (const [name, engine] of [["WebKit", webkit], ["Chromium", chromium]]) {
  describe(`web app in ${name}`, () => {
    let browser, site, page;
    before(async () => { [browser, site] = await Promise.all([engine.launch(), serve()]); });
    after(async () => { await browser.close(); await site.stop(); });

    async function open({ viewport = { width: 1024, height: 1366 }, address = site.address, prepare } = {}) {
      await page?.context().close();
      const context = await browser.newContext({ viewport, hasTouch: true });
      context.setDefaultTimeout(8000);
      if (prepare) await context.addInitScript(prepare);
      page = await context.newPage();
      page.errors = [];
      page.on("pageerror", (error) => page.errors.push(error.message));
      await page.goto(address);
      await page.locator("#start").waitFor();
    }
    const pick = async (file) => {
      await page.locator("#file-input").setInputFiles(file);
      await page.locator(".textLayer span").first().waitFor();
    };
    const back = () => page.locator("#back").click();
    const rows = (section) => page.locator(`#${section} li`).allInnerTexts();
    const row = (section, text) => page.locator(`#${section} li`, { hasText: text });

    for (const [device, viewport] of [["iPhone", { width: 390, height: 844 }], ["iPad", { width: 1024, height: 1366 }]]) {
      test(`opens a PDF, translates and remembers on ${device}`, async () => {
        await open({ viewport });
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), 0);
        // Nothing to paint yet, so no pen.
        assert.equal(await page.locator(".rail").count(), 0);
        await pick(story);
        await pen(page);
        await paint(page, "#pages", "saw");
        const text = await card(page);
        for (const part of ["gördü", "testere"]) assert.ok(text.includes(part), text);
        await page.locator("[data-action=close-pop]").click();

        await back();
        await page.locator("#words li").waitFor();
        assert.equal(await page.locator(".rail").count(), 0);
        assert.match((await rows("words"))[0], /saw[\s\S]*gördü[\s\S]*Old story/);
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), 0);

        await page.reload();
        await row("documents", "Old story").locator(".open-document").click();
        await page.locator("mark").waitFor();
        assert.deepEqual(await marks(page), ["saw"]);
        assert.deepEqual(page.errors, []);
      });
    }

    test("keeps the words of two PDFs apart, and lists both", async () => {
      await open();
      await pick(story);
      await pen(page);
      await paint(page, "#pages", "refuge");
      await card(page);
      await back();
      await pick(other);
      assert.deepEqual(await marks(page), []);
      await pen(page);
      await paint(page, "#pages", "oak");
      await card(page);
      await back();
      await page.locator("#words li").nth(1).waitFor();
      assert.deepEqual((await rows("documents")).map((text) => text.split("\n")[0]), ["Other", "Old story"]);

      await page.locator("#word-search").fill("sığınak");
      assert.equal((await rows("words")).length, 1);
      assert.match((await rows("words"))[0], /^refuge/);
      await page.locator("#word-search").fill("zzz");
      await page.locator("#no-words", { hasText: "Aramana uyan" }).waitFor();
      await page.locator("#word-search").fill("");

      // A deleted word is gone from its page as well.
      await row("words", "refuge").locator(".delete").click();
      await row("words", "refuge").waitFor({ state: "detached" });
      await row("documents", "Old story").locator(".open-document").click();
      await page.locator(".textLayer span").first().waitFor();
      await page.waitForTimeout(300);
      assert.deepEqual(await marks(page), []);
    });

    test("opens a PDF again at the page it was left at", async () => {
      await open();
      await pick(story);
      await page.locator(".page").nth(2).scrollIntoViewIfNeeded();
      await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
      await page.locator("#page-label", { hasText: "3 / 3" }).waitFor();
      await back();
      await row("documents", "Sayfa 3").locator(".open-document").click();
      await page.locator("#page-label", { hasText: "3 / 3" }).waitFor();
    });

    test("a removed PDF leaves its words in the notebook", async () => {
      await open();
      await pick(story);
      await pen(page);
      await paint(page, "#pages", "ancient");
      await card(page);
      await back();
      await row("documents", "Old story").locator(".delete").click();
      await page.locator("#documents").waitFor({ state: "hidden" });
      assert.match((await rows("words"))[0], /^ancient/);
      // Picked again, it is the same document.
      await pick(story);
      await page.locator("mark").waitFor();
      assert.deepEqual(await marks(page), ["ancient"]);
    });

    test("a file that is no PDF is not kept, and Back leads out", async () => {
      await open();
      await page.locator("#file-input").setInputFiles({ name: "fake.pdf", mimeType: "application/pdf", buffer: Buffer.from("no") });
      await page.locator("#message", { hasText: "PDF olarak açılamadı" }).waitFor();
      await back();
      await page.locator("#open").waitFor();
      assert.equal(await page.locator("#documents").isVisible(), false);
    });

    test("a PDF that cannot be kept can still be read", async () => {
      await open({
        prepare: () => {
          const put = IDBObjectStore.prototype.put;
          IDBObjectStore.prototype.put = function (value, key) {
            if (this.name === "files") throw new DOMException("full", "QuotaExceededError");
            return put.call(this, value, key);
          };
        }
      });
      await pick(story);
      await page.locator("#notice", { hasText: "saklanamadı" }).waitFor();
      await pen(page);
      await paint(page, "#pages", "saw");
      assert.match(await card(page), /testere/);
      await back();
      assert.equal(await page.locator("#documents").isVisible(), false);
    });

    test("shows titles and file names as text", async () => {
      await open();
      await pick({ ...other, name: "<img src=x onerror=alert(1)>.pdf" });
      await back();
      await page.locator("#documents li").waitFor();
      assert.equal(await page.locator("#documents img").count(), 0);
      assert.match((await rows("documents"))[0], /^<img src=x/);
    });

    test("explains the setup, in Safari and from the Home Screen", async () => {
      for (const [width, standalone] of [[320, false], [390, true], [1024, false]]) {
        await open({
          viewport: { width, height: 800 },
          prepare: `Object.defineProperty(navigator, "standalone", { value: ${standalone} })`
        });
        await page.locator("#guide a").first().click();
        await page.locator("#safari").waitFor();
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), 0, `${width} px`);
        // The script cannot be added from the Home Screen app, only its address copied.
        assert.equal(await page.locator("#open-script").isVisible(), !standalone);
        assert.equal(await page.locator("#copy-script").isVisible(), standalone);
        assert.equal(await page.locator("#script-address").innerText(), new URL("highlight.user.js", site.address).href);
        const broken = await page.evaluate(() => [...document.querySelectorAll("a[href^='#']")].filter((a) => !document.querySelector(a.hash)).length);
        assert.equal(broken, 0);
        await page.locator("a", { hasText: "Highlight'a dön" }).first().click();
        await page.locator("#start").waitFor();
      }
      assert.deepEqual(page.errors, []);
    });

    test("has every file that it names", async () => {
      await open();
      const named = await page.evaluate(async () => {
        const manifest = await (await fetch(document.querySelector("link[rel=manifest]").href)).json();
        const kept = JSON.parse(/const FILES = (.*);/.exec(await (await fetch("sw.js")).text())[1]);
        const linked = [...document.querySelectorAll("link[href], script[src]")].map((el) => el.href || el.src);
        return [...linked, ...manifest.icons.map(({ src }) => new URL(src, location).href), ...kept.map((file) => new URL(file, location).href)];
      });
      assert.ok(named.length > 200);
      // One after another: the little server refuses hundreds of connections at once.
      for (const address of new Set(named)) assert.equal((await fetch(address)).status, 200, address);
    });

    test("asks to be put on the Home Screen only in Safari on a phone or tablet", async () => {
      for (const [standalone, maxTouchPoints, visible] of [[false, 5, true], [true, 5, false], [false, 0, false], [undefined, 5, false]]) {
        await open({
          prepare: `Object.defineProperties(navigator, { standalone: { value: ${standalone} }, maxTouchPoints: { value: ${maxTouchPoints} } })`
        });
        assert.equal(await page.locator("#install").isVisible(), visible, `${standalone}, ${maxTouchPoints}`);
      }
    });

    test("works without a network after the first visit", async (t) => {
      const temporary = await serve();
      await open({ address: temporary.address });
      if (!(await page.evaluate(() => "serviceWorker" in navigator))) {
        await temporary.stop();
        return t.skip("this build of the browser has no service workers");
      }
      await page.evaluate(() => navigator.serviceWorker.ready.then(() => {}));
      await temporary.stop();
      await assert.rejects(fetch(temporary.address));
      await page.reload();
      await pick(story);
      await pen(page);
      await paint(page, "#pages", "saw");
      assert.match(await card(page), /testere/);
      await page.goto(new URL("licenses.html", temporary.address).href);
      assert.match(await page.locator("body").innerText(), /Wiktionary/);
    });
  });
}
