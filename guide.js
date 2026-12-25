// The address of the userscript, which has to be opened in Safari itself: the app on the Home
// Screen shows its own pages without Safari's extensions.
(() => {
  const $ = (id) => document.getElementById(id);
  const address = new URL("highlight.user.js", document.baseURI).href;
  const inApp = navigator.standalone === true;
  $("script-address").textContent = address;
  $("open-script").hidden = inApp;
  $("copy-script").hidden = !inApp;
  $("copy").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(address);
      $("copied").textContent = "Kopyalandı. Safari'de adres çubuğuna yapıştır.";
    } catch (_error) {
      $("copied").textContent = "Kopyalanamadı. Adrese basılı tutup kopyala.";
    }
  });
})();
