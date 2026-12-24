// The toolbar in real browser engines: WebKit (as on iPad and iPhone) and Chromium. The script
// runs in the page with a stand-in for the extension API, answered by the real Chrome backend.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import http from "node:http";
import path from "node:path";
import { after, before, describe, test } from "node:test";
import { chromium, webkit } from "playwright";
import { buildExtension, loadBackend, root } from "./load-backend.mjs";

const script = readFileSync(path.join(root, "App/SafariExtension/Resources/content.js"), "utf8");
const article = `<!doctype html><html lang="en"><title>Article</title>
<style>body{font:20px/1.8 Georgia,serif;margin:60px 90px}div{display:none!important}</style>
<p id="p1">One evening I saw my grandfather with an ancient saw.</p>
<p id="p2">He carried out every task and never gave up. <a id="link" href="#there">Read more</a></p>
<p id="p3">It was a well-known refuge.</p><section style="height:2400px"></section>`;

let extension, server, origin;
before(async () => {
  extension = buildExtension();
  server = http.createServer((request, response) => {
    if (request.url.startsWith("/strict")) {
      response.setHeader("content-security-policy", "default-src 'none'; style-src 'nonce-x'");
    }
    response.setHeader("content-type", request.url.startsWith("/picture") ? "image/svg+xml" : "text/html");
    response.end(request.url.startsWith("/picture") ? `<svg xmlns="http://www.w3.org/2000/svg"/>` : article);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  origin = `http://127.0.0.1:${server.address().port}`;
});
after(() => { server.close(); extension.remove(); });

for (const [name, engine] of [["WebKit", webkit], ["Chromium", chromium]]) {
  describe(name, () => {
    let browser, backend, page, answer;
    before(async () => { browser = await engine.launch(); });
    after(() => browser.close());

    async function open(address = "/article", { viewport = { width: 1024, height: 1366 }, keep = false } = {}) {
      if (!keep) {
        backend = loadBackend(extension.output);
        answer = (message) => backend.send(message);
      }
      await page?.context().close();
      const context = await browser.newContext({ viewport, hasTouch: true });
      page = await context.newPage();
      page.errors = [];
      page.on("pageerror", (error) => page.errors.push(error.message));
      await page.exposeFunction("answerNative", (message) => answer(message));
      await page.exposeFunction("answerStorage", async (verb, value) => {
        if (verb === "get") return backend.stored.has(value) ? { [value]: backend.stored.get(value) } : {};
        if (verb === "set") for (const [key, each] of Object.entries(value)) backend.stored.set(key, each);
        if (verb === "remove") backend.stored.delete(value);
      });
      await page.goto(origin + address);
      await page.evaluate(() => {
        const storage = (verb) => (value) => window.answerStorage(verb, value);
        window.browser = {
          runtime: {
            sendMessage: ({ nativeAction, payload }) => window.answerNative({ action: nativeAction, ...payload }),
            onMessage: { addListener() {} }
          },
          storage: { local: { get: storage("get"), set: storage("set"), remove: storage("remove") } }
        };
      });
      await page.evaluate(script);
    }

    const pen = () => page.locator("[data-action=toggle-paint]").click();
    const card = () => page.locator(".popover").innerText({ timeout: 3000 });
    const marks = () => page.locator("mark").allInnerTexts();

    const boxOf = (selector, word, nth = 0) => page.evaluate(([selector, word, nth]) => {
      const walker = document.createTreeWalker(document.querySelector(selector), NodeFilter.SHOW_TEXT);
      while (walker.nextNode()) {
        for (let i = -1; (i = walker.currentNode.nodeValue.indexOf(word, i + 1)) >= 0;) {
          if (nth-- > 0) continue;
          const range = document.createRange();
          range.setStart(walker.currentNode, i);
          range.setEnd(walker.currentNode, i + word.length);
          const box = range.getBoundingClientRect();
          return { left: box.left, right: box.right, y: (box.top + box.bottom) / 2 };
        }
      }
    }, [selector, word, nth]);

    async function paint(selector, word, nth) {
      const box = await boxOf(selector, word, nth);
      await page.mouse.move(box.left + 1, box.y);
      await page.mouse.down();
      await page.mouse.move(box.right - 1, box.y, { steps: 8 });
      await page.mouse.up();
    }

    test("shows every meaning of a painted word", async () => {
      await open();
      await pen();
      await paint("#p1", "saw");
      const text = await card();
      for (const part of ["fiil", "see", "gördü, anladı", "isim", "testere"]) assert.ok(text.includes(part), text);
      assert.deepEqual(await marks(), ["saw"]);
      assert.deepEqual(page.errors, []);
    });

    test("finds expressions and hyphenated words", async () => {
      await open();
      await pen();
      await paint("#p2", "gave up");
      assert.match(await card(), /give up[\s\S]*vazgeçmek/);
      await paint("#p3", "well-known");
      await page.locator(".pop-title", { hasText: "well-known" }).waitFor();
    });

    test("painting a word again opens it instead of storing it twice", async () => {
      await open();
      await pen();
      await paint("#p1", "ancient");
      await card();
      await page.keyboard.press("Escape");
      await paint("#p1", "ancient");
      await card();
      assert.equal(await page.locator(".badge").innerText(), "1");
      assert.deepEqual(await marks(), ["ancient"]);
    });

    test("words are marked again after a reload, and forgotten once deleted", async () => {
      await open();
      await pen();
      await paint("#p1", "saw", 1);
      await card();
      await page.keyboard.press("Escape");
      await paint("#p1", "ancient");
      await card();
      await open("/article", { keep: true });
      await page.locator("mark").nth(1).waitFor();
      assert.deepEqual(await marks(), ["ancient", "saw"]);
      for (let left = 2; left > 0; left--) {
        await page.locator("mark").first().click();
        await page.locator("[data-action=delete-hl]").click();
        await page.locator("mark").nth(left - 1).waitFor({ state: "detached" });
      }
      assert.deepEqual([...backend.stored.keys()].filter((key) => key !== "toolbar"), []);
      assert.equal(await page.locator("#p1").innerText(), "One evening I saw my grandfather with an ancient saw.");
    });

    test("says so when the dictionary cannot be reached, and stores nothing", async () => {
      await open();
      answer = async () => ({ ok: false });
      await pen();
      await paint("#p1", "ancient");
      const text = await card();
      assert.match(text, /ulaşılamadı/);
      assert.doesNotMatch(text, /kaydedildi/);
      assert.deepEqual(await marks(), []);
    });

    test("a late answer does not replace the card of a newer word", async () => {
      await open();
      const real = answer;
      answer = async (message) => {
        const result = await real(message);
        if (message.text === "ancient") await new Promise((resolve) => setTimeout(resolve, 900));
        return result;
      };
      await pen();
      await paint("#p1", "ancient");
      await paint("#p3", "refuge");
      await card();
      await page.waitForTimeout(1200);
      assert.equal(await page.locator(".pop-title").innerText(), "refuge");
      assert.deepEqual(await marks(), ["ancient", "refuge"]);
    });

    test("says so when there is no text under the stroke", async () => {
      await open();
      await pen();
      await page.mouse.move(200, 900);
      await page.mouse.down();
      await page.mouse.move(420, 900, { steps: 5 });
      await page.mouse.up();
      assert.match(await page.locator(".toast").innerText(), /seçilebilir yazı yok/);
    });

    test("the page works again once the pen is put away", async () => {
      await open();
      await pen();
      await pen();
      await page.locator("#link").click();
      assert.ok(page.url().endsWith("#there"));
    });

    test("Escape and a press on the page close the card", async () => {
      await open();
      await pen();
      await paint("#p1", "ancient");
      await card();
      await page.keyboard.press("Escape");
      assert.equal(await page.locator(".popover").count(), 0);
      await pen();
      await page.locator("mark").click();
      await card();
      await page.mouse.click(300, 1000);
      assert.equal(await page.locator(".popover").count(), 0);
    });

    test("the toolbar can be dragged by its buttons and stays where it was put", async () => {
      await open();
      const button = () => page.locator("[data-action=toggle-paint]");
      const from = await button().boundingBox();
      await page.mouse.move(from.x + 10, from.y + 10);
      await page.mouse.down();
      await page.mouse.move(500, from.y + 160, { steps: 5 });
      await page.mouse.move(60, from.y + 210, { steps: 5 });
      await page.mouse.up();
      await page.waitForTimeout(200);
      const to = await button().boundingBox();
      assert.ok(to.x < 100, `x ${to.x}`);
      assert.ok(Math.abs(to.y - from.y - 200) < 3, `moved ${to.y - from.y}`);
      assert.equal(await button().getAttribute("aria-pressed"), "false");
      await open("/article", { keep: true });
      await page.locator(".rail-wrap.left").waitFor();
      await pen();
      assert.equal(await button().getAttribute("aria-pressed"), "true");
    });

    test("words belong to the address shown when a site changes it without loading a page", async () => {
      await open();
      await pen();
      await paint("#p1", "ancient");
      await card();
      await page.evaluate(() => history.pushState(null, "", "/other"));
      await page.locator(".badge").waitFor({ state: "detached", timeout: 3000 });
      await paint("#p3", "refuge");
      await card();
      const keys = [...backend.stored.keys()].filter((key) => key.startsWith("highlights:"));
      assert.deepEqual(keys, [`highlights:web:${origin}/article`, `highlights:web:${origin}/other`]);
    });

    test("keeps its looks under a strict security policy", async () => {
      await open("/strict");
      await pen();
      const colour = (selector) => page.locator(selector).first().evaluate((el) => getComputedStyle(el).backgroundColor);
      assert.equal(await colour("[data-action=toggle-paint]"), "rgb(255, 214, 64)");
      assert.equal(await colour("[data-color=green]"), "rgb(107, 209, 115)");
      await paint("#p1", "ancient");
      const box = await page.locator(".popover").boundingBox();
      assert.ok(box.x > 12 && box.width === 300, JSON.stringify(box));
      assert.deepEqual(await marks(), ["ancient"]);
    });

    test("fits an iPhone", async () => {
      await open("/article", { viewport: { width: 390, height: 844 } });
      await pen();
      await paint("#p1", "evening");
      const box = await page.locator(".popover").boundingBox();
      assert.ok(box.x >= 0 && box.x + box.width <= 390 && box.y + box.height <= 844, JSON.stringify(box));
      const rail = await page.locator(".rail").boundingBox();
      assert.ok(rail.x + rail.width <= 390 && rail.y >= 0);
    });

    test("stays away from pictures", async () => {
      await open("/picture.svg");
      assert.equal(await page.locator("highlight-toolbar").count(), 0);
    });
  });
}
