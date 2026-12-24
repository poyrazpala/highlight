// The PDF viewer in WebKit (as on iPad and iPhone) and Chromium, with PDFs readers really meet.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import http from "node:http";
import path from "node:path";
import { after, before, describe, test } from "node:test";
import { chromium, webkit } from "playwright";
import { buildExtension, loadBackend } from "./load-backend.mjs";
import { makePDF } from "./make-pdf.mjs";
import { boxOf, card, drag, marks, paint, pen, provideAPI } from "./page-helpers.mjs";

const TYPES = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".wasm": "application/wasm" };
const text = { lines: ["He saw an ancient refuge near the river.", "The scholars never gave up the trans-", "lation of the book. He gave trans-", "parent answers."] };
const PDFS = {
  "/plain.pdf": makePDF([text, { lines: ["The second page has an oak."] }, { lines: ["The third page has a meadow."] }]),
  "/bad%ZZ.pdf": makePDF([text]),
  "/turned.pdf": makePDF([{ ...text, rotate: 90 }]),
  "/large-unit.pdf": makePDF([{ ...text, userUnit: 2 }]),
  "/locked.pdf": makePDF([text], { password: "sesame" }),
  "/scanned.pdf": makePDF([{ scanned: true }]),
  "/long.pdf": makePDF(Array.from({ length: 1500 }, (_, i) => ({ lines: [`Page ${i + 1} describes an ancient refuge.`] }))),
  "/broken.pdf": Buffer.from("<html>Please sign in</html>")
};

