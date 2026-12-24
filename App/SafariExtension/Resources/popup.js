const api = typeof browser !== "undefined" ? browser : chrome;

const toggleBtn = document.getElementById("toggle-btn");
const queryInput = document.getElementById("query-input");
const resultBox = document.getElementById("result");

toggleBtn.addEventListener("click", async () => {
  const tabs = await api.tabs.query({ active: true, currentWindow: true });
  if (tabs[0] && tabs[0].id != null) {
    try {
      await api.tabs.sendMessage(tabs[0].id, { type: "TOGGLE_TOOLBAR" });
      window.close();
    } catch (_err) {
      // The browser's own pages, its extension store, and pages opened before the extension was.
      resultBox.textContent = "Araç çubuğu bu sayfada açık değil. Sayfayı yenile veya bir web sayfası aç.";
    }
  }
});

// On a PDF whose address does not say so (no ".pdf"), this opens that PDF; on any other
// page it opens the viewer with its file picker.
document.getElementById("pdf-btn").addEventListener("click", async () => {
  const [tab] = await api.tabs.query({ active: true, currentWindow: true });
  let query = "";
  if (tab && /^https?:/.test(tab.url || "")) {
    const address = tab.url.replace(/#.*$/, "");
    try {
      const head = await fetch(address, { method: "HEAD", credentials: "include" });
      if ((head.headers.get("content-type") || "").includes("application/pdf")) {
        query = "?file=" + encodeURIComponent(address);
      }
    } catch (_err) {
      // Unreachable from here: fall through to the file picker.
    }
  }
  await api.tabs.create({ url: api.runtime.getURL("viewer.html") + query });
  window.close();
});

queryInput.addEventListener("keydown", async (e) => {
  if (e.key === "Enter") {
    const q = queryInput.value.trim();
    if (!q) return;
    const resp = await api.runtime.sendMessage({ nativeAction: "lookupOnly", payload: { text: q } })
      .catch(() => null);
    if (!resp || !resp.ok || !resp.lookup || !resp.lookup.entries || !resp.lookup.entries.length) {
      resultBox.textContent = "Sözlükte bulunamadı.";
      return;
    }
    const meanings = resp.lookup.entries.flatMap((entry) => entry.meanings || []).slice(0, 5);
    resultBox.textContent = meanings.join(", ");
  }
});
