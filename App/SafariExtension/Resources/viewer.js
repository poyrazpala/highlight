import * as pdfjs from "./pdfjs/pdf.min.js";

const asset = (path) => new URL(path, import.meta.url).href;
pdfjs.GlobalWorkerOptions.workerSrc = asset("pdfjs/pdf.worker.min.js");

const $ = (id) => document.getElementById(id);
const pagesEl = $("pages");
const MIN_ZOOM = 0.5;
const MAX_ZOOM = 4;
// Safari on iPad refuses canvases above roughly this many pixels.
const MAX_CANVAS_PIXELS = 16_000_000;

let pdf = null;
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
  entry.el.style.setProperty("--total-scale-factor", viewport.scale);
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
  if (pages.length) $("page-label").textContent = `${currentPage().number} / ${pages.length}`;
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

async function open(source, { url, title }) {
  const token = ++openCount;
  observer.disconnect();
  pages.forEach(clear);
  pages = [];
  pagesEl.replaceChildren();
  pdf?.loadingTask.destroy();
  pdf = null;
  zoom = 1;
  $("page-label").textContent = "";
  $("title").textContent = document.title = title;
  showMessage("PDF yükleniyor…");

  const loaded = await pdfjs.getDocument({
    data: source,
    cMapUrl: asset("pdfjs/cmaps/"),
    cMapPacked: true,
    standardFontDataUrl: asset("pdfjs/standard_fonts/"),
    wasmUrl: asset("pdfjs/wasm/")
  }).promise;
  const loadedPages = await Promise.all(
    Array.from({ length: loaded.numPages }, (_, i) => loaded.getPage(i + 1))
  );
  if (token !== openCount) return;

  pdf = loaded;
  showMessage("");
  pages = loadedPages.map((page, i) => {
    const el = document.createElement("div");
    el.className = "page";
    pagesEl.append(el);
    return { page, el, number: i + 1, generation: 0, rendered: false, task: null };
  });
  pages.forEach(layout);
  window.scrollTo(0, 0);
  window.dispatchEvent(new CustomEvent("highlight:document", { detail: { url, title } }));
  pages.forEach((entry) => observer.observe(entry.el));
  updatePageLabel();
  $("zoom-in").hidden = $("zoom-out").hidden = false;
}

async function openAddress(address) {
  const url = new URL(address);
  if (!/^(https?|file):$/.test(url.protocol)) throw new Error("Unsupported address");
  const original = $("original");
  original.href = address.replace(/#.*$/, "") + "#highlight=off";
  original.hidden = false;

  const name = decodeURIComponent(url.pathname.split("/").pop() || url.hostname);
  $("title").textContent = name;
  showMessage("PDF yükleniyor…");
  const response = await fetch(address, { credentials: "include" });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  await open(new Uint8Array(await response.arrayBuffer()), { url: address, title: name.replace(/\.pdf$/i, "") });
}

$("file-input").addEventListener("change", async (e) => {
  const file = e.target.files[0];
  e.target.value = "";
  if (!file) return;
  $("original").hidden = true;
  try {
    await open(new Uint8Array(await file.arrayBuffer()), {
      // Not a web address: it only identifies the file, so its highlights are found again.
      url: `highlight-file:///${encodeURIComponent(file.name)}?size=${file.size}`,
      title: file.name.replace(/\.pdf$/i, "")
    });
  } catch (error) {
    console.error(error);
    showMessage("Bu dosya PDF olarak açılamadı.");
  }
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
  openAddress(file).catch((error) => {
    console.error(error);
    showMessage("PDF indirilemedi. “Orijinali aç” ile açıp Paylaş → “Highlight ile Boya” seçeneğini kullanabilirsin.");
  });
} else {
  showMessage("Boyayarak okumak için sağ üstten bir PDF dosyası aç.");
}
