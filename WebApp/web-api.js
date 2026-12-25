// The part of the extension API that the toolbar, the dictionary and the PDF viewer use, for a
// plain web page: messages go straight to backend.js, storage is an IndexedDB database.
(() => {
  let opening = null;
  function database() {
    opening ??= new Promise((resolve, reject) => {
      const request = indexedDB.open("highlight", 1);
      request.onupgradeneeded = () => {
        // "values" is the extension storage; "documents" describes the opened PDFs and "files"
        // holds their bytes, apart so that listing them does not read every PDF.
        for (const name of ["values", "documents", "files"]) request.result.createObjectStore(name);
      };
      request.onsuccess = () => {
        // Safari may drop the connection of an app that was in the background for long.
        request.result.onclose = () => { opening = null; };
        request.result.onversionchange = () => { request.result.close(); opening = null; };
        resolve(request.result);
      };
      request.onerror = () => { opening = null; reject(request.error); };
    });
    return opening;
  }

  /// Runs `body` in one transaction and answers with the result of the request it returns,
  /// once everything is really stored.
  async function transact(names, mode, body) {
    const db = await database();
    return new Promise((resolve, reject) => {
      const transaction = db.transaction(names, mode);
      const request = body(...[names].flat().map((name) => transaction.objectStore(name)));
      transaction.oncomplete = () => resolve(request?.result);
      transaction.onabort = transaction.onerror = () => reject(transaction.error);
    });
  }

  const local = {
    /// One key, or null for everything, as in the extension API.
    async get(key) {
      if (key !== null) {
        const value = await transact("values", "readonly", (values) => values.get(key));
        return value === undefined ? {} : { [key]: value };
      }
      const all = {};
      await transact("values", "readonly", (values) => {
        const cursor = values.openCursor();
        cursor.onsuccess = () => {
          if (!cursor.result) return;
          all[cursor.result.key] = cursor.result.value;
          cursor.result.continue();
        };
      });
      return all;
    },
    async set(items) {
      await transact("values", "readwrite", (values) => {
        for (const [key, value] of Object.entries(items)) values.put(value, key);
      });
    },
    async remove(key) {
      await transact("values", "readwrite", (values) => values.delete(key));
    }
  };

  globalThis.chrome = {
    runtime: {
      getURL: (name) => new URL(name, document.baseURI).href,
      sendMessage: async ({ nativeAction, payload }) =>
        nativeAction && globalThis.highlightBackend({ action: nativeAction, ...payload }),
      onMessage: { addListener() {} }
    },
    storage: { local }
  };
  globalThis.highlightTransact = transact;
})();
