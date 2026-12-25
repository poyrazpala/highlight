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
