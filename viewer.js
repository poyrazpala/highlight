import * as pdfjs from "./pdfjs/pdf.min.js";

const asset = (path) => new URL(path, import.meta.url).href;
pdfjs.GlobalWorkerOptions.workerSrc = asset("pdfjs/pdf.worker.min.js");

const $ = (id) => document.getElementById(id);
const pagesEl = $("pages");
const MIN_ZOOM = 0.5;
const MAX_ZOOM = 4;
// Safari on iPad refuses canvases above roughly this many pixels.
const MAX_CANVAS_PIXELS = 16_000_000;

/// The PDF being loaded or shown.
let loading = null;
let pageCount = 0;
/// The pages that could be read: {page, el, number, viewport, …}.
let pages = [];
let zoom = 1;
let openCount = 0;

function showMessage(text) {
  $("message").textContent = text;
}

/// Scale that fits a page to the window, leaving room for the toolbar beside it.
function scaleFor(baseViewport) {
  const available = Math.min(document.documentElement.clientWidth - 24, 1000);
  return (available / baseViewport.width) * zoom;
}

function layout(entry) {
  const viewport = entry.page.getViewport({ scale: scaleFor(entry.page.getViewport({ scale: 1 })) });
  entry.viewport = viewport;
  entry.el.style.width = `${viewport.width}px`;
  entry.el.style.height = `${viewport.height}px`;
  // Large drawings are measured in units bigger than a point.
  entry.el.style.setProperty("--total-scale-factor", viewport.scale * viewport.userUnit);
}

function clear(entry) {
  entry.generation++;
  entry.task?.cancel();
  entry.task = null;
  entry.rendered = false;
  // Zero-sizing hands the bitmap back right away; iPad Safari has a small canvas budget.
  entry.el.querySelectorAll("canvas").forEach((c) => { c.width = c.height = 0; });
  entry.el.replaceChildren();
}

async function render(entry) {
  if (entry.rendered) return;
  entry.rendered = true;
  const generation = ++entry.generation;
  const { page, viewport, el } = entry;

  const canvas = document.createElement("canvas");
  const wanted = window.devicePixelRatio || 1;
  const ratio = Math.min(wanted, Math.sqrt(MAX_CANVAS_PIXELS / (viewport.width * viewport.height)));
  canvas.width = Math.floor(viewport.width * ratio);
  canvas.height = Math.floor(viewport.height * ratio);
  const text = document.createElement("div");
  text.className = "textLayer";
  text.dataset.hlScope = `page-${entry.number}`;
  el.replaceChildren(canvas, text);

  try {
    entry.task = page.render({ canvas, viewport, transform: [ratio, 0, 0, ratio, 0, 0] });
    const layer = new pdfjs.TextLayer({
      textContentSource: await page.getTextContent(),
      container: text,
      viewport
    });
    await layer.render();
    if (generation !== entry.generation) return;
    window.dispatchEvent(new CustomEvent("highlight:scope-ready", { detail: { scope: text.dataset.hlScope } }));
    await entry.task.promise;
  } catch (error) {
    if (error?.name !== "RenderingCancelledException") console.error(error);
  }
}

const observer = new IntersectionObserver((changes) => {
  for (const change of changes) {
    const entry = pages.find((p) => p.el === change.target);
    if (!entry) continue;
    if (change.isIntersecting) render(entry);
    else if (entry.rendered) clear(entry);
  }
}, { rootMargin: "100% 0px" });

function currentPage() {
  const middle = window.innerHeight / 2;
  return pages.find((p) => p.el.getBoundingClientRect().bottom >= middle) || pages[pages.length - 1];
}

function updatePageLabel() {
  if (pages.length) $("page-label").textContent = `${currentPage().number} / ${pageCount}`;
}

function relayout() {
  if (!pages.length) return;
  const anchor = currentPage();
  const before = anchor.el.getBoundingClientRect();
  const progress = (window.innerHeight / 2 - before.top) / before.height;
  for (const entry of pages) {
    clear(entry);
    layout(entry);
    // Observing again reports the page's visibility afresh, which redraws visible ones.
    observer.unobserve(entry.el);
    observer.observe(entry.el);
  }
  const after = anchor.el.getBoundingClientRect();
  window.scrollBy({ top: after.top + progress * after.height - window.innerHeight / 2, behavior: "instant" });
}

function setZoom(value) {
  zoom = Math.min(Math.max(value, MIN_ZOOM), MAX_ZOOM);
  relayout();
}

/// Asks for the password of a locked PDF; `answer` takes what the reader types.
function askPassword(answer, wrong) {
  const form = $("password");
  const field = form.querySelector("input");
  showMessage(wrong ? "Şifre yanlış. Tekrar dene." : "Bu PDF şifreli. Açmak için şifresini yaz.");
  form.hidden = false;
  field.value = "";
  field.focus();
  form.onsubmit = (e) => {
    e.preventDefault();
    form.hidden = true;
    showMessage("PDF yükleniyor…");
    answer(field.value);
  };
}

/// Puts away the PDF shown or still loading.
function reset() {
  openCount++;
  observer.disconnect();
  pages.forEach(clear);
  pages = [];
  pagesEl.replaceChildren();
  loading?.destroy();
  loading = null;
  zoom = 1;
  $("password").hidden = true;
  $("zoom-in").hidden = $("zoom-out").hidden = true;
  $("page-label").textContent = "";
}

