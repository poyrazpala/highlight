const api = typeof browser !== "undefined" ? browser : chrome;

api.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (!message || !message.nativeAction) {
    return false;
  }

  const payload = {
    action: message.nativeAction,
    ...(message.payload || {})
  };

  api.runtime.sendNativeMessage("application.id", payload)
    .then((response) => {
      sendResponse(response || { ok: false, error: "Empty native response" });
    })
    .catch((error) => {
      sendResponse({ ok: false, error: String(error && error.message ? error.message : error) });
    });

  return true;
});