let extension, server, origin;
before(async () => {
  extension = buildExtension();
  server = http.createServer(async (request, response) => {
    const address = request.url.replace(/\?.*$/, "");
    if (address === "/slow.pdf") await new Promise((resolve) => setTimeout(resolve, 1500));
    const pdf = address === "/slow.pdf" ? PDFS["/plain.pdf"] : PDFS[address];
    if (pdf) return response.setHeader("content-type", "application/pdf").end(pdf);
    try {
      let body = readFileSync(path.join(extension.output, path.normalize(address)));
      // Served over HTTP here, so the toolbar has to be told that this is the viewer.
      if (address === "/content.js") {
        const own = 'location.protocol.endsWith("-extension:")';
        assert.ok(body.includes(own));
        body = body.toString().replace(own, "true");
      }
      response.setHeader("content-type", TYPES[path.extname(address)] || "application/octet-stream").end(body);
    } catch (_error) {
      response.writeHead(404).end();
    }
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  origin = `http://127.0.0.1:${server.address().port}`;
});
after(() => { server.close(); extension.remove(); });

for (const [name, engine] of [["WebKit", webkit], ["Chromium", chromium]]) {
  describe(`viewer in ${name}`, () => {
    let browser, backend, page;
    before(async () => { browser = await engine.launch(); });
    after(() => browser.close());

    async function open(file, { viewport = { width: 1024, height: 1366 } } = {}) {
      await page?.context().close();
      backend = loadBackend(extension.output);
      const context = await browser.newContext({ viewport, hasTouch: true });
      context.setDefaultTimeout(8000);
      await provideAPI(context, { answer: backend.send, stored: backend.stored });
      page = await context.newPage();
      await page.goto(viewer(file));
    }
    const viewer = (file) => `${origin}/viewer.html${file ? `?file=${encodeURIComponent(origin + file)}` : ""}`;
    const words = () => page.locator(".textLayer span").first().waitFor();
    const message = (pattern) => page.locator("#message", { hasText: pattern }).waitFor();

    test("translates a painted word, and keeps it through zoom and reload", async () => {
      await open("/plain.pdf");
      await words();
      await pen(page);
      await paint(page, "#pages", "ancient");
      assert.match(await card(page), /antik/);
      await page.locator("#zoom-in").click();
      await page.locator("mark").waitFor();
      assert.deepEqual(await marks(page), ["ancient"]);
      await page.reload();
      await page.locator("mark").waitFor();
      assert.deepEqual(await marks(page), ["ancient"]);
      const [mark, word] = [await page.locator("mark").boundingBox(), await boxOf(page, "#pages", "ancient")];
      assert.ok(Math.abs(mark.x - word.left) < 1);
    });

    test("finds a word divided between two lines from either half", async () => {
      for (const half of ["trans", "lation"]) {
        await open("/plain.pdf");
        await words();
        await pen(page);
        await paint(page, "#pages", half);
        assert.match(await card(page), /^translation\n[\s\S]*çeviri/);
        assert.deepEqual(await marks(page), ["trans", "lation"]);
        // Its neighbours are not taken for halves.
        await page.keyboard.press("Escape");
        await paint(page, "#pages", "book");
        assert.match(await card(page), /^book\n/);
      }
      // Two words painted on two lines, with a divided one between them left out.
      await page.keyboard.press("Escape");
      const [first, second] = [await boxOf(page, "#pages", "gave", 1), await boxOf(page, "#pages", "answers")];
      await page.mouse.move(first.left + 1, first.y);
      await page.mouse.down();
      await page.mouse.move(first.right - 1, first.y, { steps: 6 });
      await page.mouse.move(second.left + 1, second.y);
      await page.mouse.move(second.right - 1, second.y, { steps: 6 });
      await page.mouse.up();
      assert.doesNotMatch(await card(page), /gaveanswers/);
    });

    for (const [kind, file] of [["pages stored on their side", "/turned.pdf"], ["pages with a large unit", "/large-unit.pdf"]]) {
      test(`finds the words of ${kind}`, async () => {
        await open(file);
        await words();
        // The words have to lie where they are drawn: compare with the dark pixels of the page.
        await page.waitForFunction(() => {
          const canvas = document.querySelector(".page canvas");
          const box = canvas?.getBoundingClientRect();
          if (!box?.width) return false;
          const range = document.createRange();
          const line = [...document.querySelectorAll(".textLayer span")].find((s) => s.textContent.startsWith("He saw"));
          range.selectNodeContents(line);
          const word = range.getBoundingClientRect();
          const ratio = canvas.width / box.width;
          const { data, width } = canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height);
          let [left, right] = [Infinity, 0];
          for (let y = Math.round((word.top - box.top) * ratio); y < (word.bottom - box.top) * ratio; y++) {
            for (let x = 0; x < width; x++) {
              if (data[(y * width + x) * 4] < 100 && data[(y * width + x) * 4 + 3] > 200) {
                left = Math.min(left, x);
                right = Math.max(right, x);
              }
            }
          }
          return Math.abs(left / ratio - (word.left - box.left)) < 8 && Math.abs(right / ratio - (word.right - box.left)) < 8;
        });
        await pen(page);
        await paint(page, "#pages", "gave up");
        assert.match(await card(page), /vazgeçmek/);
      });
    }

    test("asks for the password of a locked PDF", async () => {
      await open("/locked.pdf");
      await message(/şifre/i);
      await page.locator("#password input").fill("wrong");
      await page.keyboard.press("Enter");
      await message(/yanlış/);
      await page.locator("#password input").fill("sesame");
      await page.keyboard.press("Enter");
      await words();
      assert.equal(await page.locator("#password").isVisible(), false);
      assert.match(await page.locator(".textLayer").first().innerText(), /ancient refuge/);
    });

    test("opens at the page the link names", async () => {
      await open("/plain.pdf#page=3");
      await page.locator("#page-label", { hasText: "3 / 3" }).waitFor();
      await page.locator(".textLayer", { hasText: "meadow" }).waitFor();
      await pen(page);
      await paint(page, "[data-hl-scope=page-3]", "meadow");
      await card(page);
      await page.goto(viewer("/plain.pdf"));
      await page.locator("mark").waitFor();
    });

    test("says that a scanned page has no words", async () => {
      await open("/scanned.pdf");
      await page.locator(".page canvas").waitFor();
      await pen(page);
      await drag(page, { x: 300, y: 700 }, { x: 500, y: 700 });
      assert.match(await page.locator(".toast").innerText(), /Taranmış/);
    });

    test("tells a file that is no PDF from one that cannot be downloaded", async () => {
      await open("/broken.pdf");
      await message(/PDF olarak açılamadı/);
      await open("/missing.pdf");
      await message(/indirilemedi/);
    });

    test("opens addresses with a stray percent sign", async () => {
      await open("/bad%ZZ.pdf");
      await words();
    });

    test("a slow download does not replace the file picked meanwhile", async () => {
      await open("/slow.pdf");
      await page.locator("#file-input").setInputFiles({
        name: "mine.pdf", mimeType: "application/pdf", buffer: makePDF([{ lines: ["My own meadow."] }])
      });
      await page.locator(".textLayer", { hasText: "meadow" }).waitFor();
      await page.waitForTimeout(2200);
      assert.equal(await page.locator("#title").innerText(), "mine");
      assert.match(await page.locator(".textLayer").first().innerText(), /My own meadow/);
    });

    test("opens 1,500 pages and draws only those in sight", async () => {
      const start = Date.now();
      await open("/long.pdf#page=1200");
      await page.locator(".textLayer", { hasText: "Page 1200 " }).waitFor();
      const seconds = (Date.now() - start) / 1000;
      console.log(`# ${name}: 1,500 pages in ${seconds.toFixed(1)} s`);
      assert.ok(await page.locator(".page canvas").count() < 10);
    });
  });
}
