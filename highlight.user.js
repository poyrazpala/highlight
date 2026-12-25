// ==UserScript==
// @name Highlight
// @description Web sayfalarında kalemle boyadığın İngilizce kelimenin Türkçesini gösterir.
// @version 1.3.1
// @match http://*/*
// @match https://*/*
// @exclude https://poyrazpala.github.io/highlight/*
// @run-at document-end
// @inject-into content
// @noframes
// @grant GM.getValue
// @grant GM.setValue
// @grant GM.deleteValue
// @grant GM.xmlHttpRequest
// @updateURL https://poyrazpala.github.io/highlight/highlight.user.js
// @downloadURL https://poyrazpala.github.io/highlight/highlight.user.js
// ==/UserScript==
(() => {
const BASE = "https://poyrazpala.github.io/highlight/";
const PARTS = new Set("153-73 15f-131 15f-61 1e6d-16b 2be-69 30-2d 30-77 31-2d 31-2f 31-30 31-31 31-32 31-33 31-35 31-38 31-64 31-6c 31-73 32-2d 32-31 32-32 32-33 32-34 32-38 32-63 32-64 32-66 32-6d 32-6e 32-72 33-2d 33-32 33-33 33-64 33-72 33-73 33-74 33-78 34-32 34-33 34-35 34-36 34-37 34-38 34-39 34-67 34-72 34-74 34-75 35-30 35-31 35-32 35-33 35-34 35-35 35-36 35-37 35-38 35-39 35-74 36-30 36-31 36-32 36-33 36-34 36-35 36-36 36-37 36-38 36-39 36-69 36-74 37-2d 37-30 37-31 37-32 37-33 37-34 37-35 37-36 37-37 37-38 37-39 37-74 38-2d 38-30 38-31 38-32 38-33 38-34 38-35 38-36 38-37 38-38 38-39 38-74 38-76 39-2f 39-30 39-31 39-32 39-33 39-34 39-35 39-36 39-37 39-38 39-39 39-74 61 61-11f 61-20 61-27 61-2a 61-2d 61-2e 61-31 61-61 61-62 61-63 61-64 61-65 61-66 61-67 61-68 61-69 61-6a 61-6b 61-6c 61-6d 61-6e 61-6f 61-70 61-71 61-72 61-73 61-74 61-75 61-76 61-77 61-78 61-79 61-7a 62-103 62-21 62-27 62-2a 62-2d 62-2e 62-2f 62-61 62-62 62-63 62-64 62-65 62-66 62-67 62-68 62-69 62-6b 62-6c 62-6e 62-6f 62-70 62-72 62-73 62-74 62-75 62-77 62-79 62-7a 62-e1 62-e9 62-ea 63-20 63-21 63-27 63-2a 63-2d 63-2e 63-2f 63-30 63-33 63-61 63-62 63-63 63-64 63-65 63-67 63-68 63-69 63-6b 63-6c 63-6d 63-6e 63-6f 63-70 63-72 63-73 63-74 63-75 63-76 63-77 63-79 63-7a 63-f4 64-20 64-27 64-2a 64-2e 64-2f 64-30 64-61 64-62 64-65 64-66 64-68 64-69 64-6a 64-6c 64-6d 64-6e 64-6f 64-70 64-72 64-73 64-75 64-76 64-77 64-79 64-7a 64-e9 64-fc 65 65-27 65-2d 65-2e 65-2f 65-32 65-61 65-62 65-63 65-64 65-65 65-66 65-67 65-68 65-69 65-6a 65-6b 65-6c 65-6d 65-6e 65-6f 65-70 65-71 65-72 65-73 65-74 65-75 65-76 65-77 65-78 65-79 65-7a 66-20 66-26 66-27 66-2a 66-2d 66-2e 66-32 66-40 66-61 66-63 66-64 66-65 66-66 66-67 66-69 66-6a 66-6b 66-6c 66-6d 66-6e 66-6f 66-70 66-71 66-72 66-73 66-74 66-75 66-76 66-77 66-78 66-79 66-e9 66-fc 67-20 67-27 67-2d 67-2e 67-31 67-40 67-61 67-62 67-63 67-64 67-65 67-66 67-68 67-69 67-6a 67-6c 67-6d 67-6e 67-6f 67-72 67-74 67-75 67-76 67-77 67-79 67-f6 67-fc 68-21 68-27 68-2d 68-2e 68-2f 68-32 68-38 68-61 68-62 68-64 68-65 68-67 68-69 68-6b 68-6d 68-6e 68-6f 68-70 68-72 68-73 68-74 68-75 68-76 68-77 68-78 68-79 68-7a 68-e1 68-e6 69 69-11f 69-20 69-27 69-2d 69-2e 69-307 69-31 69-61 69-62 69-63 69-64 69-65 69-66 69-67 69-68 69-69 69-6a 69-6b 69-6c 69-6d 69-6e 69-6f 69-70 69-71 69-72 69-73 69-74 69-75 69-76 69-78 69-7a 6a-27 6a-2a 6a-61 6a-63 6a-65 6a-68 6a-69 6a-6b 6a-6e 6a-6f 6a-70 6a-73 6a-74 6a-75 6a-77 6b-131 6b-21 6b-27 6b-2a 6b-30 6b-31 6b-61 6b-62 6b-63 6b-64 6b-65 6b-67 6b-68 6b-69 6b-6c 6b-6e 6b-6f 6b-72 6b-73 6b-74 6b-75 6b-76 6b-77 6b-79 6b-f6 6b-fc 6c-27 6c-2e 6c-2f 6c-31 6c-38 6c-61 6c-63 6c-64 6c-65 6c-67 6c-68 6c-69 6c-6a 6c-6b 6c-6c 6c-6e 6c-6f 6c-72 6c-73 6c-74 6c-75 6c-76 6c-79 6d-27 6d-2a 6d-2d 6d-2e 6d-2f 6d-61 6d-62 6d-63 6d-64 6d-65 6d-66 6d-67 6d-69 6d-6b 6d-6c 6d-6d 6d-6e 6d-6f 6d-70 6d-72 6d-73 6d-74 6d-75 6d-76 6d-77 6d-78 6d-79 6d-e2 6d-f6 6e-27 6e-2a 6e-2d 6e-2e 6e-2f 6e-30 6e-61 6e-62 6e-64 6e-65 6e-67 6e-69 6e-6f 6e-72 6e-73 6e-74 6e-75 6e-76 6e-78 6e-79 6e-e9 6f 6f-27 6f-2d 6f-2e 6f-2f 6f-61 6f-62 6f-63 6f-64 6f-65 6f-66 6f-67 6f-68 6f-69 6f-6a 6f-6b 6f-6c 6f-6d 6f-6e 6f-6f 6f-70 6f-72 6f-73 6f-74 6f-75 6f-76 6f-77 6f-78 6f-79 6f-7a 70-27 70-2a 70-2e 70-31 70-61 70-62 70-63 70-64 70-65 70-66 70-68 70-69 70-6b 70-6c 70-6d 70-6e 70-6f 70-70 70-72 70-73 70-74 70-75 70-76 70-77 70-79 70-e2 70-e9 71-27 71-2a 71-61 71-62 71-65 71-68 71-69 71-6c 71-6f 71-72 71-74 71-75 71-77 71-79 72-103 72-26 72-27 72-2a 72-2e 72-61 72-62 72-63 72-64 72-65 72-66 72-67 72-68 72-69 72-6b 72-6c 72-6d 72-6e 72-6f 72-70 72-71 72-73 72-74 72-75 72-77 72-78 72-79 72-e2 72-e9 72-f6 72-fc 73-20 73-27 73-2a 73-2d 73-2e 73-2f 73-32 73-33 73-61 73-62 73-63 73-64 73-65 73-66 73-67 73-68 73-69 73-6b 73-6c 73-6d 73-6e 73-6f 73-70 73-71 73-72 73-73 73-74 73-75 73-76 73-77 73-78 73-79 73-7a 73-e3 73-e8 73-e9 74-20 74-27 74-2a 74-2d 74-2e 74-2f 74-33 74-39 74-61 74-62 74-63 74-65 74-66 74-67 74-68 74-69 74-6a 74-6b 74-6c 74-6d 74-6e 74-6f 74-70 74-72 74-73 74-74 74-75 74-76 74-77 74-78 74-79 74-7a 74-e2 74-ea 74-fc 75 75-15f 75-27 75-2d 75-61 75-62 75-63 75-64 75-65 75-66 75-67 75-68 75-69 75-6b 75-6c 75-6d 75-6e 75-70 75-72 75-73 75-74 75-76 75-78 75-79 75-7a 76 76-61 76-64 76-65 76-69 76-6c 76-6d 76-6e 76-6f 76-70 76-72 76-73 76-74 76-75 76-79 76-e4 76-f5 76-f6 77-20 77-2a 77-2d 77-2f 77-33 77-61 77-63 77-64 77-65 77-67 77-68 77-69 77-6b 77-6c 77-6d 77-6e 77-6f 77-70 77-72 77-73 77-74 77-75 77-79 78 78-20 78-27 78-2d 78-61 78-62 78-65 78-66 78-67 78-68 78-69 78-6c 78-6d 78-6e 78-6f 78-71 78-72 78-74 78-76 78-77 78-78 78-79 79-27 79-2d 79-61 79-63 79-64 79-65 79-67 79-69 79-6c 79-6e 79-6f 79-70 79-72 79-73 79-74 79-75 79-79 79-f6 7a-20 7a-2d 7a-61 7a-64 7a-65 7a-68 7a-69 7a-6f 7a-75 7a-77 7a-79 e0-20 e7-61 e7-6f e9-63 e9-6c e9-74 ee-6c f6-70 f6-7a fc-72".split(" "));
// The part of the extension API that the toolbar and the dictionary use, on top of what the
// Userscripts app offers. The build puts this, backend.js and content.js into one function, so
// that these names stay out of the page and hide the app's own `browser`.
const chrome = {
  runtime: {
    sendMessage: async ({ nativeAction, payload }) =>
      nativeAction && globalThis.highlightBackend({ action: nativeAction, ...payload }),
    onMessage: { addListener() {} }
  },
  storage: {
    local: {
      async get(key) {
        const value = await GM.getValue(key);
        return value === undefined || value === null ? {} : { [key]: value };
      },
      async set(items) {
        for (const [key, value] of Object.entries(items)) await GM.setValue(key, value);
      },
      remove: (key) => GM.deleteValue(key)
    }
  }
};
const browser = chrome;

const globalThis = {
  highlightDictionaryParts: {
    /// The part that would hold `key`, or "" when the dictionary has nothing that begins so.
    nameFor(key) {
      const name = Array.from(key).slice(0, 2).map((c) => c.codePointAt(0).toString(16)).join("-");
      return PARTS.has(name) ? name : "";
    },
    async load(name) {
      // Userscripts 1.8.6 sends what is left out as the word "undefined", even the method.
      const { status, responseText } = await GM.xmlHttpRequest({
        method: "GET", url: `${BASE}dictionary/${name}.json`, user: "", password: "", overrideMimeType: "", timeout: 15000
      });
      if (status !== 200) throw new Error(`Dictionary part ${name}: HTTP ${status}`);
      return JSON.parse(responseText);
    }
  }
};

// Dictionary lookups and highlight storage for Chrome. Mirrors SafariWebExtensionHandler and
// HighlightCore's Lemmatizer/DictionaryService, which do this in Swift for Safari; both sides run
// the cases in Packages/HighlightCore/Tests/HighlightCoreTests/Fixtures/lookup-cases.json.
(() => {
  // A longer list would make a card nobody reads.
  const MAX_LISTED_WORDS = 8;
  const MAX_PHRASE_LENGTH = 5;

  let dictionary = null;
  function loadDictionary() {
    dictionary ??= fetch(chrome.runtime.getURL("dictionary.json"))
      .then((resp) => resp.json())
      .then((json) => new Map(Object.entries(json)))
      .catch((error) => {
        dictionary = null;
        throw error;
      });
    return dictionary;
  }

  /// Runs `search` on the dictionary. The userscript (UserScript/) cannot carry the whole of it
  /// into every web page and supplies it in parts: the search is then repeated with the parts
  /// it turned out to need, until it gets by with those at hand.
  const parts = new Map();
  async function withDictionary(search) {
    const source = globalThis.highlightDictionaryParts;
    if (!source) return search(await loadDictionary());
    for (;;) {
      const missing = new Set();
      const result = search({
        get(key) {
          const name = source.nameFor(key);
          if (name && !parts.has(name)) missing.add(name);
          return parts.get(name)?.get(key);
        }
      });
      if (missing.size === 0) return result;
      await Promise.all([...missing].map(async (name) => {
        parts.set(name, new Map(Object.entries(await source.load(name))));
      }));
    }
  }

  /// The key text is looked up by: one case, one kind of apostrophe, hyphen and space, no
  /// punctuation around it. `lineBreakHyphen` replaces a hyphen at the end of a line.
  function normalize(raw, lineBreakHyphen = "") {
    return raw
      // Footnote marks, which NFKC would turn into ordinary digits.
      .replace(/[\u00B9\u00B2\u00B3\u2070-\u2079]+/g, "")
      // Soft hyphens and zero-width characters.
      .replace(/[\u00AD\u200B-\u200D\u2060\uFEFF]+/g, "")
      // Ligatures: "ﬁ" -> "fi".
      .normalize("NFKC")
      .replace(/[\u2018\u2019\u02BC\u0060\u00B4]/g, "'")
      .replace(/[\u2010-\u2013]/g, "-")
      .replace(/[\u2014\u2015]/g, " ")
      .replace(/-[^\S\n]*\n\s*/g, lineBreakHyphen)
      .replace(/\s+/g, " ")
      .replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, "")
      .toLowerCase();
  }

  /// Words `word` may be a regular inflection of, most likely first: "studies" -> study, studie.
  /// Irregular forms ("saw", "children") have rows of their own in the dictionary.
  function regularBases(word) {
    const cut = (suffix) =>
      word.endsWith(suffix) && word.length > suffix.length + 1 ? word.slice(0, -suffix.length) : null;
    // "stopped" -> "stop", "running" -> "run"
    const withE = (stem) =>
      [stem, stem + "e", ...(/([b-df-hj-np-tv-z])\1$/.test(stem) ? [stem.slice(0, -1)] : [])];
    let stem;
    if ((stem = cut("'s"))) return [stem];
    if ((stem = cut("ies"))) return [stem + "y", stem + "ie"];
    if ((stem = cut("ied"))) return [stem + "y", stem + "ie"];
    if ((stem = cut("es"))) return [stem + "e", stem];
    if (!word.endsWith("ss") && (stem = cut("s"))) return [stem];
    if ((stem = cut("ing"))) return withE(stem);
    if ((stem = cut("ed"))) return withE(stem);
    if ((stem = cut("iest"))) return [stem + "y"];
    if ((stem = cut("ier"))) return [stem + "y"];
    if ((stem = cut("est"))) return withE(stem);
    if ((stem = cut("er"))) return withE(stem);
    if ((stem = cut("ily"))) return [stem + "y"];
    if ((stem = cut("ly"))) return [stem, stem + "le"];
    return [];
  }

  function find(dict, keys) {
    for (const key of keys) {
      const rows = dict.get(key);
      if (rows) {
        return rows.map(([pos, ipa, meanings, headword]) =>
          ({ headword: headword || key, normalized: key, pos, ipa, meanings }));
      }
    }
    return null;
  }

  /// "gave" -> "give" by the dictionary's own rows, "carried" -> "carry" by rule.
  function basesOf(dict, word) {
    const headwords = (find(dict, [word]) || []).map((entry) => normalize(entry.headword));
    return [...new Set([...headwords, ...regularBases(word)])].filter((base) => base !== word);
  }

  /// The entries of one word or expression, as it stands or with its inflection undone.
  function entriesFor(dict, words) {
    if (words.length === 0) return null;
    const text = words.join(" ");
    const exact = find(dict, [text]);
    if (exact) return exact;
    if (words.length === 1) {
      // "co-operate" is listed as "cooperate", "problem-solving" as "problem solving".
      const spellings = text.includes("-") ? [text.replaceAll("-", ""), text.replaceAll("-", " ")] : [];
      // "naïve" is listed as "naive".
      const unaccented = text.normalize("NFD").replace(/\p{Mn}/gu, "");
      if (unaccented !== text) spellings.push(unaccented);
      return find(dict, [...spellings, ...regularBases(text)]);
    }
    const front = words.slice(0, -1).join(" ");
    const rest = words.slice(1).join(" ");
    return find(dict, [words.join("-")]) ||
      find(dict, basesOf(dict, words[0]).map((base) => `${base} ${rest}`)) ||
      find(dict, basesOf(dict, words[words.length - 1]).map((base) => `${front} ${base}`));
  }

  /// The entries of each word, taking known expressions ("give up") together.
  function listWords(dict, words) {
    const listed = [];
    const seen = new Set();
    const add = (entries) => {
      if (seen.has(entries[0].normalized)) return;
      seen.add(entries[0].normalized);
      listed.push(entries);
    };

    let index = 0;
    while (index < words.length && listed.length < MAX_LISTED_WORDS) {
      let length = Math.min(MAX_PHRASE_LENGTH, words.length - index);
      for (; length > 0; length--) {
        const entries = entriesFor(dict, words.slice(index, index + length));
        if (entries) {
          add(entries);
          break;
        }
      }
      if (length === 0) {
        // "AI-generated", "and/or", "hypothesis[12]": look at the parts.
        for (const part of words[index].split(/[^\p{L}']+/u)) {
          const entries = part.length > 1 && entriesFor(dict, [part]);
          if (entries) add(entries);
        }
      }
      index += Math.max(length, 1);
    }
    const withoutArticles = listed.filter(([entry]) => !["a", "an", "the"].includes(entry.normalized));
    return (withoutArticles.length ? withoutArticles : listed).slice(0, MAX_LISTED_WORDS);
  }

  function lookup(rawText) {
    return withDictionary((dict) => search(dict, rawText));
  }

  function search(dict, rawText) {
    const joined = normalize(rawText);
    const hyphenated = normalize(rawText, "-");

    const result = (text, listed, isPhrase) => {
      const single = listed.length === 1;
      const entries = single ? listed[0] : listed.flatMap((each) => each.slice(0, 2));
      const isHeadword = entries.some((entry) => normalize(entry.headword) === text);
      return {
        query: rawText,
        matchedTerm: single ? entries[0].normalized : text,
        lemmaUsed: single && !isHeadword ? normalize(entries[0].headword) : "",
        isPhrase,
        entries
      };
    };

    // One word or one expression: "went", "carried out".
    for (const text of new Set([joined, hyphenated])) {
      const words = text.split(" ").filter(Boolean);
      const entries = entriesFor(dict, words);
      if (entries) return result(text, [entries], words.length > 1);
    }
    // Anything else is listed word by word.
    const listed = listWords(dict, hyphenated.split(" ").filter(Boolean));
    return listed.length ? result(hyphenated, listed, false) : null;
  }

  /// Short Turkish label stored with a highlight: "gördü, anladı; testere".
  function turkishSummary(found) {
    if (!found) return "";
    const [first, ...others] = found.entries;
    if (new Set(found.entries.map((entry) => entry.normalized)).size > 1) {
      // Several words: the first translation of each.
      const seen = new Set();
      return found.entries
        .filter((entry) => !seen.has(entry.normalized) && seen.add(entry.normalized))
        .map((entry) => entry.meanings[0])
        .join("; ");
    }
    const parts = [first.meanings.slice(0, 2).join(", ")];
    for (const { meanings: [meaning] } of others) {
      if (parts.length < 3 && !parts.includes(meaning) && !first.meanings.includes(meaning)) parts.push(meaning);
    }
    return parts.join("; ");
  }

  function documentIDFor(address) {
    return "web:" + address.trim().replace(/#.*$/, "");
  }

  async function read(documentID) {
    const key = "highlights:" + documentID;
    return (await chrome.storage.local.get(key))[key] || [];
  }

  // One change at a time: each rewrites a document's whole list.
  let queue = Promise.resolve();
  function change(documentID, body) {
    const run = queue.then(async () => {
      const list = body(await read(documentID));
      const key = "highlights:" + documentID;
      if (list.length) await chrome.storage.local.set({ [key]: list });
      else await chrome.storage.local.remove(key);
    });
    queue = run.catch(() => {});
    return run;
  }

  globalThis.highlightBackend = async (message) => {
    switch (message.action) {
      case "loadPage": {
        const documentID = documentIDFor(message.url || "");
        return { ok: true, documentID, highlights: await read(documentID) };
      }
      case "paintPhrase": {
        const text = (message.text || "").trim();
        if (!text) return { ok: false, error: "Empty text" };
        const found = await lookup(text);
        const highlight = {
          id: crypto.randomUUID().toUpperCase(),
          documentID: documentIDFor(message.url || ""),
          extractedText: text,
          lookupTerm: found ? found.matchedTerm : "",
          turkishSummary: turkishSummary(found),
          color: message.color || "yellow",
          sourceTitle: message.title || message.url || "",
          sourceURL: message.url || "",
          createdAt: Date.now()
        };
        await change(highlight.documentID, (list) => [...list, highlight]);
        return { ok: true, highlight, lookup: found };
      }
      case "lookupOnly":
        return { ok: true, lookup: await lookup(message.text || "") };
      case "updateColor":
        await change(message.documentID, (list) =>
          list.map((h) => (h.id === message.id ? { ...h, color: message.color } : h)));
        return { ok: true };
      case "deleteHighlight":
        await change(message.documentID, (list) => list.filter((h) => h.id !== message.id));
        return { ok: true };
      default:
        return { ok: false, error: `Unknown action: ${message.action}` };
    }
  };
})();

(() => {
  if (window.__highlightFloatingToolbarLoaded) return;
  window.__highlightFloatingToolbarLoaded = true;

  const api = typeof browser !== "undefined" ? browser : chrome;

  // Chrome does run content scripts beside its PDF viewer, but the text is out of reach there.
  if (document.contentType === "application/pdf") {
    if (location.hash !== "#highlight=off") api.runtime.sendMessage({ openPDF: location.href });
    return;
  }

  // Pictures, SVG and XML files have no text to paint, or no place for a toolbar.
  if (!(document.documentElement instanceof HTMLElement) || /^(image|video|audio)\//.test(document.contentType)) return;

  // The bundled PDF viewer loads this same script as an extension page. It announces the
  // open document (and every page it renders) through window events.
  // So does the web app (WebApp/), whose start screen has nothing to paint.
  const isWebApp = document.documentElement.hasAttribute("data-highlight-app");
  const isViewer = location.protocol.endsWith("-extension:") || isWebApp;

  const COLORS = {
    yellow: { hex: "#FFD640", rgba: "rgba(255, 214, 64, 0.38)", label: "Sarı" },
    green:  { hex: "#6BD173", rgba: "rgba(107, 209, 115, 0.38)", label: "Yeşil" },
    blue:   { hex: "#5CA3FF", rgba: "rgba(92, 163, 255, 0.38)", label: "Mavi" },
    pink:   { hex: "#FF73AD", rgba: "rgba(255, 115, 173, 0.38)", label: "Pembe" }
  };

  const state = {
    visible: !isWebApp,
    collapsed: false,
    painting: false,
    dockRight: true,
    offsetY: 0,
    activeColor: "yellow",
    documentID: "",
    pageURL: isViewer ? "" : location.href,
    pageTitle: isViewer ? "" : null,
    highlights: [],
    anchors: {},
    selected: null,
    selectedLookup: null,
    /// Why the painted text has no translation, when that is not the dictionary's fault.
    problem: "",
    anchorRect: null,
    drawerOpen: false
  };

  // Adopted sheets work where the page's security policy forbids style elements and attributes.
  function sheet(css) {
    const styles = new CSSStyleSheet();
    styles.replaceSync(css);
    return styles;
  }

  document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet(`
    mark[data-hl-id] {
      border-radius: 3px;
      margin: 0 !important;
      padding: 0 !important;
      color: inherit !important;
      cursor: pointer;
      box-decoration-break: clone;
      -webkit-box-decoration-break: clone;
    }
    @media print { highlight-toolbar { display: none !important; } }
  `)];

  // Host & Shadow DOM. Important inline styles win over anything the page says about its elements.
  const host = document.createElement("highlight-toolbar");
  for (const [property, value] of Object.entries({
    display: "block", position: "fixed", inset: "0", margin: "0", padding: "0", border: "0",
    "z-index": "2147483646", "pointer-events": "none", opacity: "1", visibility: "visible",
    transform: "none", filter: "none"
  })) host.style.setProperty(property, value, "important");
  // Read aloud, and hyphenated, as Turkish on an English page.
  host.lang = "tr";
  document.documentElement.appendChild(host);
  const shadow = host.attachShadow({ mode: "open" });

  shadow.adoptedStyleSheets = [sheet(`
      :host { all: initial; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; }
      * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
      canvas#paint-layer {
        position: fixed;
        inset: 0;
        width: 100%;
        height: 100%;
        pointer-events: none;
        touch-action: auto;
      }
      canvas#paint-layer.active {
        pointer-events: auto;
        touch-action: none;
        cursor: crosshair;
      }
      .rail-wrap {
        position: fixed;
        top: 50%;
        transform: translateY(-50%);
        pointer-events: auto;
        /* Dragged by hand; a touch must not scroll the page instead. */
        touch-action: none;
        z-index: 10;
        user-select: none;
        -webkit-user-select: none;
      }
      .rail-wrap.right { right: 10px; }
      .rail-wrap.left { left: 10px; }
      .rail-wrap.collapsed.right { right: 0; }
      .rail-wrap.collapsed.left { left: 0; }

      .rail {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 9px;
        padding: 10px 7px;
        border-radius: 999px;
        background: rgba(250, 250, 252, 0.86);
        backdrop-filter: blur(22px) saturate(180%);
        -webkit-backdrop-filter: blur(22px) saturate(180%);
        border: 1px solid rgba(0,0,0,0.1);
        box-shadow: 0 10px 28px rgba(0,0,0,0.18);
        color: #1d1d1f;
      }
      @media (prefers-color-scheme: dark) {
        .rail, .popover, .drawer, .tab-pill {
          background: rgba(34, 34, 38, 0.88) !important;
          color: #f5f5f7 !important;
          border-color: rgba(255,255,255,0.14) !important;
        }
        .muted { color: #a1a1a6 !important; }
        .sense-head b { color: #f5f5f7 !important; }
        .divider { background: rgba(255,255,255,0.15) !important; }
        .icon-btn { background: rgba(255,255,255,0.1) !important; color: #f5f5f7 !important; }
      }
      .paint-btn {
        width: 42px;
        height: 42px;
        border-radius: 13px;
        border: none;
        background: rgba(120,120,128,0.16);
        color: inherit;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 2px;
        font-size: 9px;
        font-weight: 700;
        cursor: pointer;
      }
      .paint-btn.on {
        color: #1c1c1e !important;
      }
      .divider {
        width: 24px;
        height: 1px;
        background: rgba(0,0,0,0.12);
      }
      .dot {
        width: 24px;
        height: 24px;
        border-radius: 50%;
        border: 2px solid transparent;
        cursor: pointer;
        padding: 0;
        transition: transform 0.14s ease;
      }
      .dot.selected {
        border-color: currentColor;
        transform: scale(1.1);
      }
      .icon-btn {
        position: relative;
        width: 36px;
        height: 36px;
        border-radius: 50%;
        border: none;
        background: rgba(120,120,128,0.16);
        color: inherit;
        display: flex;
        align-items: center;
        justify-content: center;
        cursor: pointer;
        font-size: 15px;
      }
      .badge {
        position: absolute;
        top: -3px;
        right: -4px;
        min-width: 16px;
        height: 16px;
        padding: 0 4px;
        border-radius: 999px;
        background: #007AFF;
        color: #fff;
        font-size: 9px;
        font-weight: 700;
        display: flex;
        align-items: center;
        justify-content: center;
      }
      .collapse-btn {
        border: none;
        background: transparent;
        color: inherit;
        opacity: 0.6;
        font-size: 14px;
        cursor: pointer;
        padding: 2px 6px;
      }
      .tab-pill {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 6px;
        padding: 12px 8px;
        background: rgba(250, 250, 252, 0.9);
        backdrop-filter: blur(18px);
        -webkit-backdrop-filter: blur(18px);
        border: 1px solid rgba(0,0,0,0.12);
        box-shadow: 0 4px 14px rgba(0,0,0,0.16);
        cursor: pointer;
      }
      .rail-wrap.right .tab-pill { border-radius: 14px 0 0 14px; border-right: none; }
      .rail-wrap.left .tab-pill { border-radius: 0 14px 14px 0; border-left: none; }

      .popover {
        position: fixed;
        width: 300px;
        max-width: calc(100vw - 24px);
        padding: 14px;
        border-radius: 18px;
        background: rgba(252, 252, 254, 0.94);
        backdrop-filter: blur(24px) saturate(180%);
        -webkit-backdrop-filter: blur(24px) saturate(180%);
        border: 1px solid rgba(0,0,0,0.1);
        box-shadow: 0 14px 36px rgba(0,0,0,0.22);
        color: #1d1d1f;
        pointer-events: auto;
        z-index: 20;
      }
      @media (max-width: 600px) {
        .popover {
          left: 12px !important;
          right: 12px !important;
          bottom: 16px !important;
          top: auto !important;
          width: auto !important;
        }
      }
      .pop-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 8px; }
      .pop-title { font-size: 16px; font-weight: 700; line-height: 1.25; }
      .pop-sub { font-size: 10px; font-weight: 600; letter-spacing: 0.4px; margin-top: 2px; }
      .muted { color: #6e6e73; }
      .close-x {
        border: none; background: rgba(120,120,128,0.18); color: inherit;
        width: 24px; height: 24px; border-radius: 50%; cursor: pointer; font-weight: 700;
      }
      .meanings {
        margin-top: 8px;
        padding-top: 8px;
        border-top: 1px solid rgba(120,120,128,0.2);
        max-height: 170px;
        overflow-y: auto;
        font-size: 13px;
        line-height: 1.45;
      }
      .sense + .sense { margin-top: 8px; }
      .sense-head { font-size: 12px; }
      .sense-head b { color: #1d1d1f; }
      .ipa { margin-left: 4px; }
      .foot {
        margin-top: 10px;
        padding-top: 9px;
        border-top: 1px solid rgba(120,120,128,0.2);
        display: flex;
        align-items: center;
        justify-content: space-between;
      }
      .foot-dots { display: flex; gap: 8px; }
      .trash-btn {
        border: none; background: rgba(255,59,48,0.14); color: #ff3b30;
        padding: 5px 10px; border-radius: 8px; font-size: 12px; font-weight: 600; cursor: pointer;
      }
      .drawer {
        position: fixed;
        top: 50%;
        transform: translateY(-50%);
        width: 300px;
        max-width: calc(100vw - 82px);
        max-height: 70vh;
        display: flex;
        flex-direction: column;
        padding: 14px;
        border-radius: 18px;
        background: rgba(252, 252, 254, 0.94);
        backdrop-filter: blur(24px);
        -webkit-backdrop-filter: blur(24px);
        border: 1px solid rgba(0,0,0,0.1);
        box-shadow: 0 14px 36px rgba(0,0,0,0.22);
        pointer-events: auto;
        z-index: 19;
      }
      .drawer.right { right: 68px; }
      .drawer.left { left: 68px; }
      .drawer-list { overflow-y: auto; margin-top: 8px; display: flex; flex-direction: column; gap: 8px; }
      .vocab-item {
        display: flex; gap: 8px; align-items: flex-start; padding: 7px;
        border-radius: 10px; background: rgba(120,120,128,0.1); cursor: pointer;
      }
      .vocab-bar { width: 4px; align-self: stretch; border-radius: 4px; flex-shrink: 0; }
      .vocab-word { font-size: 13px; font-weight: 600; }
      .vocab-tr { font-size: 12px; margin-top: 2px; }
      [data-hue="yellow"] { --hue: #FFD640; }
      [data-hue="green"] { --hue: #6BD173; }
      [data-hue="blue"] { --hue: #5CA3FF; }
      [data-hue="pink"] { --hue: #FF73AD; }
      .dot[data-hue], .vocab-bar[data-hue], .pill-dot, .paint-btn.on[data-hue] { background: var(--hue); }
      .pill-dot { width: 10px; height: 10px; border-radius: 50%; display: block; }
      .pen-icon { font-size: 16px; }
      .vocab-text { flex: 1; min-width: 0; }
      .drawer-empty { font-size: 13px; padding: 12px 0; }
      .toast {
        position: fixed; left: 50%; bottom: 28px; transform: translateX(-50%);
        max-width: min(420px, calc(100vw - 32px)); padding: 10px 16px; border-radius: 12px;
        background: rgba(28,28,30,0.92); color: #fff; font-size: 13px; line-height: 1.4;
        text-align: center; z-index: 30;
      }
    `)];
  shadow.innerHTML = `
    <canvas id="paint-layer"></canvas>
    <div id="ui-root"></div>
  `;

  const canvas = shadow.getElementById("paint-layer");
  const ctx = canvas.getContext("2d");
  const uiRoot = shadow.getElementById("ui-root");

  function resizeCanvas() {
    const dpr = window.devicePixelRatio || 1;
    canvas.width = Math.round(canvas.clientWidth * dpr);
    canvas.height = Math.round(canvas.clientHeight * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }
  new ResizeObserver(resizeCanvas).observe(canvas);

  async function sendNative(nativeAction, payload) {
    try {
      const resp = await api.runtime.sendMessage({ nativeAction, payload });
      return resp || { ok: false };
    } catch (_err) {
      return { ok: false };
    }
  }

  function currentURL() {
    return isViewer ? state.pageURL : location.href;
  }

  /// Says something that belongs to no word, for a few seconds.
  let toastTimer = 0;
  function showToast(text) {
    shadow.querySelector(".toast")?.remove();
    const toast = document.createElement("div");
    toast.className = "toast";
    toast.setAttribute("role", "status");
    toast.textContent = text;
    shadow.appendChild(toast);
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.remove(), 3500);
  }

  // MARK: Pointer input

  /// The pointer being followed: {id, type, points, tapOnly}, or null.
  let stroke = null;
  /// Fingers scrolling the page while the pen is on: {x, y, scroller}, or null.
  let pan = null;
  /// Once the Pencil has painted, fingers scroll and tap but no longer paint.
  let pencilSeen = false;

  // Apple Pencil contacts are also reported as touches; only fingers count as gestures.
  function fingersOf(touchList) {
    return Array.from(touchList).filter((t) => t.touchType !== "stylus");
  }

  function centerOf(touches) {
    const total = touches.reduce((sum, t) => ({ x: sum.x + t.clientX, y: sum.y + t.clientY }), { x: 0, y: 0 });
    return { x: total.x / touches.length, y: total.y / touches.length };
  }

  /// Runs `body` with the overlay out of the way so hit testing reaches the page.
  function withOverlayHidden(body) {
    host.style.setProperty("display", "none", "important");
    try {
      return body();
    } finally {
      host.style.setProperty("display", "block", "important");
    }
  }

  function scrollerAt(x, y) {
    let el = withOverlayHidden(() => document.elementFromPoint(x, y));
    while (el && el !== document.body && el !== document.documentElement) {
      const style = getComputedStyle(el);
      const scrollsY = /(auto|scroll)/.test(style.overflowY) && el.scrollHeight > el.clientHeight;
      const scrollsX = /(auto|scroll)/.test(style.overflowX) && el.scrollWidth > el.clientWidth;
      if (scrollsY || scrollsX) return el;
      el = el.parentElement;
    }
    return document.scrollingElement || document.documentElement;
  }

  // The canvas covers the page while the pen is on, so scrolling is done by hand:
  // with two fingers, or with one when the Pencil is what paints.
  canvas.addEventListener("touchstart", (e) => {
    const fingers = fingersOf(e.touches);
    if (fingers.length < (pencilSeen ? 1 : 2) || (stroke && stroke.type === "pen")) return;
    if (fingers.length >= 2) cancelStroke();
    const center = centerOf(fingers);
    pan = { ...center, scroller: scrollerAt(center.x, center.y) };
  }, { passive: true });

  canvas.addEventListener("touchmove", (e) => {
    e.preventDefault();
    const fingers = fingersOf(e.touches);
    if (!pan || !fingers.length) return;
    const center = centerOf(fingers);
    pan.scroller.scrollBy({ left: pan.x - center.x, top: pan.y - center.y, behavior: "instant" });
    Object.assign(pan, center);
  }, { passive: false });

  const endTouch = (e) => {
    // Keep scrolling until every finger is up, so the last one to leave does not paint.
    const fingers = fingersOf(e.touches);
    if (!fingers.length) pan = null;
    else if (pan) Object.assign(pan, centerOf(fingers));
  };
  canvas.addEventListener("touchend", endTouch, { passive: true });
  canvas.addEventListener("touchcancel", endTouch, { passive: true });

  canvas.addEventListener("pointerdown", (e) => {
    if (!state.painting || e.button > 0) return;
    const isPencil = e.pointerType === "pen";
    // The Pencil takes over from a resting palm; any other second pointer is ignored.
    if (stroke && (!isPencil || stroke.type === "pen")) return;
    if (e.pointerType === "touch" && pan) return;
    cancelStroke();
    if (isPencil) {
      pencilSeen = true;
      pan = null;
    }

    stroke = {
      id: e.pointerId,
      type: e.pointerType,
      points: [{ x: e.clientX, y: e.clientY }],
      tapOnly: e.pointerType === "touch" && pencilSeen
    };
    if (state.selected || state.drawerOpen) {
      state.selected = null;
      state.drawerOpen = false;
      renderUI();
    }
    // Keep receiving the stroke when it slides under the toolbar.
    try { canvas.setPointerCapture(e.pointerId); } catch (_err) { /* pointer already gone */ }
    drawLiveStroke();
    e.preventDefault();
  });

  canvas.addEventListener("pointermove", (e) => {
    if (!stroke || e.pointerId !== stroke.id) return;
    // The mouse button was released where the page could not see it.
    if (e.pointerType === "mouse" && !(e.buttons & 1)) return cancelStroke();
    const last = stroke.points[stroke.points.length - 1];
    const dx = e.clientX - last.x;
    const dy = e.clientY - last.y;
    if (dx * dx + dy * dy >= 3) {
      stroke.points.push({ x: e.clientX, y: e.clientY });
      drawLiveStroke();
    }
    e.preventDefault();
  });

  canvas.addEventListener("pointerup", async (e) => {
    if (!stroke || e.pointerId !== stroke.id) return;
    const { points, tapOnly } = stroke;
    points.push({ x: e.clientX, y: e.clientY });
    cancelStroke();
    await processPaintedStroke(points, { tapOnly });
  });

  canvas.addEventListener("pointercancel", (e) => {
    if (stroke && e.pointerId === stroke.id) cancelStroke();
  });

  function cancelStroke() {
    stroke = null;
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
  }

  function drawLiveStroke() {
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
    if (!stroke || stroke.tapOnly) return;
    const strokePoints = stroke.points;
    const col = COLORS[state.activeColor] || COLORS.yellow;
    ctx.save();
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.lineWidth = 20;
    ctx.strokeStyle = col.rgba;
    ctx.fillStyle = col.rgba;

    if (strokePoints.length === 1) {
      ctx.beginPath();
      ctx.arc(strokePoints[0].x, strokePoints[0].y, 10, 0, Math.PI * 2);
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.moveTo(strokePoints[0].x, strokePoints[0].y);
      for (let i = 1; i < strokePoints.length - 1; i++) {
        const cur = strokePoints[i];
        const next = strokePoints[i + 1];
        ctx.quadraticCurveTo(cur.x, cur.y, (cur.x + next.x) / 2, (cur.y + next.y) / 2);
      }
      const last = strokePoints[strokePoints.length - 1];
      ctx.lineTo(last.x, last.y);
      ctx.stroke();
    }
    ctx.restore();
  }

  function samplePolyline(points, step = 6) {
    if (points.length <= 1) return points;
    const out = [points[0]];
    let acc = 0;
    for (let i = 1; i < points.length; i++) {
      const a = points[i - 1];
      const b = points[i];
      const seg = Math.hypot(b.x - a.x, b.y - a.y);
      if (seg === 0) continue;
      let dist = step - acc;
      while (dist <= seg) {
        const t = dist / seg;
        out.push({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
        dist += step;
      }
      acc = (seg + acc) % step;
    }
    out.push(points[points.length - 1]);
    return out;
  }

  function caretRangeAt(x, y) {
    if (document.caretRangeFromPoint) {
      return document.caretRangeFromPoint(x, y);
    }
    if (document.caretPositionFromPoint) {
      const pos = document.caretPositionFromPoint(x, y);
      if (pos && pos.offsetNode) {
        const r = document.createRange();
        r.setStart(pos.offsetNode, pos.offset);
        r.collapse(true);
        return r;
      }
    }
    return null;
  }

  // Hyphens separate words here, so "generated" can be painted on its own in "AI-generated";
  // phraseFrom() puts them back. Soft hyphens (U+00AD) are invisible and belong to the word.
  function isWordChar(ch) {
    return /[\p{L}\p{N}'\u2019\u00AD]/u.test(ch);
  }

  function trimWord(raw) {
    return raw.normalize("NFKC").replace(/\u00AD/g, "").replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, "");
  }

  // A stroke rarely starts and stops exactly at the word's edges, so a neighbour that is
  // only brushed is dropped as long as another word is properly covered.
  const MIN_COVERAGE = 0.4;
  const VERTICAL_SLACK = 10;

  function wordAt(pt) {
    const caret = caretRangeAt(pt.x, pt.y);
    const textNode = caret && caret.startContainer;
    if (!textNode || textNode.nodeType !== Node.TEXT_NODE) return null;
    const text = textNode.nodeValue || "";
    if (!text.trim()) return null;

    // The caret sits between two characters: the painted word is on either side of it.
    const offset = Math.min(Math.max(caret.startOffset, 0), text.length);
    for (const idx of [offset, offset - 1]) {
      if (idx < 0 || idx >= text.length || !isWordChar(text[idx])) continue;
      let start = idx;
      let end = idx + 1;
      while (start > 0 && isWordChar(text[start - 1])) start--;
      while (end < text.length && isWordChar(text[end])) end++;

      const word = trimWord(text.slice(start, end));
      if (!word) continue;
      const range = document.createRange();
      range.setStart(textNode, start);
      range.setEnd(textNode, end);
      for (const rect of range.getClientRects()) {
        if (
          rect.width > 0 && rect.height > 0 &&
          pt.x >= rect.left - 1 && pt.x <= rect.right + 1 &&
          pt.y >= rect.top - VERTICAL_SLACK && pt.y <= rect.bottom + VERTICAL_SLACK
        ) {
          return { word, rect, range, textNode, start, end };
        }
      }
    }
    return null;
  }

  function extractWordsUnderStroke(points) {
    return withOverlayHidden(() => {
      const first = points[0];
      const last = points[points.length - 1];
      if (Math.hypot(last.x - first.x, last.y - first.y) < 10) {
        const el = document.elementFromPoint(first.x, first.y);
        const mark = el && el.closest ? el.closest("mark[data-hl-id]") : null;
        if (mark) {
          return {
            existingId: mark.getAttribute("data-hl-id"),
            anchor: mark.getBoundingClientRect(),
            hits: []
          };
        }
      }

      const found = [];
      const step = 4;
      for (const pt of samplePolyline(points, step)) {
        const hit = wordAt(pt);
        if (!hit) continue;
        let entry = found.find((h) => h.textNode === hit.textNode && h.start === hit.start);
        if (!entry) {
          entry = { ...hit, minX: pt.x, maxX: pt.x };
          found.push(entry);
        }
        entry.minX = Math.min(entry.minX, pt.x);
        entry.maxX = Math.max(entry.maxX, pt.x);
      }
      for (const entry of found) {
        entry.coverage = (entry.maxX - entry.minX + step) / entry.rect.width;
      }

      let hits = found.filter((h) => h.coverage >= MIN_COVERAGE);
      if (!hits.length && found.length) {
        hits = [found.reduce((best, h) => (h.coverage > best.coverage ? h : best))];
      }
      hits.sort((a, b) => {
        if (Math.abs(a.rect.top - b.rect.top) > Math.min(a.rect.height, b.rect.height) * 0.5) {
          return a.rect.top - b.rect.top;
        }
        return a.rect.left - b.rect.left;
      });
      return { existingId: null, hits: withOtherHalves(hits) };
    });
  }

  /// Whether the text ends with this word and a hyphen; a soft one counts as part of the word.
  function isDivided({ textNode, start, end }) {
    return /^[^-\u2010\u2011\u00AD]+[-\u2010\u2011\u00AD]\s*$/.test(textNode.nodeValue.slice(start)) &&
      !/\S\s*\S/.test(textNode.nodeValue.slice(end));
  }

  /// A word divided between two lines of a PDF ("trans-" / "lation") is two pieces of text.
  /// Painting one of them means the whole word.
  function withOtherHalves(hits) {
    if (!hits.length) return hits;
    const first = hits[0];
    const last = hits[hits.length - 1];
    const { root } = scopeOf(last.textNode);

    const neighbour = (node, step) => {
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      walker.currentNode = node;
      while (walker[step]()) if (walker.currentNode.nodeValue.trim()) return walker.currentNode;
      return null;
    };
    const piece = (textNode, start, end) => {
      const range = document.createRange();
      range.setStart(textNode, start);
      range.setEnd(textNode, end);
      return { word: trimWord(textNode.nodeValue.slice(start, end)), rect: range.getBoundingClientRect(), range, textNode, start, end };
    };
    const isBelow = (lower, upper) => lower.rect.top > upper.rect.top + upper.rect.height * 0.5;

    const after = isDivided(last) && neighbour(last.textNode, "nextNode");
    const start = after && /^\s*(\p{Ll}[\p{L}'\u2019]*)/u.exec(after.nodeValue);
    if (start) {
      const rest = piece(after, start[0].length - start[1].length, start[0].length);
      if (isBelow(rest, last)) hits = [...hits, rest];
    }

    const before = /^\s*$/.test(first.textNode.nodeValue.slice(0, first.start)) && /^\p{Ll}/u.test(first.word) &&
      neighbour(first.textNode, "previousNode");
    const end = before && /([\p{L}'\u2019]+)[-\u2010\u2011\u00AD]\s*$/u.exec(before.nodeValue);
    if (end) {
      const rest = piece(before, end.index, end.index + end[1].length);
      if (isBelow(first, rest)) hits = [rest, ...hits];
    }
    return hits;
  }

  /// Joins painted words into the text to look up.
  function phraseFrom(hits) {
    return hits.reduce((phrase, hit, i) => {
      if (i === 0) return hit.word;
      const prev = hits[i - 1];
      const rest = prev.textNode.nodeValue.slice(prev.end);
      if (prev.textNode === hit.textNode) {
        // Both halves of "well-known" were painted.
        const joined = /^[-\u2010\u2011]$/.test(rest.slice(0, hit.start - prev.end));
        return phrase + (joined ? "-" : " ") + hit.word;
      }
      const onNextLine = hit.rect.top > prev.rect.top + prev.rect.height * 0.5;
      // "trans-" at the end of a PDF line and "lation" on the next.
      if (onNextLine && isDivided(prev)) return phrase + hit.word;
      // One word split by markup, such as a drop cap.
      const touching = !onNextLine && !rest && hit.start === 0 && hit.rect.left - prev.rect.right < 1;
      return phrase + (touching ? "" : " ") + hit.word;
    }, "").trim();
  }

  // MARK: Anchors — how a highlight finds its words again after a reload or PDF re-render

  const CONTEXT_LENGTH = 24;

  function scopeOf(node) {
    const el = node.parentElement && node.parentElement.closest("[data-hl-scope]");
    return el ? { root: el, name: el.getAttribute("data-hl-scope") } : { root: document.body, name: "" };
  }

  function textIndex(root) {
    const nodes = [];
    let text = "";
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
      acceptNode: (n) => n.parentElement && n.parentElement.closest("script,style,noscript,textarea")
        ? NodeFilter.FILTER_REJECT
        : NodeFilter.FILTER_ACCEPT
    });
    while (walker.nextNode()) {
      nodes.push({ node: walker.currentNode, start: text.length });
      text += walker.currentNode.nodeValue;
    }
    return { nodes, text };
  }

  function anchorsFor(hits) {
    const cache = new Map();
    return hits.map((hit) => {
      const { root, name } = scopeOf(hit.textNode);
      if (!cache.has(root)) cache.set(root, textIndex(root));
      const { nodes, text } = cache.get(root);
      const at = nodes.find((n) => n.node === hit.textNode);
      if (!at) return null;
      const start = at.start + hit.start;
      const end = at.start + hit.end;
      return {
        scope: name,
        quote: text.slice(start, end),
        before: text.slice(Math.max(0, start - CONTEXT_LENGTH), start),
        after: text.slice(end, end + CONTEXT_LENGTH)
      };
    }).filter(Boolean);
  }

  function locate(anchor, { text }) {
    let best = -1;
    let bestScore = -1;
    for (let i = text.indexOf(anchor.quote); i !== -1; i = text.indexOf(anchor.quote, i + 1)) {
      let score = 0;
      while (
        score < anchor.before.length &&
        text[i - 1 - score] === anchor.before[anchor.before.length - 1 - score]
      ) score++;
      const end = i + anchor.quote.length;
      let k = 0;
      while (k < anchor.after.length && text[end + k] === anchor.after[k]) k++;
      if (score + k > bestScore) {
        bestScore = score + k;
        best = i;
      }
    }
    // Skip words whose surroundings changed rather than marking an unrelated occurrence.
    const needed = Math.min(8, anchor.before.length + anchor.after.length);
    return bestScore >= needed ? best : -1;
  }

  function restoreMarks(scopeName) {
    const root = scopeName
      ? document.querySelector(`[data-hl-scope="${CSS.escape(scopeName)}"]`)
      : document.body;
    if (!root) return;
    const index = textIndex(root);
    const found = [];
    for (const highlight of state.highlights) {
      if (root.querySelector(`mark[data-hl-id="${CSS.escape(highlight.id)}"]`)) continue;
      for (const anchor of state.anchors[highlight.id] || []) {
        const start = anchor.scope === scopeName ? locate(anchor, index) : -1;
        if (start >= 0) found.push({ highlight, start, end: start + anchor.quote.length });
      }
    }
    // Wrapping a word leaves the text before it in place, so earlier positions stay valid.
    found.sort((a, b) => b.start - a.start);
    let limit = Infinity;
    for (const { highlight, start, end } of found) {
      const holder = index.nodes.findLast((n) => n.start <= start);
      const from = start - holder.start;
      if (end > limit || from + end - start > holder.node.nodeValue.length) continue;
      limit = start;
      const range = document.createRange();
      range.setStart(holder.node, from);
      range.setEnd(holder.node, from + end - start);
      wrapHitsWithMark([{ range }], highlight.id, highlight.color);
    }
  }

  function anchorsKey() {
    return "anchors:" + state.documentID;
  }

  async function loadAnchors() {
    try {
      const key = anchorsKey();
      state.anchors = (await api.storage.local.get(key))[key] || {};
    } catch (_err) {
      state.anchors = {};
    }
  }

  /// Stores where one highlight is; null forgets it. Another tab may have stored others meanwhile.
  async function saveAnchors(id, anchors) {
    if (anchors) state.anchors[id] = anchors;
    else delete state.anchors[id];
    try {
      const key = anchorsKey();
      const stored = (await api.storage.local.get(key))[key] || {};
      if (anchors) stored[id] = anchors;
      else delete stored[id];
      if (Object.keys(stored).length) await api.storage.local.set({ [key]: stored });
      else await api.storage.local.remove(key);
    } catch (_err) {
      // The highlight itself is stored natively; only its position on the page is lost.
    }
  }

  function wrapHitsWithMark(hits, highlightId, colorKey) {
    const col = COLORS[colorKey] || COLORS.yellow;
    // Wrap in reverse document order so offsets in the same text node stay valid
    for (let i = hits.length - 1; i >= 0; i--) {
      try {
        const mark = document.createElement("mark");
        mark.setAttribute("data-hl-id", highlightId);
        mark.style.backgroundColor = col.rgba;
        hits[i].range.surroundContents(mark);
        mark.addEventListener("click", (ev) => {
          ev.stopPropagation();
          openExistingHighlight(highlightId, mark.getBoundingClientRect());
        });
      } catch (_e) {
        // Cross-node boundary fallback: safe to skip DOM wrap while keeping lookup & vocabulary save
      }
    }
  }

  const UNREACHABLE = "Sözlüğe ulaşılamadı. Sayfayı yenileyip tekrar dene.";

  /// Counts what the card was asked to show, so that a late answer does not replace a newer one.
  let cardRequest = 0;

  function showCard(highlight, resp, rect) {
    state.selected = highlight;
    state.selectedLookup = resp.ok ? resp.lookup : null;
    state.problem = resp.ok ? "" : UNREACHABLE;
    state.anchorRect = rect;
    renderUI();
  }

  function closeCard() {
    cardRequest++;
    if (!state.selected) return;
    state.selected = null;
    state.selectedLookup = null;
    renderUI();
  }

  async function openExistingHighlight(id, rect) {
    const item = state.highlights.find((h) => h.id === id);
    if (!item) return;
    const request = ++cardRequest;
    const resp = await sendNative("lookupOnly", { text: item.extractedText });
    if (request === cardRequest) showCard(item, resp, rect);
  }

  /// The highlight all the painted words already belong to, if there is one.
  function highlightUnder(hits) {
    const ids = hits.map((hit) => hit.textNode.parentElement?.closest("mark[data-hl-id]")?.dataset.hlId);
    return ids.every((id) => id && id === ids[0]) ? ids[0] : null;
  }

  async function processPaintedStroke(points, { tapOnly = false } = {}) {
    const result = extractWordsUnderStroke(points);
    if (result.existingId) {
      await openExistingHighlight(result.existingId, result.anchor);
      return;
    }
    if (tapOnly) return;
    const phrase = phraseFrom(result.hits);
    if (!phrase) {
      const [first, last] = [points[0], points[points.length - 1]];
      if (Math.hypot(last.x - first.x, last.y - first.y) >= 10) {
        showToast(isViewer
          ? "Burada seçilebilir yazı yok. Taranmış PDF'lerde sayfa bir resimdir, kelimeler okunamaz."
          : "Burada seçilebilir yazı yok.");
      }
      return;
    }

    const firstRect = result.hits[0].rect;
    const lastRect = result.hits[result.hits.length - 1].rect;
    const unionRect = {
      left: Math.min(firstRect.left, lastRect.left),
      right: Math.max(firstRect.right, lastRect.right),
      top: Math.min(firstRect.top, lastRect.top),
      bottom: Math.max(firstRect.bottom, lastRect.bottom)
    };

    const painted = highlightUnder(result.hits);
    if (painted) {
      await openExistingHighlight(painted, unionRect);
      return;
    }

    // Read positions before the marks split the text nodes.
    const anchors = anchorsFor(result.hits);
    const request = ++cardRequest;
    const resp = await sendNative("paintPhrase", {
      text: phrase,
      color: state.activeColor,
      url: currentURL(),
      title: isViewer ? state.pageTitle : document.title,
      save: true
    });

    if (!resp.ok || !resp.highlight) {
      if (request === cardRequest) showCard({ extractedText: phrase }, resp, unionRect);
      return;
    }

    const { highlight } = resp;
    wrapHitsWithMark(result.hits, highlight.id, highlight.color);
    if (resp.saved === false) {
      showToast("Kelime Defteri'ne kaydedilemedi. Cihazda yer olduğundan emin ol.");
    } else {
      state.documentID = highlight.documentID;
      state.highlights.push(highlight);
      saveAnchors(highlight.id, anchors);
    }
    if (request === cardRequest) showCard(highlight, resp, unionRect);
  }

  async function changeHighlightColor(highlight, newColor) {
    highlight.color = newColor;
    const col = COLORS[newColor] || COLORS.yellow;
    document.querySelectorAll(`mark[data-hl-id="${CSS.escape(highlight.id)}"]`).forEach((el) => {
      el.style.backgroundColor = col.rgba;
    });
    await sendNative("updateColor", {
      id: highlight.id,
      documentID: highlight.documentID,
      color: newColor
    });
    renderUI();
  }

  async function removeHighlight(highlight) {
    // Neighbouring text nodes stay separate: merging them could remove one the page still uses.
    document.querySelectorAll(`mark[data-hl-id="${CSS.escape(highlight.id)}"]`).forEach((mark) => {
      mark.replaceWith(...mark.childNodes);
    });
    state.highlights = state.highlights.filter((h) => h.id !== highlight.id);
    saveAnchors(highlight.id, null);
    if (state.selected && state.selected.id === highlight.id) closeCard();
    await sendNative("deleteHighlight", {
      id: highlight.id,
      documentID: highlight.documentID
    });
    renderUI();
  }

  function escapeHTML(str) {
    return String(str || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function placePopover(popover, anchor) {
    if (window.innerWidth <= 600 || !popover) return;
    const { offsetWidth: w, offsetHeight: h } = popover;
    // Opened from the word list, the card has no word to stand beside.
    const middle = anchor ? (anchor.left + anchor.right) / 2 : window.innerWidth / 2;
    const left = Math.min(Math.max(middle - w / 2, 12), window.innerWidth - w - 12);
    // The viewer's title bar stays usable while painting, above this overlay.
    const topmost = isViewer ? 68 : 12;
    const above = anchor ? anchor.top - h - 12 : (window.innerHeight - h) / 2;
    const top = above >= topmost ? above : Math.min(anchor ? anchor.bottom + 12 : topmost, window.innerHeight - h - 12);
    popover.style.left = `${Math.round(left)}px`;
    popover.style.top = `${Math.round(Math.max(top, topmost))}px`;
  }

  /// As a Turkish dictionary names them; HighlightCore's DictionaryEntry has the same list.
  const PARTS_OF_SPEECH = {
    noun: "isim", verb: "fiil", adj: "sıfat", adv: "zarf", prep: "edat", pron: "zamir",
    conj: "bağlaç", det: "belirleyici", num: "sayı", intj: "ünlem", name: "özel ad",
    phrase: "ifade", proverb: "atasözü", particle: "ek sözcük"
  };

  function renderPopoverHTML() {
    const hl = state.selected;
    if (!hl) return "";
    const lk = state.selectedLookup;
    let bodyHTML = "";

    if (lk && Array.isArray(lk.entries) && lk.entries.length > 0) {
      // Every reading of the word, as a printed dictionary lists them.
      const painted = hl.extractedText.trim().toLowerCase();
      bodyHTML = `<div class="meanings">${lk.entries.map(({ pos, headword, normalized, ipa, meanings }) => {
        const label = PARTS_OF_SPEECH[pos] ? `<i>${PARTS_OF_SPEECH[pos]}</i>` : "";
        const word = headword.toLowerCase() === painted ? "" : `<b lang="en">${escapeHTML(headword)}</b>`;
        const sound = ipa ? `<span class="ipa">/${escapeHTML(ipa.replace(/^[/[]+|[/\]]+$/g, ""))}/</span>` : "";
        // "saw" is listed under "see", but the pronunciation is its own.
        const isForm = word && normalized && normalized !== headword.toLowerCase();
        const head = isForm || !word ? [`${label} ${sound}`, word] : [label, `${word} ${sound}`];
        return `<div class="sense">
          <div class="sense-head muted">${head.filter((part) => part.trim()).join(" · ")}</div>
          <div>${escapeHTML((meanings || []).join(", "))}</div>
        </div>`;
      }).join("")}</div>`;
    } else if (state.problem) {
      bodyHTML = `<div class="meanings"><div class="muted">${escapeHTML(state.problem)}</div></div>`;
    } else {
      bodyHTML = `<div class="meanings"><div class="muted">Bu kelime çevrimdışı sözlükte bulunamadı. Vurgu Kelime Defteri'ne kaydedildi.</div></div>`;
    }

    const dots = Object.entries(COLORS).map(([key, c]) => `
      <button class="dot ${hl.color === key ? "selected" : ""}" data-pop-color="${key}" data-hue="${key}" title="${c.label}"></button>
    `).join("");

    return `
      <div class="popover" role="dialog" aria-label="Çeviri">
        <div class="pop-head">
          <div>
            <div class="pop-title" lang="en">${escapeHTML(hl.extractedText)}</div>
            <div class="pop-sub muted">EN → TR</div>
          </div>
          <button class="close-x" data-action="close-pop" aria-label="Kapat">✕</button>
        </div>
        ${bodyHTML}
        ${hl.id ? `<div class="foot">
          <div class="foot-dots">${dots}</div>
          <button class="trash-btn" data-action="delete-hl">Sil</button>
        </div>` : ""}
      </div>
    `;
  }

  function renderDrawerHTML() {
    if (!state.drawerOpen) return "";
    const itemsHTML = state.highlights.length === 0
      ? `<div class="muted drawer-empty">Metnin üzerini fosforlu kalemle boyayarak kelime ekleyin.</div>`
      : state.highlights.slice().reverse().map((h) => `
            <div class="vocab-item" data-open-id="${escapeHTML(h.id)}">
              <div class="vocab-bar" data-hue="${escapeHTML(h.color)}"></div>
              <div class="vocab-text">
                <div class="vocab-word">${escapeHTML(h.extractedText)}</div>
                <div class="vocab-tr muted">${escapeHTML(h.turkishSummary || "Sözlükte bulunamadı")}</div>
              </div>
            </div>
          `).join("");

    return `
      <div class="drawer ${state.dockRight ? "right" : "left"}">
        <div class="pop-head">
          <div>
            <div class="pop-title">Kelime Defteri</div>
            <div class="pop-sub muted">${state.highlights.length} kayıt · Bu sayfa</div>
          </div>
          <button class="close-x" data-action="close-drawer" aria-label="Kapat">✕</button>
        </div>
        <div class="drawer-list">${itemsHTML}</div>
      </div>
    `;
  }

  function renderUI() {
    canvas.classList.toggle("active", state.visible && state.painting);
    if (!state.visible) {
      uiRoot.innerHTML = "";
      return;
    }

    const posClass = `${state.dockRight ? "right" : "left"} ${state.collapsed ? "collapsed" : ""}`;

    let railInner = "";
    if (state.collapsed) {
      railInner = `
        <div class="tab-pill" data-action="expand" title="Highlight Toolbar">
          <span class="pen-icon">🖍️</span>
          <span class="pill-dot" data-hue="${state.activeColor}"></span>
        </div>
      `;
    } else {
      const colorDots = Object.entries(COLORS).map(([key, c]) => `
        <button class="dot ${state.activeColor === key ? "selected" : ""}" data-color="${key}" data-hue="${key}" title="${c.label}"></button>
      `).join("");

      railInner = `
        <div class="rail" id="drag-rail">
          <button class="paint-btn ${state.painting ? "on" : ""}" data-action="toggle-paint"
            title="${state.painting ? "Kalemi bırak" : "Kalemi seç"}" aria-pressed="${state.painting}"
            data-hue="${state.activeColor}">
            <span class="pen-icon">🖍️</span>
            <span>Kalem</span>
          </button>
          <div class="divider"></div>
          ${colorDots}
          <div class="divider"></div>
          <button class="icon-btn" data-action="toggle-drawer" title="Kelime Defteri">
            📖
            ${state.highlights.length > 0 ? `<span class="badge">${Math.min(state.highlights.length, 99)}</span>` : ""}
          </button>
          <button class="collapse-btn" data-action="collapse" title="Kenara Gizle">
            ${state.dockRight ? "›" : "‹"}
          </button>
        </div>
      `;
    }

    uiRoot.innerHTML = `
      <div class="rail-wrap ${posClass}" id="rail-wrap">
        ${railInner}
      </div>
      ${renderDrawerHTML()}
      ${renderPopoverHTML()}
    `;

    placeRail();
    placePopover(shadow.querySelector(".popover"), state.anchorRect);
    bindUIEvents();
  }

  function placeRail() {
    const wrap = shadow.getElementById("rail-wrap");
    if (!wrap) return;
    // The screen may have been turned since the toolbar was moved.
    const limit = Math.max((window.innerHeight - wrap.offsetHeight) / 2 - 8, 0);
    state.offsetY = Math.min(Math.max(state.offsetY, -limit), limit);
    wrap.style.transform = `translateY(calc(-50% + ${Math.round(state.offsetY)}px))`;
  }
  window.addEventListener("resize", () => {
    placeRail();
    placePopover(shadow.querySelector(".popover"), state.anchorRect);
  });

  /// The toolbar stays where the reader put it, on every page.
  const PLACE_KEY = "toolbar";
  async function restorePlace() {
    try {
      const { dockRight, offsetY, collapsed, activeColor } = (await api.storage.local.get(PLACE_KEY))[PLACE_KEY] || {};
      if (typeof dockRight === "boolean") state.dockRight = dockRight;
      if (Number.isFinite(offsetY)) state.offsetY = offsetY;
      if (typeof collapsed === "boolean") state.collapsed = collapsed;
      if (COLORS[activeColor]) state.activeColor = activeColor;
      renderUI();
    } catch (_err) {
      // The default place will do.
    }
  }
  function savePlace() {
    const { dockRight, offsetY, collapsed, activeColor } = state;
    Promise.resolve(api.storage.local.set({ [PLACE_KEY]: { dockRight, offsetY, collapsed, activeColor } })).catch(() => {});
  }

  function bindUIEvents() {
    uiRoot.querySelectorAll("[data-action]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        const act = btn.getAttribute("data-action");
        if (act === "toggle-paint") {
          state.painting = !state.painting;
          pencilSeen = false;
          closeCard();
          renderUI();
        } else if (act === "collapse") {
          state.collapsed = true;
          state.drawerOpen = false;
          renderUI();
          savePlace();
        } else if (act === "expand") {
          state.collapsed = false;
          renderUI();
          savePlace();
        } else if (act === "toggle-drawer") {
          state.drawerOpen = !state.drawerOpen;
          state.selected = null;
          renderUI();
        } else if (act === "close-drawer") {
          state.drawerOpen = false;
          renderUI();
        } else if (act === "close-pop") {
          closeCard();
        } else if (act === "delete-hl" && state.selected) {
          removeHighlight(state.selected);
        }
      });
    });

    uiRoot.querySelectorAll("[data-color]").forEach((dot) => {
      dot.addEventListener("click", (e) => {
        e.stopPropagation();
        state.activeColor = dot.getAttribute("data-color") || "yellow";
        state.painting = true;
        renderUI();
        savePlace();
      });
    });

    uiRoot.querySelectorAll("[data-pop-color]").forEach((dot) => {
      dot.addEventListener("click", (e) => {
        e.stopPropagation();
        const col = dot.getAttribute("data-pop-color");
        if (col && state.selected) changeHighlightColor(state.selected, col);
      });
    });

    uiRoot.querySelectorAll("[data-open-id]").forEach((row) => {
      row.addEventListener("click", (e) => {
        e.stopPropagation();
        const id = row.getAttribute("data-open-id");
        state.drawerOpen = false;
        openExistingHighlight(id, null);
      });
    });

    bindDragging(shadow.getElementById("rail-wrap"));
  }

  /// Moves the toolbar up and down and to the other edge. It is nearly all buttons, so a drag
  /// may start on one; the button is then not pressed.
  function bindDragging(wrap) {
    if (!wrap) return;
    wrap.addEventListener("pointerdown", (down) => {
      if (down.button > 0) return;
      const baseY = state.offsetY;
      let moved = false;
      const move = (e) => {
        if (e.pointerId !== down.pointerId) return;
        moved ||= Math.hypot(e.clientX - down.clientX, e.clientY - down.clientY) > 8;
        if (!moved) return;
        state.offsetY = baseY + e.clientY - down.clientY;
        placeRail();
      };
      const end = (e) => {
        if (e.pointerId !== down.pointerId) return;
        window.removeEventListener("pointermove", move);
        window.removeEventListener("pointerup", end);
        window.removeEventListener("pointercancel", end);
        if (!moved) return;
        if (e.type === "pointerup" && Math.abs(e.clientX - down.clientX) > 90) {
          state.dockRight = e.clientX > window.innerWidth / 2;
        }
        const swallow = (click) => { click.stopPropagation(); click.preventDefault(); };
        wrap.addEventListener("click", swallow, { capture: true, once: true });
        // After the click that may follow, which must still find this toolbar.
        setTimeout(renderUI, 50);
        savePlace();
      };
      window.addEventListener("pointermove", move);
      window.addEventListener("pointerup", end);
      window.addEventListener("pointercancel", end);
    });
  }

  // A press elsewhere on the page, or Escape, closes the card.
  document.addEventListener("pointerdown", (e) => {
    if (state.selected && !e.composedPath().includes(host)) closeCard();
  }, true);
  window.addEventListener("keydown", (e) => {
    if (e.key !== "Escape" || e.isComposing || !(state.selected || state.drawerOpen || state.painting)) return;
    if (state.selected) return closeCard();
    if (state.drawerOpen) state.drawerOpen = false;
    else state.painting = false;
    cancelStroke();
    renderUI();
  }, true);

  // Listen to popup toggle messages
  api.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (msg && msg.type === "TOGGLE_TOOLBAR") {
      state.visible = !state.visible;
      if (!state.visible) state.painting = false;
      renderUI();
      sendResponse({ visible: state.visible, painting: state.painting });
    } else if (msg && msg.type === "GET_STATE") {
      sendResponse({ visible: state.visible, painting: state.painting, count: state.highlights.length });
    }
  });

  /// Loads the page's highlights; false when another document was opened meanwhile.
  async function openDocument() {
    const url = currentURL();
    Object.assign(state, { highlights: [], anchors: {}, documentID: "" });
    closeCard();
    const resp = await sendNative("loadPage", { url });
    if (url !== currentURL()) return false;
    if (resp.ok) {
      state.documentID = resp.documentID || "";
      // Keep anything painted while the saved highlights were still loading.
      const painted = state.anchors;
      await loadAnchors();
      if (url !== currentURL()) return false;
      Object.assign(state.anchors, painted);
      const saved = Array.isArray(resp.highlights) ? resp.highlights : [];
      const savedIDs = new Set(saved.map((h) => h.id));
      state.highlights = saved.concat(state.highlights.filter((h) => !savedIDs.has(h.id)));
    }
    renderUI();
    return true;
  }

  async function openPage() {
    if (!(await openDocument())) return;
    const url = currentURL();
    restoreMarks("");
    // Pages that fill in their article after load.
    if (state.highlights.length) {
      for (const delay of [1500, 4000]) setTimeout(() => url === currentURL() && restoreMarks(""), delay);
    }
  }

  // Show the toolbar at once; saved highlights follow when the dictionary side answers.
  renderUI();
  restorePlace();
  if (isViewer) {
    window.addEventListener("highlight:document", async (e) => {
      state.pageURL = e.detail.url;
      state.pageTitle = e.detail.title;
      if (isWebApp) state.visible = true;
      if (!(await openDocument())) return;
      document.querySelectorAll("[data-hl-scope]").forEach((el) => {
        restoreMarks(el.getAttribute("data-hl-scope"));
      });
    });
    window.addEventListener("highlight:scope-ready", (e) => restoreMarks(e.detail.scope));
    if (isWebApp) {
      window.addEventListener("highlight:closed", () => {
        Object.assign(state, { visible: false, painting: false, drawerOpen: false, pageURL: "" });
        cancelStroke();
        closeCard();
        renderUI();
      });
    }
  } else {
    openPage();
    // Sites that change the address without loading a page give no sign of it here.
    let shown = location.href.replace(/#.*$/, "");
    setInterval(() => {
      const address = location.href.replace(/#.*$/, "");
      if (address === shown) return;
      shown = address;
      openPage();
    }, 1000);
  }
})();

})();
