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
