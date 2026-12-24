// Dictionary lookups and highlight storage for Chrome. Mirrors SafariWebExtensionHandler and
// HighlightCore's Lemmatizer/DictionaryService, which do this in Swift for Safari.
(() => {
  // Chrome has no lemmatizer; these cover the irregular forms the suffix rules cannot.
  const IRREGULAR = {
    be: "am are is was were been being", have: "has had having", do: "does did done",
    go: "goes went gone", say: "said", make: "made", take: "took taken", come: "came",
    see: "saw seen", know: "knew known", get: "got gotten", give: "gave given",
    find: "found", think: "thought", tell: "told", become: "became", leave: "left",
    feel: "felt", put: "putting", bring: "brought", begin: "began begun", keep: "kept",
    hold: "held", write: "wrote written", stand: "stood", hear: "heard", mean: "meant",
    meet: "met", run: "ran", pay: "paid", sit: "sat", speak: "spoke spoken", lie: "lay lain",
    lead: "led", grow: "grew grown", lose: "lost", fall: "fell fallen", send: "sent",
    build: "built", understand: "understood", draw: "drew drawn", break: "broke broken",
    spend: "spent", rise: "rose risen", drive: "drove driven", buy: "bought", wear: "wore worn",
    choose: "chose chosen", seek: "sought", throw: "threw thrown", catch: "caught",
    deal: "dealt", win: "won", forget: "forgot forgotten", sell: "sold", fight: "fought",
    teach: "taught", eat: "ate eaten", sing: "sang sung", strike: "struck stricken",
    hang: "hung", shake: "shook shaken", ride: "rode ridden", feed: "fed", shoot: "shot",
    drink: "drank drunk", hide: "hid hidden", fly: "flew flown", sleep: "slept",
    steal: "stole stolen", swim: "swam swum", bind: "bound", bear: "bore borne born",
    blow: "blew blown", freeze: "froze frozen", bite: "bit bitten", wake: "woke woken",
    tear: "tore torn", swear: "swore sworn", bend: "bent", lend: "lent", light: "lit",
    dig: "dug", stick: "stuck", spin: "spun", swing: "swung", sweep: "swept", weep: "wept",
    creep: "crept", flee: "fled", breed: "bred", bleed: "bled", slide: "slid", shine: "shone",
    undergo: "underwent undergone", overcome: "overcame", arise: "arose arisen",
    withdraw: "withdrew withdrawn", forgive: "forgave forgiven", undertake: "undertook undertaken",
    child: "children", person: "people", man: "men", woman: "women", foot: "feet",
    tooth: "teeth", mouse: "mice", goose: "geese", life: "lives", wife: "wives", leaf: "leaves",
    half: "halves", knife: "knives", wolf: "wolves", shelf: "shelves", thief: "thieves",
    analysis: "analyses", basis: "bases", crisis: "crises", hypothesis: "hypotheses",
    phenomenon: "phenomena", criterion: "criteria", good: "better best", bad: "worse worst",
    far: "farther farthest further furthest"
  };
  const lemmaOf = new Map();
  for (const [lemma, forms] of Object.entries(IRREGULAR)) {
    for (const form of forms.split(" ")) lemmaOf.set(form, lemma);
  }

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

  function normalize(raw) {
    return raw
      .replace(/-\s*\n\s*/g, "")
      .replace(/\s+/g, " ")
      .replace(/\u2019/g, "'")
      .replace(/^[\s\p{P}]+|[\s\p{P}]+$/gu, "")
      .toLowerCase();
  }

  function suffixKeys(word) {
    const cut = (suffix) =>
      word.endsWith(suffix) && word.length > suffix.length + 1 ? word.slice(0, -suffix.length) : null;
    // "stopped" -> "stop", "running" -> "run"
    const undouble = (stem) => (/([b-df-hj-np-tv-z])\1$/.test(stem) ? [stem.slice(0, -1)] : []);
    let stem;
    if ((stem = cut("'s"))) return [stem];
    if ((stem = cut("ies"))) return [stem + "y", stem + "ie"];
    if ((stem = cut("ied"))) return [stem + "y", stem + "ie"];
    if ((stem = cut("es"))) return [stem + "e", stem];
    if (!word.endsWith("ss") && (stem = cut("s"))) return [stem];
    if ((stem = cut("ing"))) return [stem, stem + "e", ...undouble(stem)];
    if ((stem = cut("ed"))) return [stem, stem + "e", ...undouble(stem)];
    if ((stem = cut("iest"))) return [stem + "y"];
    if ((stem = cut("ier"))) return [stem + "y"];
    if ((stem = cut("est"))) return [stem, stem + "e", ...undouble(stem)];
    if ((stem = cut("er"))) return [stem, stem + "e", ...undouble(stem)];
    if ((stem = cut("ily"))) return [stem + "y"];
    if ((stem = cut("ly"))) return [stem, stem + "le"];
    return [];
  }

  function candidateKeys(word) {
    const keys = [word];
    if (lemmaOf.has(word)) keys.push(lemmaOf.get(word));
    keys.push(...suffixKeys(word));
    return [...new Set(keys)];
  }

  // The word an inflection note refers to: "çoğul çekimi: scholar", "go fiilinin … kipi."
  function inflectionBase(meaning) {
    const match = /^[^:]*çekimi: (.+)$/.exec(meaning) ||
      /^(?:to )?([a-z][a-z' -]*?)(?: \([^)]*\))? (?:fiilinin|eyleminin) .*(?:kipi|hali|hâli|çekimi)\.?(?: \(.*\))?$/.exec(meaning);
    return match ? match[1].toLowerCase() : null;
  }

  function translations(dict, key) {
    return (dict.get(key) || [])
      .map(([pos, ipa, meanings]) => ({
        headword: key, pos, ipa, meanings: meanings.filter((m) => !inflectionBase(m))
      }))
      .filter((entry) => entry.meanings.length > 0);
  }

  /// Looks up `term`, following entries that only name an inflection to the word itself.
  function resolve(dict, term) {
    const entries = translations(dict, term);
    if (entries.length) return { term, entries };
    for (const base of (dict.get(term) || []).flatMap(([, , meanings]) => meanings).map(inflectionBase)) {
      if (!base || base === term) continue;
      const baseEntries = translations(dict, base);
      if (baseEntries.length) return { term: base, entries: baseEntries };
    }
    return null;
  }

  function lookupWord(dict, word, query) {
    for (const key of candidateKeys(word)) {
      const match = resolve(dict, key);
      if (!match) continue;
      // "saw" is a tool, but in a sentence it is usually "see": show both.
      const base = match.term === word && lemmaOf.get(word);
      return {
        query,
        matchedTerm: match.term,
        lemmaUsed: match.term === word ? "" : match.term,
        isPhrase: false,
        entries: base ? [...match.entries, ...translations(dict, base)] : match.entries
      };
    }
    // "AI-generated" is no headword; English compounds carry their meaning in the last part.
    const parts = word.split("-").filter(Boolean);
    if (parts.length < 2) return null;
    for (const part of parts.reverse()) {
      const hit = lookupWord(dict, part, query);
      if (hit) return hit;
    }
    return null;
  }

  async function lookup(rawText) {
    const dict = await loadDictionary();
    const words = normalize(rawText).split(" ").filter(Boolean);
    if (words.length === 0) return null;
    if (words.length === 1) return lookupWord(dict, words[0], rawText);

    const [first, ...rest] = words;
    for (const key of candidateKeys(first)) {
      const phrase = [key, ...rest].join(" ");
      const match = resolve(dict, phrase);
      if (!match) continue;
      return {
        query: rawText,
        matchedTerm: match.term,
        lemmaUsed: key !== first ? key : match.term !== phrase ? match.term : "",
        isPhrase: true,
        entries: match.entries
      };
    }
    for (const word of words) {
      const hit = lookupWord(dict, word, rawText);
      if (hit) return hit;
    }
    return null;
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
          turkishSummary: found ? found.entries[0].meanings.slice(0, 2).join(", ") : "",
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
