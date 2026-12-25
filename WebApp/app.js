// The web app around the PDF viewer: the start screen with the PDFs opened before and the
// Kelime Defteri, and what makes it work from the Home Screen without a network.
import { addressOf, closeDocument, currentPageNumber, openFile } from "./viewer.js";

const $ = (id) => document.getElementById(id);
const transact = globalThis.highlightTransact;
const storage = chrome.storage.local;

/// The address of the open PDF, as its highlights are stored under; "" at the start screen.
let shown = "";

let noticeTimer = 0;
function notify(text) {
  $("notice").textContent = text;
  $("notice").hidden = false;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { $("notice").hidden = true; }, 5000);
}

function element(tag, properties, ...children) {
  const el = Object.assign(document.createElement(tag), properties);
  el.append(...children);
  return el;
}

function deleteButton(label, action) {
  const button = element("button", { type: "button", className: "delete", textContent: "Sil" });
  button.setAttribute("aria-label", `${label}: sil`);
  button.addEventListener("click", () => action().catch((error) => {
    console.error(error);
    notify("Silinemedi. Tekrar dene.");
  }));
  return button;
}

// MARK: PDFs opened before

async function storedDocuments() {
  const documents = await transact("documents", "readonly", (store) => store.getAll());
  return documents.sort((a, b) => b.opened - a.opened);
}

/// Keeps the PDF for the next time; one kept before only moves to the top.
async function keep(file) {
  const key = addressOf(file);
  const known = await transact("documents", "readonly", (store) => store.get(key));
  const bytes = known ? null : await file.arrayBuffer();
  await transact(["documents", "files"], "readwrite", (documents, files) => {
    if (bytes) files.put(bytes, key);
    documents.put({ page: 1, ...known, name: file.name, size: file.size, opened: Date.now() }, key);
  });
}

async function rememberPage() {
  const [key, page] = [shown, currentPageNumber()];
  if (!key || !page) return;
  await transact("documents", "readwrite", (documents) => {
    const request = documents.get(key);
    request.onsuccess = () => {
      if (request.result && request.result.page !== page) documents.put({ ...request.result, page }, key);
    };
  });
}

async function reopen(entry) {
  const bytes = await transact("files", "readonly", (files) => files.get(addressOf(entry)));
  if (!bytes) return notify("Bu PDF artık cihazda yok. Yeniden seçerek aç.");
  await openFile(new File([bytes], entry.name, { type: "application/pdf" }), entry.page);
}

async function forget(entry) {
  await transact(["documents", "files"], "readwrite", (documents, files) => {
    documents.delete(addressOf(entry));
    files.delete(addressOf(entry));
  });
  await showDocuments();
}

async function showDocuments() {
  const documents = await storedDocuments();
  $("documents").hidden = documents.length === 0;
  $("documents").querySelector("ul").replaceChildren(...documents.map((entry) => {
    const name = entry.name.replace(/\.pdf$/i, "");
    const button = element("button", { type: "button", className: "open-document" }, name,
      element("small", { textContent: `Sayfa ${entry.page}` }));
    button.addEventListener("click", () => reopen(entry).catch((error) => {
      console.error(error);
      notify("PDF açılamadı. Yeniden seçerek dene.");
    }));
    return element("li", { className: "row" }, button, deleteButton(name, () => forget(entry)));
  }));
}

// MARK: Kelime Defteri

let words = [];

async function loadWords() {
  const stored = await storage.get(null);
  words = Object.entries(stored)
    .flatMap(([key, value]) => (key.startsWith("highlights:") ? value : []))
    .sort((a, b) => b.createdAt - a.createdAt);
}

async function deleteWord({ id, documentID }) {
  await chrome.runtime.sendMessage({ nativeAction: "deleteHighlight", payload: { id, documentID } });
  // Where it was on the page, which content.js stores.
  const key = "anchors:" + documentID;
  const { [id]: _gone, ...others } = (await storage.get(key))[key] || {};
  if (Object.keys(others).length) await storage.set({ [key]: others });
  else await storage.remove(key);
  await showWords();
}

function drawWords() {
  const wanted = $("word-search").value.trim().toLocaleLowerCase("tr");
  const found = words.filter(({ extractedText, turkishSummary }) =>
    `${extractedText.toLowerCase()} ${turkishSummary.toLocaleLowerCase("tr")}`.includes(wanted));
  $("words").querySelector("ul").replaceChildren(...found.map((word) => {
    const english = element("b", { textContent: word.extractedText, lang: "en" });
    const text = element("div", {}, english, ` – ${word.turkishSummary || "Sözlükte bulunamadı"}`,
      element("small", { textContent: word.sourceTitle }));
    return element("li", { className: "row" }, text, deleteButton(word.extractedText, () => deleteWord(word)));
  }));
  $("word-count").textContent = words.length || "";
  $("word-search").hidden = words.length === 0;
  $("no-words").hidden = found.length > 0;
  $("no-words").textContent = words.length ? "Aramana uyan kelime yok." : "Boyadığın kelimeler burada toplanır.";
}

async function showWords() {
  await loadWords();
  drawWords();
}

// MARK: Start screen and open PDF

async function showStart() {
  document.body.classList.add("at-start");
  $("title").textContent = document.title = "Highlight";
  window.scrollTo(0, 0);
  try {
    await Promise.all([showDocuments(), showWords()]);
  } catch (error) {
    console.error(error);
    notify("Kayıtlı PDF'ler ve kelimeler okunamadı.");
  }
}

$("back").addEventListener("click", () => {
  // Not waited for: a PDF picked meanwhile must not be closed in its place.
  rememberPage().catch(console.error);
  shown = "";
  closeDocument();
  showStart();
});

window.addEventListener("highlight:opening", () => {
  shown = "";
  document.body.classList.remove("at-start");
});
window.addEventListener("highlight:document", async ({ detail: { url, file } }) => {
  shown = url;
  try {
    await keep(file);
    // Asks the browser not to clear the storage when the device runs low.
    await navigator.storage?.persist?.();
  } catch (error) {
    console.error(error);
    notify("PDF açıldı ama saklanamadı. Bir dahaki sefere yeniden seçmen gerekir.");
  }
});

let pageTimer = 0;
window.addEventListener("scroll", () => {
  clearTimeout(pageTimer);
  pageTimer = setTimeout(() => rememberPage().catch(console.error), 400);
}, { passive: true });

$("word-search").addEventListener("input", drawWords);

const scriptAddress = new URL("highlight.user.js", document.baseURI).href;
$("script-address").textContent = scriptAddress;
$("copy").addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(scriptAddress);
    notify("Adres kopyalandı. Safari'de adres çubuğuna yapıştır.");
  } catch (_error) {
    notify("Kopyalanamadı. Adrese basılı tutup kopyala.");
  }
});

// Safari says whether the app was opened from the Home Screen; a Mac, without touch, has none.
$("install").hidden = navigator.standalone !== false || navigator.maxTouchPoints === 0;

showStart();
navigator.serviceWorker?.register("sw.js").catch(console.error);
