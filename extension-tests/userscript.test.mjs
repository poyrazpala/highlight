// The built highlight.user.js on a page with a strict security policy. A small stand-in plays the
// Userscripts app: https://github.com/quoid/userscripts#api
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import http from "node:http";
import path from "node:path";
import { after, before, describe, test } from "node:test";
import vm from "node:vm";
import { chromium, webkit } from "playwright";
import { buildWebApp, loadBackend, root } from "./load-backend.mjs";
import { card, marks, paint, pen } from "./page-helpers.mjs";

const BASE = "https://poyrazpala.github.io/highlight/";
const article = `<!doctype html><html lang="en"><title>Article</title>
<style nonce="x">body{font:20px/1.8 Georgia,serif;margin:60px 90px}</style>
<p id="p1">One evening I saw my grandfather with an ancient saw.</p>
<p id="p2">He carried out every task and never gave up.</p>`;

let app, script, server, origin;
before(async () => {
  app = buildWebApp();
  script = readFileSync(path.join(app.output, "highlight.user.js"), "utf8");
  server = http.createServer((_request, response) => {
    response.setHeader("content-security-policy", "default-src 'none'; style-src 'nonce-x'");
    response.setHeader("content-type", "text/html").end(article);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  origin = `http://127.0.0.1:${server.address().port}`;
});
after(() => { server.close(); app.remove(); });

/// What the site answers to a request of the userscript. As in Userscripts 1.8.6, details that
/// were left out are sent as the word "undefined".
function download(details) {
  const url = String(details.url);
  for (const name of ["user", "password", "overrideMimeType"]) assert.equal(String(details[name]), "", name);
  if (String(details.method) !== "GET") return { status: 405, responseText: "" };
  assert.ok(url.startsWith(BASE), url);
  try {
    return { status: 200, responseText: readFileSync(path.join(app.output, url.slice(BASE.length)), "utf8") };
  } catch (_error) {
    return { status: 404, responseText: "Not found" };
  }
}

test("announces itself to the Userscripts app", () => {
  const [head] = script.split("// ==/UserScript==");
  assert.ok(head.startsWith("// ==UserScript==\n"));
  const version = /@version (\S+)/.exec(head)[1];
  assert.match(version, /^\d+\.\d+\.\d+$/);
  for (const line of ["@inject-into content", "@noframes", "@match https://*/*", `@exclude ${BASE}*`, `@downloadURL ${BASE}highlight.user.js`]) {
    assert.ok(head.includes(`// ${line}\n`), line);
  }
  // Only what is asked for is provided.
  for (const [, used] of script.matchAll(/\bGM\.(\w+)/g)) assert.ok(head.includes(`// @grant GM.${used}\n`), used);
});

describe("dictionary in parts", () => {
  test("holds what the whole dictionary holds", () => {
    const whole = JSON.parse(readFileSync(path.join(app.output, "dictionary.json"), "utf8"));
    const names = /const PARTS = new Set\("([^"]*)"/.exec(script)[1].split(" ");
    const joined = {};
    for (const name of names) Object.assign(joined, JSON.parse(readFileSync(path.join(app.output, `dictionary/${name}.json`), "utf8")));
    assert.deepEqual(joined, whole);
  });

  test("answers as the whole dictionary does, from few parts", async () => {
    const cases = JSON.parse(readFileSync(
      path.join(root, "Packages/HighlightCore/Tests/HighlightCoreTests/Fixtures/lookup-cases.json"), "utf8"
    ));
    // The parts as the script itself finds them: its shim, run with the names it was built with.
    const requests = [];
    const GM = { xmlHttpRequest: async (details) => { requests.push(details.url); return download(details); } };
    const from = script.indexOf("const BASE");
    const source = vm.runInNewContext(
      `(() => {${script.slice(from, script.indexOf("// Dictionary lookups"))}; return globalThis.highlightDictionaryParts; })()`, { GM }
    );
    const [whole, inParts] = [loadBackend(app.output), loadBackend(app.output, { parts: source })];
    for (const { text } of cases.lookups) {
      const [expected, answer] = await Promise.all([whole, inParts].map(({ send }) => send({ action: "lookupOnly", text })));
      assert.equal(JSON.stringify(answer), JSON.stringify(expected), text);
    }
    assert.equal(new Set(requests).size, requests.length, "a part was downloaded twice");

    requests.length = 0;
    const fresh = loadBackend(app.output, { parts: source });
    for (const text of ["constructor", "__proto__", "…", "日本語"]) await fresh.send({ action: "lookupOnly", text });
    await loadBackend(app.output, { parts: source }).send({ action: "lookupOnly", text: "saw" });
    assert.ok(requests.length <= 6, requests.join("\n"));
  });
});

for (const [name, engine] of [["WebKit", webkit], ["Chromium", chromium]]) {
  describe(`userscript in ${name}`, () => {
    let browser, page, stored, online;
    before(async () => { browser = await engine.launch(); });
    after(() => browser.close());

    async function open({ keep = false } = {}) {
      if (!keep) stored = new Map();
      online = true;
      await page?.context().close();
      const context = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true });
      context.setDefaultTimeout(8000);
      await context.exposeFunction("gmStorage", (verb, key, value) => {
        if (verb === "get") return stored.get(key);
        if (verb === "set") stored.set(key, value);
        if (verb === "delete") stored.delete(key);
      });
      await context.exposeFunction("gmDownload", (details) => (online ? download(details) : { status: 0, responseText: "" }));
      page = await context.newPage();
      page.errors = [];
      page.on("pageerror", (error) => page.errors.push(error.message));
      await page.goto(origin);
      page.before = await page.evaluate(() => Object.getOwnPropertyNames(window));
      // As the app does it: the script is the body of a function that is handed GM.
      await page.evaluate(`((GM) => {${script}\n})({
        getValue: (key) => window.gmStorage("get", key),
        setValue: (key, value) => window.gmStorage("set", key, value),
        deleteValue: (key) => window.gmStorage("delete", key),
        xmlHttpRequest: (details) => window.gmDownload(details)
      })`);
    }

    test("translates a painted word and finds it again", async () => {
      await open();
      await pen(page);
      await paint(page, "#p1", "saw");
      const text = await card(page);
      for (const part of ["gördü", "testere"]) assert.ok(text.includes(part), text);
      await page.locator("[data-action=close-pop]").click();
      await paint(page, "#p2", "gave up");
      assert.match(await card(page), /vazgeçmek/);

      await open({ keep: true });
      await page.locator("mark").first().waitFor();
      // An expression is marked word by word.
      assert.deepEqual(await marks(page), ["saw", "gave", "up"]);
      await page.locator("mark").first().click();
      assert.match(await card(page), /testere/);
      await page.locator("[data-action=delete-hl]").click();
      await page.waitForFunction(() => document.querySelectorAll("mark").length === 2);

      await open({ keep: true });
      await page.locator("mark").first().waitFor();
      assert.deepEqual(await marks(page), ["gave", "up"]);
      assert.deepEqual(page.errors, []);
    });

    test("leaves no names of its own in the page", async () => {
      await open();
      await page.locator(".rail").waitFor();
      const added = await page.evaluate((known) => Object.getOwnPropertyNames(window).filter((key) => !known.includes(key)), page.before);
      // content.js's guard against being loaded twice.
      assert.deepEqual(added, ["__highlightFloatingToolbarLoaded"]);
    });

    test("says so when the dictionary cannot be reached, and tries again", async () => {
      await open();
      await pen(page);
      online = false;
      await paint(page, "#p1", "ancient");
      assert.match(await card(page), /Sözlüğe ulaşılamadı/);
      assert.deepEqual([...stored.keys()].filter((key) => key.startsWith("highlights:")), []);
      assert.deepEqual(await marks(page), []);
      online = true;
      await page.locator("[data-action=close-pop]").click();
      await paint(page, "#p1", "ancient");
      assert.match(await card(page), /antik/);
      assert.deepEqual(await marks(page), ["ancient"]);
    });
  });
}
