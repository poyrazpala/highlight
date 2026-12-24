const api = typeof browser !== "undefined" ? browser : chrome;

// Safari answers dictionary and storage requests in Swift (SafariWebExtensionHandler).
// The Chrome build has no app behind it and loads ChromeExtension/backend.js first.
function handleNativeAction(payload) {
  return globalThis.highlightBackend
    ? globalThis.highlightBackend(payload)
    : api.runtime.sendNativeMessage("application.id", payload);
}

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  // Chrome reports PDFs by content type; addresses that say so are caught by onUpdated below.
  if (message && message.openPDF && sender.tab) {
    if (!isPDFAddress(message.openPDF)) openInViewer(sender.tab.id, message.openPDF);
    return false;
  }
  if (!message || !message.nativeAction) {
    return false;
  }

  handleNativeAction({ action: message.nativeAction, ...(message.payload || {}) })
    .then((response) => {
      sendResponse(response || { ok: false, error: "Empty native response" });
    })
    .catch((error) => {
      sendResponse({ ok: false, error: String(error && error.message ? error.message : error) });
    });

  return true;
});

// Safari does not run content scripts in its own PDF viewer, so web PDFs open in the
// extension's viewer, where the toolbar works. The "#highlight=off" suffix is how that
// viewer's "Orijinali aç" link asks for the untouched PDF.
function isPDFAddress(address) {
  let url;
  try {
    url = new URL(address);
  } catch (_err) {
    return false;
  }
  if (!/^https?:$/.test(url.protocol) || url.hash === "#highlight=off") return false;
  const isArxiv = /(^|\.)arxiv\.org$/.test(url.hostname) && url.pathname.startsWith("/pdf/");
  return isArxiv || /\.pdf$/i.test(url.pathname);
}

function openInViewer(tabId, address) {
  const viewer = api.runtime.getURL("viewer.html") + "?file=" + encodeURIComponent(address);
  api.tabs.update(tabId, { url: viewer });
}

api.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.url && isPDFAddress(changeInfo.url)) openInViewer(tabId, changeInfo.url);
});