/// Shows the PDF whose bytes `read` delivers, in place of the one shown or still loading.
async function open(read, { url, title, startPage = 1, file }) {
  reset();
  const token = openCount;
  window.dispatchEvent(new CustomEvent("highlight:opening"));
  $("title").textContent = document.title = title;
  showMessage("PDF yükleniyor…");

  let data;
  try {
    data = await read();
  } catch (error) {
    console.error(error);
    if (token === openCount) {
      showMessage("PDF indirilemedi. “Orijinali aç” ile açıp Paylaş → “Highlight ile Boya” seçeneğini kullanabilirsin.");
    }
    return;
  }
  if (token !== openCount) return;

  const task = loading = pdfjs.getDocument({
    data,
    cMapUrl: asset("pdfjs/cmaps/"),
    cMapPacked: true,
    standardFontDataUrl: asset("pdfjs/standard_fonts/"),
    wasmUrl: asset("pdfjs/wasm/")
  });
  task.onPassword = (answer, reason) => askPassword(answer, reason === pdfjs.PasswordResponses.INCORRECT_PASSWORD);

  let loaded = [];
  try {
    const pdf = await task.promise;
    // A damaged page is left out; the others can still be read.
    loaded = await Promise.allSettled(Array.from({ length: pdf.numPages }, (_, i) => pdf.getPage(i + 1)));
  } catch (error) {
    if (token === openCount) console.error(error);
  }
  if (token !== openCount) return;
  pageCount = loaded.length;
  pages = loaded.flatMap(({ value: page }, i) => {
    if (!page) return [];
    const el = document.createElement("div");
    el.className = "page";
    return [{ page, el, number: i + 1, generation: 0, rendered: false, task: null }];
  });
  if (!pages.length) {
    showMessage("Bu dosya PDF olarak açılamadı. Bozuk olabilir ya da bir PDF değildir.");
    return;
  }

  showMessage("");
  pagesEl.append(...pages.map((entry) => entry.el));
  pages.forEach(layout);
  window.scrollTo(0, 0);
  if (startPage > 1) (pages.find((p) => p.number >= startPage) || pages.at(-1)).el.scrollIntoView();
  window.dispatchEvent(new CustomEvent("highlight:document", { detail: { url, title, file } }));
  pages.forEach((entry) => observer.observe(entry.el));
  updatePageLabel();
  $("zoom-in").hidden = $("zoom-out").hidden = false;
}

function fileNameIn(url) {
  const name = url.pathname.split("/").pop();
  try {
    return decodeURIComponent(name) || url.hostname;
  } catch (_err) {
    // A stray percent sign.
    return name;
  }
}

function openAddress(address) {
  let url;
  try {
    url = new URL(address);
  } catch (_err) {
    url = null;
  }
  if (!url || !/^(https?|file):$/.test(url.protocol)) {
    showMessage("Bu adres bir PDF adresi değil.");
    return;
  }
  // Links may name a page: "report.pdf#page=12".
  const startPage = Number(/[#&]page=(\d+)/.exec(url.hash)?.[1]) || 1;
  const bare = address.replace(/#.*$/, "");
  const original = $("original");
  original.href = bare + "#highlight=off";
  original.hidden = false;

  open(async () => {
    const response = await fetch(bare, { credentials: "include" });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    return new Uint8Array(await response.arrayBuffer());
  }, { url: bare, title: fileNameIn(url).replace(/\.pdf$/i, ""), startPage });
}

/// Not a web address: it only identifies the file, so its highlights are found again.
export function addressOf({ name, size }) {
  return `highlight-file:///${encodeURIComponent(name)}?size=${size}`;
}

export function openFile(file, startPage) {
  $("original").hidden = true;
  return open(async () => new Uint8Array(await file.arrayBuffer()), {
    url: addressOf(file),
    title: file.name.replace(/\.pdf$/i, ""),
    startPage,
    file
  });
}

export function closeDocument() {
  reset();
  showMessage("");
  window.dispatchEvent(new CustomEvent("highlight:closed"));
}

/// The number of the page in the middle of the window; 0 while no PDF is open.
export function currentPageNumber() {
  return pages.length ? currentPage().number : 0;
}

// Emptied so that the same file can be picked again, but only when the picker opens: until
// then the chosen file must stay readable.
$("file-input").addEventListener("click", (e) => { e.target.value = ""; });
$("file-input").addEventListener("change", (e) => {
  if (e.target.files[0]) openFile(e.target.files[0]);
});
$("zoom-in").addEventListener("click", () => setZoom(zoom * 1.25));
$("zoom-out").addEventListener("click", () => setZoom(zoom / 1.25));
window.addEventListener("scroll", updatePageLabel, { passive: true });

let lastWidth = document.documentElement.clientWidth;
window.addEventListener("resize", () => {
  // Rotation and Split View change the width; the address bar only changes the height.
  const width = document.documentElement.clientWidth;
  if (width === lastWidth) return;
  lastWidth = width;
  relayout();
});

const file = new URLSearchParams(location.search).get("file");
if (file) {
  openAddress(file);
} else {
  showMessage("Boyayarak okumak için sağ üstten bir PDF dosyası aç.");
}
