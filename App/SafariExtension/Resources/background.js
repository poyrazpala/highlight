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

/// Opens a PDF in the viewer. The PDF's own address stays in the tab's history, so Back leads
/// from the viewer to it, and opening the viewer again would trap the reader there: a tab that
/// comes to a PDF from that PDF's viewer goes one step further back instead.
async function openInViewer(tabId, address) {
  const key = `viewer:${tabId}`;
  if ((await api.storage.session.get(key))[key] === address) {
    await api.storage.session.remove(key);
    try {
      await api.tabs.goBack(tabId);
      return;
    } catch (_err) {
      // The PDF was opened in a tab of its own: there is nothing before it.
    }
  }
  await api.storage.session.set({ [key]: address });
  await api.tabs.update(tabId, { url: viewerFor(address) });
}

function viewerFor(address) {
  return api.runtime.getURL("viewer.html") + "?file=" + encodeURIComponent(address);
}

api.tabs.onUpdated.addListener(async (tabId, { url }) => {
  if (!url) return;
  if (isPDFAddress(url)) {
    await openInViewer(tabId, url);
    return;
  }
  const key = `viewer:${tabId}`;
  const shown = (await api.storage.session.get(key))[key];
  if (shown && url !== shown && url !== viewerFor(shown)) await api.storage.session.remove(key);
});
api.tabs.onRemoved.addListener((tabId) => api.storage.session.remove(`viewer:${tabId}`));
