import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { after, before, describe, test } from "node:test";
import { buildExtension, loadBackend, root } from "./load-backend.mjs";

const cases = JSON.parse(readFileSync(
  path.join(root, "Packages/HighlightCore/Tests/HighlightCoreTests/Fixtures/lookup-cases.json"), "utf8"
));
const plain = (value) => JSON.parse(JSON.stringify(value));
const URL_A = "https://example.com/a";

let extension;
before(() => { extension = buildExtension(); });
after(() => extension.remove());

describe("lookups agree with the Swift side", () => {
  let backend;
  before(() => { backend = loadBackend(extension.output); });

  for (const expected of cases.lookups) {
    test(JSON.stringify(expected.text), async () => {
      const { lookup } = await backend.send({ action: "lookupOnly", text: expected.text });
      if (expected.missing) return assert.equal(lookup, null);
      assert.ok(lookup, "nothing found");
      const headwords = [...new Set(lookup.entries.map((entry) => entry.headword.toLowerCase()))];
      const meanings = lookup.entries.flatMap((entry) => plain(entry.meanings));
      if (expected.headwords) assert.deepEqual(headwords, expected.headwords);
      if (expected.contains) assert.ok(headwords.includes(expected.contains), headwords.join());
      if (expected.excludes) assert.ok(!headwords.includes(expected.excludes), headwords.join());
      for (const meaning of expected.meanings || []) assert.ok(meanings.includes(meaning), meanings.join());
      if ("lemma" in expected) assert.equal(lookup.lemmaUsed, expected.lemma);
      if ("phrase" in expected) assert.equal(lookup.isPhrase, expected.phrase);
      if (expected.summary) {
        const { highlight } = await backend.send({ action: "paintPhrase", text: expected.text, url: URL_A });
        assert.equal(highlight.turkishSummary, expected.summary);
      }
    });
  }
});

describe("stored highlights", () => {
  const paint = (backend, text, url = URL_A) => backend.send({ action: "paintPhrase", text, url, title: "A" });

  test("are listed for their page only, whatever its fragment", async () => {
    const backend = loadBackend(extension.output);
    await paint(backend, "ancient", URL_A + "#top");
    await paint(backend, "refuge", "https://example.com/b");
    const { highlights } = await backend.send({ action: "loadPage", url: URL_A + "#end" });
    assert.deepEqual(plain(highlights.map((h) => h.extractedText)), ["ancient"]);
  });

  test("survive many simultaneous changes", async () => {
    const backend = loadBackend(extension.output);
    await Promise.all(Array.from({ length: 25 }, (_, i) => paint(backend, `word${i}`)));
    const { highlights } = await backend.send({ action: "loadPage", url: URL_A });
    assert.equal(highlights.length, 25);
  });

  test("change colour and are deleted", async () => {
    const backend = loadBackend(extension.output);
    const { highlight } = await paint(backend, "ancient");
    const { id, documentID } = highlight;
    await backend.send({ action: "updateColor", id, documentID, color: "pink" });
    assert.equal((await backend.send({ action: "loadPage", url: URL_A })).highlights[0].color, "pink");
    await backend.send({ action: "deleteHighlight", id, documentID });
    assert.equal(backend.stored.size, 0);
  });

  test("are kept for words the dictionary lacks", async () => {
    const backend = loadBackend(extension.output);
    const answer = await paint(backend, "qwrtzxk");
    assert.equal(answer.ok, true);
    assert.equal(answer.lookup, null);
    assert.equal(answer.highlight.turkishSummary, "");
  });

  test("are not made from nothing", async () => {
    const backend = loadBackend(extension.output);
    assert.equal((await paint(backend, "  ")).ok, false);
    assert.equal((await backend.send({ action: "nonsense" })).ok, false);
  });
});

test("a dictionary that failed to load is tried again", async () => {
  let attempts = 0;
  const backend = loadBackend(extension.output, {
    fetch: async () => {
      if (++attempts === 1) throw new Error("offline");
      return { json: async () => ({ dog: [["noun", "", ["köpek"]]] }) };
    }
  });
  await assert.rejects(backend.send({ action: "lookupOnly", text: "dog" }));
  const { lookup } = await backend.send({ action: "lookupOnly", text: "dog" });
  assert.deepEqual(plain(lookup.entries[0].meanings), ["köpek"]);
});
