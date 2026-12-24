// The built extension itself, loaded into Chromium: what only the browser's side can break.
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import http from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { after, before, test } from "node:test";
import { chromium } from "playwright";
import { buildExtension } from "./load-backend.mjs";
import { makePDF } from "./make-pdf.mjs";
import { card, marks, paint, pen } from "./page-helpers.mjs";

const pdf = makePDF([{ lines: ["He saw an ancient refuge near the river."] }]);
const article = `<!doctype html><title>Article</title><style>body{font:20px/1.8 serif;margin:60px}</style>
<p id="p1">One evening I saw an ancient saw.</p>
<a id="named" href="/report.pdf">Report</a> <a id="unnamed" href="/report">Same</a>
<a id="tab" href="/report.pdf" target="_blank">New tab</a>`;

let extension, profile, server, origin, context, page;
before(async () => {
  extension = buildExtension();
  profile = mkdtempSync(path.join(tmpdir(), "highlight-profile-"));
  server = http.createServer((request, response) => {
    const isPDF = request.url.startsWith("/report");
    response.setHeader("content-type", isPDF ? "application/pdf" : "text/html").end(isPDF ? pdf : article);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  origin = `http://127.0.0.1:${server.address().port}`;
  context = await chromium.launchPersistentContext(profile, {
    channel: "chromium",
    viewport: { width: 1024, height: 900 },
    args: [`--disable-extensions-except=${extension.output}`, `--load-extension=${extension.output}`]
  });
  context.setDefaultTimeout(8000);
  page = await context.newPage();
});
after(async () => {
  await context.close();
  server.close();
  extension.remove();
  rmSync(profile, { recursive: true, force: true });
});

const words = (tab = page) => tab.locator(".textLayer span").first().waitFor();
const back = () => page.evaluate(() => { history.back(); });

test("translates on a page and marks the word again after a reload", async () => {
  await page.goto(`${origin}/article`);
  await pen(page);
  await paint(page, "#p1", "saw", 1);
  const text = await card(page);
  assert.ok(text.includes("gördü") && text.includes("testere"), text);
  await page.reload();
  await page.locator("mark").waitFor();
  assert.deepEqual(await marks(page), ["saw"]);
});

for (const [kind, link] of [["named .pdf", "#named"], ["without that ending", "#unnamed"]]) {
  test(`a PDF ${kind} opens in the viewer, and Back leaves it`, async () => {
    await page.goto(`${origin}/article`);
    await page.locator(link).click();
    await words();
    await pen(page);
    await paint(page, "#pages", "ancient");
    assert.match(await card(page), /antik/);
    await back();
    await page.waitForURL(`${origin}/article`);
    await page.waitForTimeout(1000);
    assert.equal(page.url(), `${origin}/article`);
    // The same link still works afterwards.
    await page.locator(link).click();
    await words();
  });
}

test("a PDF opened in a tab of its own is shown there", async () => {
  await page.goto(`${origin}/article`);
  const [tab] = await Promise.all([context.waitForEvent("page"), page.locator("#tab").click()]);
  await words(tab);
  await tab.close();
});

test("the original stays within reach", async () => {
  await page.goto(`${origin}/article`);
  await page.locator("#named").click();
  await words();
  await page.locator("#original").click();
  await page.waitForURL(`${origin}/report.pdf#highlight=off`);
  await page.waitForTimeout(800);
  assert.equal(page.url(), `${origin}/report.pdf#highlight=off`);
});

test("the popup looks words up", async () => {
  await page.goto(`${origin}/article`);
  await page.locator("#named").click();
  await words();
  const popup = await context.newPage();
  await popup.goto(page.url().replace(/viewer\.html.*/, "popup.html"));
  await popup.locator("#query-input").fill("saw");
  await popup.keyboard.press("Enter");
  await popup.locator("#result", { hasText: "testere" }).waitFor();
  await popup.close();
});
