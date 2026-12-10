const api = typeof browser !== "undefined" ? browser : chrome;

const toggleBtn = document.getElementById("toggle-btn");
const queryInput = document.getElementById("query-input");
const resultBox = document.getElementById("result");

toggleBtn.addEventListener("click", async () => {
  const tabs = await api.tabs.query({ active: true, currentWindow: true });
  if (tabs[0] && tabs[0].id != null) {
    await api.tabs.sendMessage(tabs[0].id, { type: "TOGGLE_TOOLBAR" });
    window.close();
  }
});

queryInput.addEventListener("keydown", (e) => {
  if (e.key === "Enter") {
    const q = queryInput.value.trim();
    if (!q) return;
    api.runtime.sendMessage({ nativeAction: "lookupOnly", payload: { text: q } }, (resp) => {
      if (!resp || !resp.ok || !resp.lookup || !resp.lookup.entries || !resp.lookup.entries.length) {
        resultBox.textContent = "Sözlükte bulunamadı.";
        return;
      }
      const meanings = resp.lookup.entries.flatMap((entry) => entry.meanings || []).slice(0, 5);
      resultBox.textContent = meanings.join(", ");
    });
  }
});
