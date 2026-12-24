(() => {
  if (window.__highlightFloatingToolbarLoaded) return;
  window.__highlightFloatingToolbarLoaded = true;

  const api = typeof browser !== "undefined" ? browser : chrome;

  // Chrome does run content scripts beside its PDF viewer, but the text is out of reach there.
  if (document.contentType === "application/pdf") {
    if (location.hash !== "#highlight=off") api.runtime.sendMessage({ openPDF: location.href });
    return;
  }

  // The bundled PDF viewer loads this same script as an extension page. It announces the
  // open document (and every page it renders) through window events.
  const isViewer = location.protocol.endsWith("-extension:");

  const COLORS = {
    yellow: { hex: "#FFD640", rgba: "rgba(255, 214, 64, 0.38)", label: "Sarı" },
    green:  { hex: "#6BD173", rgba: "rgba(107, 209, 115, 0.38)", label: "Yeşil" },
    blue:   { hex: "#5CA3FF", rgba: "rgba(92, 163, 255, 0.38)", label: "Mavi" },
    pink:   { hex: "#FF73AD", rgba: "rgba(255, 115, 173, 0.38)", label: "Pembe" }
  };

  const state = {
    visible: true,
    collapsed: false,
    painting: false,
    dockRight: true,
    offsetY: 0,
    activeColor: "yellow",
    documentID: "",
    pageURL: isViewer ? "" : location.href,
    pageTitle: isViewer ? "" : null,
    highlights: [],
    anchors: {},
    selected: null,
    selectedLookup: null,
    anchorRect: null,
    drawerOpen: false
  };

  // Inject minimal page highlight mark CSS
  const pageStyle = document.createElement("style");
  pageStyle.textContent = `
    mark[data-hl-id] {
      border-radius: 3px;
      margin: 0 !important;
      padding: 0 !important;
      color: inherit !important;
      cursor: pointer;
      box-decoration-break: clone;
      -webkit-box-decoration-break: clone;
    }
  `;
  (document.head || document.documentElement).appendChild(pageStyle);

  // Host & Shadow DOM
  const host = document.createElement("div");
  host.id = "highlight-safari-root";
  host.style.cssText = "position:fixed;inset:0;z-index:2147483646;pointer-events:none;";
  document.documentElement.appendChild(host);
  // Read aloud, and hyphenated, as Turkish on an English page.
  host.lang = "tr";
  const shadow = host.attachShadow({ mode: "open" });

  shadow.innerHTML = `
    <style>
      :host { all: initial; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; }
      * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
      canvas#paint-layer {
        position: fixed;
        inset: 0;
        width: 100vw;
        height: 100vh;
        pointer-events: none;
        touch-action: auto;
      }
      canvas#paint-layer.active {
        pointer-events: auto;
        touch-action: none;
        cursor: crosshair;
      }
      .rail-wrap {
        position: fixed;
        top: 50%;
        transform: translateY(-50%);
        pointer-events: auto;
        z-index: 10;
        user-select: none;
        -webkit-user-select: none;
      }
      .rail-wrap.right { right: 10px; }
      .rail-wrap.left { left: 10px; }
      .rail-wrap.collapsed.right { right: 0; }
      .rail-wrap.collapsed.left { left: 0; }

      .rail {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 9px;
        padding: 10px 7px;
        border-radius: 999px;
        background: rgba(250, 250, 252, 0.86);
        backdrop-filter: blur(22px) saturate(180%);
        -webkit-backdrop-filter: blur(22px) saturate(180%);
        border: 1px solid rgba(0,0,0,0.1);
        box-shadow: 0 10px 28px rgba(0,0,0,0.18);
        color: #1d1d1f;
      }
      @media (prefers-color-scheme: dark) {
        .rail, .popover, .drawer, .tab-pill {
          background: rgba(34, 34, 38, 0.88) !important;
          color: #f5f5f7 !important;
          border-color: rgba(255,255,255,0.14) !important;
        }
        .muted { color: #a1a1a6 !important; }
        .sense-head b { color: #f5f5f7 !important; }
        .divider { background: rgba(255,255,255,0.15) !important; }
        .icon-btn { background: rgba(255,255,255,0.1) !important; color: #f5f5f7 !important; }
      }
      .paint-btn {
        width: 42px;
        height: 42px;
        border-radius: 13px;
        border: none;
        background: rgba(120,120,128,0.16);
        color: inherit;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 2px;
        font-size: 9px;
        font-weight: 700;
        cursor: pointer;
      }
      .paint-btn.on {
        color: #1c1c1e !important;
      }
      .divider {
        width: 24px;
        height: 1px;
        background: rgba(0,0,0,0.12);
      }
      .dot {
        width: 24px;
        height: 24px;
        border-radius: 50%;
        border: 2px solid transparent;
        cursor: pointer;
        padding: 0;
        transition: transform 0.14s ease;
      }
      .dot.selected {
        border-color: currentColor;
        transform: scale(1.1);
      }
      .icon-btn {
        position: relative;
        width: 36px;
        height: 36px;
        border-radius: 50%;
        border: none;
        background: rgba(120,120,128,0.16);
        color: inherit;
        display: flex;
        align-items: center;
        justify-content: center;
        cursor: pointer;
        font-size: 15px;
      }
      .badge {
        position: absolute;
        top: -3px;
        right: -4px;
        min-width: 16px;
        height: 16px;
        padding: 0 4px;
        border-radius: 999px;
        background: #007AFF;
        color: #fff;
        font-size: 9px;
        font-weight: 700;
        display: flex;
        align-items: center;
        justify-content: center;
      }
      .collapse-btn {
        border: none;
        background: transparent;
        color: inherit;
        opacity: 0.6;
        font-size: 14px;
        cursor: pointer;
        padding: 2px 6px;
      }
      .tab-pill {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 6px;
        padding: 12px 8px;
        background: rgba(250, 250, 252, 0.9);
        backdrop-filter: blur(18px);
        -webkit-backdrop-filter: blur(18px);
        border: 1px solid rgba(0,0,0,0.12);
        box-shadow: 0 4px 14px rgba(0,0,0,0.16);
        cursor: pointer;
      }
      .rail-wrap.right .tab-pill { border-radius: 14px 0 0 14px; border-right: none; }
      .rail-wrap.left .tab-pill { border-radius: 0 14px 14px 0; border-left: none; }

      .popover {
        position: fixed;
        width: 300px;
        max-width: calc(100vw - 24px);
        padding: 14px;
        border-radius: 18px;
        background: rgba(252, 252, 254, 0.94);
        backdrop-filter: blur(24px) saturate(180%);
        -webkit-backdrop-filter: blur(24px) saturate(180%);
        border: 1px solid rgba(0,0,0,0.1);
        box-shadow: 0 14px 36px rgba(0,0,0,0.22);
        color: #1d1d1f;
        pointer-events: auto;
        z-index: 20;
      }
      @media (max-width: 600px) {
        .popover {
          left: 12px !important;
          right: 12px !important;
          bottom: 16px !important;
          top: auto !important;
          width: auto !important;
        }
      }
      .pop-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 8px; }
      .pop-title { font-size: 16px; font-weight: 700; line-height: 1.25; }
      .pop-sub { font-size: 10px; font-weight: 600; letter-spacing: 0.4px; margin-top: 2px; }
      .muted { color: #6e6e73; }
      .close-x {
        border: none; background: rgba(120,120,128,0.18); color: inherit;
        width: 24px; height: 24px; border-radius: 50%; cursor: pointer; font-weight: 700;
      }
      .meanings {
        margin-top: 8px;
        padding-top: 8px;
        border-top: 1px solid rgba(120,120,128,0.2);
        max-height: 170px;
        overflow-y: auto;
        font-size: 13px;
        line-height: 1.45;
      }
      .sense + .sense { margin-top: 8px; }
      .sense-head { font-size: 12px; }
      .sense-head b { color: #1d1d1f; }
      .ipa { margin-left: 4px; }
      .foot {
        margin-top: 10px;
        padding-top: 9px;
        border-top: 1px solid rgba(120,120,128,0.2);
        display: flex;
        align-items: center;
        justify-content: space-between;
      }
      .foot-dots { display: flex; gap: 8px; }
      .trash-btn {
        border: none; background: rgba(255,59,48,0.14); color: #ff3b30;
        padding: 5px 10px; border-radius: 8px; font-size: 12px; font-weight: 600; cursor: pointer;
      }
      .drawer {
        position: fixed;
        right: 68px;
        top: 50%;
        transform: translateY(-50%);
        width: 300px;
        max-width: calc(100vw - 82px);
        max-height: 70vh;
        display: flex;
        flex-direction: column;
        padding: 14px;
        border-radius: 18px;
        background: rgba(252, 252, 254, 0.94);
        backdrop-filter: blur(24px);
        -webkit-backdrop-filter: blur(24px);
        border: 1px solid rgba(0,0,0,0.1);
        box-shadow: 0 14px 36px rgba(0,0,0,0.22);
        pointer-events: auto;
        z-index: 19;
      }
      .drawer-list { overflow-y: auto; margin-top: 8px; display: flex; flex-direction: column; gap: 8px; }
      .vocab-item {
        display: flex; gap: 8px; align-items: flex-start; padding: 7px;
        border-radius: 10px; background: rgba(120,120,128,0.1); cursor: pointer;
      }
      .vocab-bar { width: 4px; align-self: stretch; border-radius: 4px; flex-shrink: 0; }
      .vocab-word { font-size: 13px; font-weight: 600; }
      .vocab-tr { font-size: 12px; margin-top: 2px; }
    </style>
    <canvas id="paint-layer"></canvas>
    <div id="ui-root"></div>
  `;

  const canvas = shadow.getElementById("paint-layer");
  const ctx = canvas.getContext("2d");
  const uiRoot = shadow.getElementById("ui-root");

  function resizeCanvas() {
    const dpr = window.devicePixelRatio || 1;
    canvas.width = Math.floor(window.innerWidth * dpr);
    canvas.height = Math.floor(window.innerHeight * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }
  resizeCanvas();
  window.addEventListener("resize", resizeCanvas);

  async function sendNative(nativeAction, payload) {
    try {
      const resp = await api.runtime.sendMessage({ nativeAction, payload });
      return resp || { ok: false };
    } catch (_err) {
      return { ok: false };
    }
  }

  function currentURL() {
    return isViewer ? state.pageURL : location.href;
  }

  // MARK: Pointer input

  /// The pointer being followed: {id, type, points, tapOnly}, or null.
  let stroke = null;
  /// Fingers scrolling the page while the pen is on: {x, y, scroller}, or null.
  let pan = null;
  /// Once the Pencil has painted, fingers scroll and tap but no longer paint.
  let pencilSeen = false;

  // Apple Pencil contacts are also reported as touches; only fingers count as gestures.
  function fingersOf(touchList) {
    return Array.from(touchList).filter((t) => t.touchType !== "stylus");
  }

  function centerOf(touches) {
    const total = touches.reduce((sum, t) => ({ x: sum.x + t.clientX, y: sum.y + t.clientY }), { x: 0, y: 0 });
    return { x: total.x / touches.length, y: total.y / touches.length };
  }

  /// Runs `body` with the overlay out of the way so hit testing reaches the page.
  function withOverlayHidden(body) {
    host.style.display = "none";
    try {
      return body();
    } finally {
      host.style.display = "";
    }
  }

  function scrollerAt(x, y) {
    let el = withOverlayHidden(() => document.elementFromPoint(x, y));
    while (el && el !== document.body && el !== document.documentElement) {
      const style = getComputedStyle(el);
      const scrollsY = /(auto|scroll)/.test(style.overflowY) && el.scrollHeight > el.clientHeight;
      const scrollsX = /(auto|scroll)/.test(style.overflowX) && el.scrollWidth > el.clientWidth;
      if (scrollsY || scrollsX) return el;
      el = el.parentElement;
    }
    return document.scrollingElement || document.documentElement;
  }

  // The canvas covers the page while the pen is on, so scrolling is done by hand:
  // with two fingers, or with one when the Pencil is what paints.
  canvas.addEventListener("touchstart", (e) => {
    const fingers = fingersOf(e.touches);
    if (fingers.length < (pencilSeen ? 1 : 2) || (stroke && stroke.type === "pen")) return;
    if (fingers.length >= 2) cancelStroke();
    const center = centerOf(fingers);
    pan = { ...center, scroller: scrollerAt(center.x, center.y) };
  }, { passive: true });

  canvas.addEventListener("touchmove", (e) => {
    e.preventDefault();
    const fingers = fingersOf(e.touches);
    if (!pan || !fingers.length) return;
    const center = centerOf(fingers);
    pan.scroller.scrollBy({ left: pan.x - center.x, top: pan.y - center.y, behavior: "instant" });
    Object.assign(pan, center);
  }, { passive: false });

  const endTouch = (e) => {
    // Keep scrolling until every finger is up, so the last one to leave does not paint.
    const fingers = fingersOf(e.touches);
    if (!fingers.length) pan = null;
    else if (pan) Object.assign(pan, centerOf(fingers));
  };
  canvas.addEventListener("touchend", endTouch, { passive: true });
  canvas.addEventListener("touchcancel", endTouch, { passive: true });

  canvas.addEventListener("pointerdown", (e) => {
    if (!state.painting || e.button > 0) return;
    const isPencil = e.pointerType === "pen";
    // The Pencil takes over from a resting palm; any other second pointer is ignored.
    if (stroke && (!isPencil || stroke.type === "pen")) return;
    if (e.pointerType === "touch" && pan) return;
    cancelStroke();
    if (isPencil) {
      pencilSeen = true;
      pan = null;
    }

    stroke = {
      id: e.pointerId,
      type: e.pointerType,
      points: [{ x: e.clientX, y: e.clientY }],
      tapOnly: e.pointerType === "touch" && pencilSeen
    };
    if (state.selected || state.drawerOpen) {
      state.selected = null;
      state.drawerOpen = false;
      renderUI();
    }
    // Keep receiving the stroke when it slides under the toolbar.
    try { canvas.setPointerCapture(e.pointerId); } catch (_err) { /* pointer already gone */ }
    drawLiveStroke();
    e.preventDefault();
  });

  canvas.addEventListener("pointermove", (e) => {
    if (!stroke || e.pointerId !== stroke.id) return;
    // The mouse button was released where the page could not see it.
    if (e.pointerType === "mouse" && !(e.buttons & 1)) return cancelStroke();
    const last = stroke.points[stroke.points.length - 1];
    const dx = e.clientX - last.x;
    const dy = e.clientY - last.y;
    if (dx * dx + dy * dy >= 3) {
      stroke.points.push({ x: e.clientX, y: e.clientY });
      drawLiveStroke();
    }
    e.preventDefault();
  });

  canvas.addEventListener("pointerup", async (e) => {
    if (!stroke || e.pointerId !== stroke.id) return;
    const { points, tapOnly } = stroke;
    points.push({ x: e.clientX, y: e.clientY });
    cancelStroke();
    await processPaintedStroke(points, { tapOnly });
  });

  canvas.addEventListener("pointercancel", (e) => {
    if (stroke && e.pointerId === stroke.id) cancelStroke();
  });

  function cancelStroke() {
    stroke = null;
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
  }

  function drawLiveStroke() {
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
    if (!stroke || stroke.tapOnly) return;
    const strokePoints = stroke.points;
    const col = COLORS[state.activeColor] || COLORS.yellow;
    ctx.save();
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.lineWidth = 20;
    ctx.strokeStyle = col.rgba;
    ctx.fillStyle = col.rgba;

    if (strokePoints.length === 1) {
      ctx.beginPath();
      ctx.arc(strokePoints[0].x, strokePoints[0].y, 10, 0, Math.PI * 2);
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.moveTo(strokePoints[0].x, strokePoints[0].y);
      for (let i = 1; i < strokePoints.length - 1; i++) {
        const cur = strokePoints[i];
        const next = strokePoints[i + 1];
        ctx.quadraticCurveTo(cur.x, cur.y, (cur.x + next.x) / 2, (cur.y + next.y) / 2);
      }
      const last = strokePoints[strokePoints.length - 1];
      ctx.lineTo(last.x, last.y);
      ctx.stroke();
    }
    ctx.restore();
  }

  function samplePolyline(points, step = 6) {
    if (points.length <= 1) return points;
    const out = [points[0]];
    let acc = 0;
    for (let i = 1; i < points.length; i++) {
      const a = points[i - 1];
      const b = points[i];
      const seg = Math.hypot(b.x - a.x, b.y - a.y);
      if (seg === 0) continue;
      let dist = step - acc;
      while (dist <= seg) {
        const t = dist / seg;
        out.push({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
        dist += step;
      }
      acc = (seg + acc) % step;
    }
    out.push(points[points.length - 1]);
    return out;
  }

  function caretRangeAt(x, y) {
    if (document.caretRangeFromPoint) {
      return document.caretRangeFromPoint(x, y);
    }
    if (document.caretPositionFromPoint) {
      const pos = document.caretPositionFromPoint(x, y);
      if (pos && pos.offsetNode) {
        const r = document.createRange();
        r.setStart(pos.offsetNode, pos.offset);
        r.collapse(true);
        return r;
      }
    }
    return null;
  }

  // Hyphens separate words here, so "generated" can be painted on its own in "AI-generated";
  // phraseFrom() puts them back. Soft hyphens (U+00AD) are invisible and belong to the word.
  function isWordChar(ch) {
    return /[\p{L}\p{N}'\u2019\u00AD]/u.test(ch);
  }

  function trimWord(raw) {
    return raw.normalize("NFKC").replace(/\u00AD/g, "").replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, "");
  }

  // A stroke rarely starts and stops exactly at the word's edges, so a neighbour that is
  // only brushed is dropped as long as another word is properly covered.
  const MIN_COVERAGE = 0.4;
  const VERTICAL_SLACK = 10;

  function wordAt(pt) {
    const caret = caretRangeAt(pt.x, pt.y);
    const textNode = caret && caret.startContainer;
    if (!textNode || textNode.nodeType !== Node.TEXT_NODE) return null;
    const text = textNode.nodeValue || "";
    if (!text.trim()) return null;

    // The caret sits between two characters: the painted word is on either side of it.
    const offset = Math.min(Math.max(caret.startOffset, 0), text.length);
    for (const idx of [offset, offset - 1]) {
      if (idx < 0 || idx >= text.length || !isWordChar(text[idx])) continue;
      let start = idx;
      let end = idx + 1;
      while (start > 0 && isWordChar(text[start - 1])) start--;
      while (end < text.length && isWordChar(text[end])) end++;

      const word = trimWord(text.slice(start, end));
      if (!word) continue;
      const range = document.createRange();
      range.setStart(textNode, start);
      range.setEnd(textNode, end);
      for (const rect of range.getClientRects()) {
        if (
          rect.width > 0 && rect.height > 0 &&
          pt.x >= rect.left - 1 && pt.x <= rect.right + 1 &&
          pt.y >= rect.top - VERTICAL_SLACK && pt.y <= rect.bottom + VERTICAL_SLACK
        ) {
          return { word, rect, range, textNode, start, end };
        }
      }
    }
    return null;
  }

  function extractWordsUnderStroke(points) {
    return withOverlayHidden(() => {
      const first = points[0];
      const last = points[points.length - 1];
      if (Math.hypot(last.x - first.x, last.y - first.y) < 10) {
        const el = document.elementFromPoint(first.x, first.y);
        const mark = el && el.closest ? el.closest("mark[data-hl-id]") : null;
        if (mark) {
          return {
            existingId: mark.getAttribute("data-hl-id"),
            anchor: mark.getBoundingClientRect(),
            hits: []
          };
        }
      }

      const found = [];
      const step = 4;
      for (const pt of samplePolyline(points, step)) {
        const hit = wordAt(pt);
        if (!hit) continue;
        let entry = found.find((h) => h.textNode === hit.textNode && h.start === hit.start);
        if (!entry) {
          entry = { ...hit, minX: pt.x, maxX: pt.x };
          found.push(entry);
        }
        entry.minX = Math.min(entry.minX, pt.x);
        entry.maxX = Math.max(entry.maxX, pt.x);
      }
      for (const entry of found) {
        entry.coverage = (entry.maxX - entry.minX + step) / entry.rect.width;
      }

      let hits = found.filter((h) => h.coverage >= MIN_COVERAGE);
      if (!hits.length && found.length) {
        hits = [found.reduce((best, h) => (h.coverage > best.coverage ? h : best))];
      }
      hits.sort((a, b) => {
        if (Math.abs(a.rect.top - b.rect.top) > Math.min(a.rect.height, b.rect.height) * 0.5) {
          return a.rect.top - b.rect.top;
        }
        return a.rect.left - b.rect.left;
      });
      return { existingId: null, hits };
    });
  }

  /// Joins painted words into the text to look up.
  function phraseFrom(hits) {
    return hits.reduce((phrase, hit, i) => {
      if (i === 0) return hit.word;
      const prev = hits[i - 1];
      const rest = prev.textNode.nodeValue.slice(prev.end);
      if (prev.textNode === hit.textNode) {
        // Both halves of "well-known" were painted.
        const joined = /^[-\u2010\u2011]$/.test(rest.slice(0, hit.start - prev.end));
        return phrase + (joined ? "-" : " ") + hit.word;
      }
      const onNextLine = hit.rect.top > prev.rect.top + prev.rect.height * 0.5;
      // "trans-" at the end of a PDF line and "lation" on the next.
      if (onNextLine && /^[-\u2010\u2011]\s*$/.test(rest)) return phrase + hit.word;
      // One word split by markup, such as a drop cap.
      const touching = !onNextLine && !rest && hit.start === 0 && hit.rect.left - prev.rect.right < 1;
      return phrase + (touching ? "" : " ") + hit.word;
    }, "").trim();
  }

  // MARK: Anchors — how a highlight finds its words again after a reload or PDF re-render

  const CONTEXT_LENGTH = 24;

  function scopeOf(node) {
    const el = node.parentElement && node.parentElement.closest("[data-hl-scope]");
    return el ? { root: el, name: el.getAttribute("data-hl-scope") } : { root: document.body, name: "" };
  }

  function textIndex(root) {
    const nodes = [];
    let text = "";
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
      acceptNode: (n) => n.parentElement && n.parentElement.closest("script,style,noscript,textarea")
        ? NodeFilter.FILTER_REJECT
        : NodeFilter.FILTER_ACCEPT
    });
    while (walker.nextNode()) {
      nodes.push({ node: walker.currentNode, start: text.length });
      text += walker.currentNode.nodeValue;
    }
    return { nodes, text };
  }

  function anchorsFor(hits) {
    const cache = new Map();
    return hits.map((hit) => {
      const { root, name } = scopeOf(hit.textNode);
      if (!cache.has(root)) cache.set(root, textIndex(root));
      const { nodes, text } = cache.get(root);
      const at = nodes.find((n) => n.node === hit.textNode);
      if (!at) return null;
      const start = at.start + hit.start;
      const end = at.start + hit.end;
      return {
        scope: name,
        quote: text.slice(start, end),
        before: text.slice(Math.max(0, start - CONTEXT_LENGTH), start),
        after: text.slice(end, end + CONTEXT_LENGTH)
      };
    }).filter(Boolean);
  }

  function locate(anchor, { text }) {
    let best = -1;
    let bestScore = -1;
    for (let i = text.indexOf(anchor.quote); i !== -1; i = text.indexOf(anchor.quote, i + 1)) {
      let score = 0;
      while (
        score < anchor.before.length &&
        text[i - 1 - score] === anchor.before[anchor.before.length - 1 - score]
      ) score++;
      const end = i + anchor.quote.length;
      let k = 0;
      while (k < anchor.after.length && text[end + k] === anchor.after[k]) k++;
      if (score + k > bestScore) {
        bestScore = score + k;
        best = i;
      }
    }
    // Skip words whose surroundings changed rather than marking an unrelated occurrence.
    const needed = Math.min(8, anchor.before.length + anchor.after.length);
    return bestScore >= needed ? best : -1;
  }

  function restoreMarks(scopeName) {
    const root = scopeName
      ? document.querySelector(`[data-hl-scope="${CSS.escape(scopeName)}"]`)
      : document.body;
    if (!root) return;
    for (const highlight of state.highlights) {
      if (root.querySelector(`mark[data-hl-id="${CSS.escape(highlight.id)}"]`)) continue;
      for (const anchor of state.anchors[highlight.id] || []) {
        if (anchor.scope !== scopeName) continue;
        const index = textIndex(root);
        const start = locate(anchor, index);
        if (start < 0) continue;
        const holder = index.nodes.findLast((n) => n.start <= start);
        const from = start - holder.start;
        if (from + anchor.quote.length > holder.node.nodeValue.length) continue;
        const range = document.createRange();
        range.setStart(holder.node, from);
        range.setEnd(holder.node, from + anchor.quote.length);
        wrapHitsWithMark([{ range }], highlight.id, highlight.color);
      }
    }
  }

  function anchorsKey() {
    return "anchors:" + state.documentID;
  }

  async function loadAnchors() {
    try {
      const key = anchorsKey();
      state.anchors = (await api.storage.local.get(key))[key] || {};
    } catch (_err) {
      state.anchors = {};
    }
  }

  async function saveAnchors() {
    try {
      await api.storage.local.set({ [anchorsKey()]: state.anchors });
    } catch (_err) {
      // The highlight itself is stored natively; only its position on the page is lost.
    }
  }

  function wrapHitsWithMark(hits, highlightId, colorKey) {
    const col = COLORS[colorKey] || COLORS.yellow;
    // Wrap in reverse document order so offsets in the same text node stay valid
    for (let i = hits.length - 1; i >= 0; i--) {
      try {
        const mark = document.createElement("mark");
        mark.setAttribute("data-hl-id", highlightId);
        mark.style.backgroundColor = col.rgba;
        hits[i].range.surroundContents(mark);
        mark.addEventListener("click", (ev) => {
          ev.stopPropagation();
          openExistingHighlight(highlightId, mark.getBoundingClientRect());
        });
      } catch (_e) {
        // Cross-node boundary fallback: safe to skip DOM wrap while keeping lookup & vocabulary save
      }
    }
  }

  async function openExistingHighlight(id, rect) {
    const item = state.highlights.find((h) => h.id === id);
    if (!item) return;
    const resp = await sendNative("lookupOnly", { text: item.lookupTerm || item.extractedText });
    state.selected = item;
    state.selectedLookup = resp && resp.ok ? resp.lookup : null;
    state.anchorRect = rect;
    renderUI();
  }

  async function processPaintedStroke(points, { tapOnly = false } = {}) {
    const result = extractWordsUnderStroke(points);
    if (result.existingId) {
      await openExistingHighlight(result.existingId, result.anchor);
      return;
    }
    if (tapOnly || !result.hits.length) return;

    const phrase = phraseFrom(result.hits);
    if (!phrase) return;

    const firstRect = result.hits[0].rect;
    const lastRect = result.hits[result.hits.length - 1].rect;
    const unionRect = {
      left: Math.min(firstRect.left, lastRect.left),
      right: Math.max(firstRect.right, lastRect.right),
      top: Math.min(firstRect.top, lastRect.top),
      bottom: Math.max(firstRect.bottom, lastRect.bottom)
    };

    // Read positions before the marks split the text nodes.
    const anchors = anchorsFor(result.hits);
    const resp = await sendNative("paintPhrase", {
      text: phrase,
      color: state.activeColor,
      url: currentURL(),
      title: isViewer ? state.pageTitle : document.title,
      save: true
    });

    const highlight = (resp && resp.ok && resp.highlight) ? resp.highlight : {
      id: "local-" + Date.now(),
      documentID: state.documentID || ("web:" + currentURL()),
      extractedText: phrase,
      lookupTerm: phrase,
      turkishSummary: "",
      color: state.activeColor
    };

    wrapHitsWithMark(result.hits, highlight.id, highlight.color);
    state.highlights.push(highlight);
    state.documentID = state.documentID || highlight.documentID;
    state.anchors[highlight.id] = anchors;
    if (resp && resp.ok) saveAnchors();
    state.selected = highlight;
    state.selectedLookup = (resp && resp.ok) ? resp.lookup : null;
    state.anchorRect = unionRect;
    renderUI();
  }

  async function changeHighlightColor(highlight, newColor) {
    highlight.color = newColor;
    const col = COLORS[newColor] || COLORS.yellow;
    document.querySelectorAll(`mark[data-hl-id="${highlight.id}"]`).forEach((el) => {
      el.style.backgroundColor = col.rgba;
    });
    await sendNative("updateColor", {
      id: highlight.id,
      documentID: highlight.documentID,
      color: newColor
    });
    renderUI();
  }

  async function removeHighlight(highlight) {
    document.querySelectorAll(`mark[data-hl-id="${highlight.id}"]`).forEach((mark) => {
      const parent = mark.parentNode;
      if (parent) {
        parent.replaceChild(document.createTextNode(mark.textContent || ""), mark);
        parent.normalize();
      }
    });
    state.highlights = state.highlights.filter((h) => h.id !== highlight.id);
    delete state.anchors[highlight.id];
    saveAnchors();
    if (state.selected && state.selected.id === highlight.id) {
      state.selected = null;
      state.selectedLookup = null;
    }
    await sendNative("deleteHighlight", {
      id: highlight.id,
      documentID: highlight.documentID
    });
    renderUI();
  }

  function escapeHTML(str) {
    return String(str || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function computePopoverStyle(anchor) {
    if (window.innerWidth <= 600 || !anchor) return "";
    const w = 300;
    const h = 250;
    const midX = (anchor.left + anchor.right) / 2;
    const left = Math.min(Math.max(midX - w / 2, 12), window.innerWidth - w - 12);
    const above = anchor.top - h - 12;
    // The viewer's title bar stays usable while painting, above this overlay.
    const topmost = isViewer ? 68 : 12;
    const top = above >= topmost ? above : Math.min(anchor.bottom + 12, window.innerHeight - h - 12);
    return `left:${Math.round(left)}px;top:${Math.round(top)}px;`;
  }

  /// As a Turkish dictionary names them; HighlightCore's DictionaryEntry has the same list.
  const PARTS_OF_SPEECH = {
    noun: "isim", verb: "fiil", adj: "sıfat", adv: "zarf", prep: "edat", pron: "zamir",
    conj: "bağlaç", det: "belirleyici", num: "sayı", intj: "ünlem", name: "özel ad",
    phrase: "ifade", proverb: "atasözü", particle: "ek sözcük"
  };

  function renderPopoverHTML() {
    const hl = state.selected;
    if (!hl) return "";
    const lk = state.selectedLookup;
    let bodyHTML = "";

    if (lk && Array.isArray(lk.entries) && lk.entries.length > 0) {
      // Every reading of the word, as a printed dictionary lists them.
      const painted = hl.extractedText.trim().toLowerCase();
      bodyHTML = `<div class="meanings">${lk.entries.map(({ pos, headword, normalized, ipa, meanings }) => {
        const label = PARTS_OF_SPEECH[pos] ? `<i>${PARTS_OF_SPEECH[pos]}</i>` : "";
        const word = headword.toLowerCase() === painted ? "" : `<b lang="en">${escapeHTML(headword)}</b>`;
        const sound = ipa ? `<span class="ipa">/${escapeHTML(ipa.replace(/^[/[]+|[/\]]+$/g, ""))}/</span>` : "";
        // "saw" is listed under "see", but the pronunciation is its own.
        const isForm = word && normalized && normalized !== headword.toLowerCase();
        const head = isForm || !word ? [`${label} ${sound}`, word] : [label, `${word} ${sound}`];
        return `<div class="sense">
          <div class="sense-head muted">${head.filter((part) => part.trim()).join(" · ")}</div>
          <div>${escapeHTML((meanings || []).join(", "))}</div>
        </div>`;
      }).join("")}</div>`;
    } else {
      bodyHTML = `<div class="meanings"><div class="muted">Bu kelime çevrimdışı sözlükte bulunamadı. Vurgu Kelime Defteri'ne kaydedildi.</div></div>`;
    }

    const dots = Object.entries(COLORS).map(([key, c]) => `
      <button class="dot ${hl.color === key ? "selected" : ""}" data-pop-color="${key}" style="background:${c.hex}" title="${c.label}"></button>
    `).join("");

    return `
      <div class="popover" style="${computePopoverStyle(state.anchorRect)}">
        <div class="pop-head">
          <div>
            <div class="pop-title" lang="en">${escapeHTML(hl.extractedText)}</div>
            <div class="pop-sub muted">EN → TR</div>
          </div>
          <button class="close-x" data-action="close-pop">✕</button>
        </div>
        ${bodyHTML}
        <div class="foot">
          <div class="foot-dots">${dots}</div>
          <button class="trash-btn" data-action="delete-hl">Sil</button>
        </div>
      </div>
    `;
  }

  function renderDrawerHTML() {
    if (!state.drawerOpen) return "";
    const itemsHTML = state.highlights.length === 0
      ? `<div class="muted" style="font-size:13px;padding:12px 0;">Metnin üzerini fosforlu kalemle boyayarak kelime ekleyin.</div>`
      : state.highlights.slice().reverse().map((h) => {
          const col = COLORS[h.color] || COLORS.yellow;
          return `
            <div class="vocab-item" data-open-id="${escapeHTML(h.id)}">
              <div class="vocab-bar" style="background:${col.hex}"></div>
              <div style="flex:1;min-width:0;">
                <div class="vocab-word">${escapeHTML(h.extractedText)}</div>
                <div class="vocab-tr muted">${escapeHTML(h.turkishSummary || "Sözlükte bulunamadı")}</div>
              </div>
            </div>
          `;
        }).join("");

    const sideStyle = state.dockRight ? "right:68px;left:auto;" : "left:68px;right:auto;";
    return `
      <div class="drawer" style="${sideStyle}">
        <div class="pop-head">
          <div>
            <div class="pop-title">Kelime Defteri</div>
            <div class="pop-sub muted">${state.highlights.length} kayıt · Bu sayfa</div>
          </div>
          <button class="close-x" data-action="close-drawer">✕</button>
        </div>
        <div class="drawer-list">${itemsHTML}</div>
      </div>
    `;
  }

  function renderUI() {
    canvas.classList.toggle("active", state.visible && state.painting);
    if (!state.visible) {
      uiRoot.innerHTML = "";
      return;
    }

    const activeCol = COLORS[state.activeColor] || COLORS.yellow;
    const posClass = `${state.dockRight ? "right" : "left"} ${state.collapsed ? "collapsed" : ""}`;
    const yTransform = `transform: translateY(calc(-50% + ${Math.round(state.offsetY)}px));`;

    let railInner = "";
    if (state.collapsed) {
      railInner = `
        <div class="tab-pill" data-action="expand" title="Highlight Toolbar">
          <span style="font-size:15px;">🖍️</span>
          <span style="width:10px;height:10px;border-radius:50%;background:${activeCol.hex};display:block;"></span>
        </div>
      `;
    } else {
      const colorDots = Object.entries(COLORS).map(([key, c]) => `
        <button class="dot ${state.activeColor === key ? "selected" : ""}" data-color="${key}" style="background:${c.hex}" title="${c.label}"></button>
      `).join("");

      railInner = `
        <div class="rail" id="drag-rail">
          <button class="paint-btn ${state.painting ? "on" : ""}" data-action="toggle-paint"
            title="${state.painting ? "Kalemi bırak" : "Kalemi seç"}" aria-pressed="${state.painting}"
            style="${state.painting ? `background:${activeCol.hex}` : ""}">
            <span style="font-size:16px;">🖍️</span>
            <span>Kalem</span>
          </button>
          <div class="divider"></div>
          ${colorDots}
          <div class="divider"></div>
          <button class="icon-btn" data-action="toggle-drawer" title="Kelime Defteri">
            📖
            ${state.highlights.length > 0 ? `<span class="badge">${Math.min(state.highlights.length, 99)}</span>` : ""}
          </button>
          <button class="collapse-btn" data-action="collapse" title="Kenara Gizle">
            ${state.dockRight ? "›" : "‹"}
          </button>
        </div>
      `;
    }

    uiRoot.innerHTML = `
      <div class="rail-wrap ${posClass}" id="rail-wrap" style="${yTransform}">
        ${railInner}
      </div>
      ${renderDrawerHTML()}
      ${renderPopoverHTML()}
    `;

    bindUIEvents();
  }

  function bindUIEvents() {
    uiRoot.querySelectorAll("[data-action]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        const act = btn.getAttribute("data-action");
        if (act === "toggle-paint") {
          state.painting = !state.painting;
          pencilSeen = false;
          state.selected = null;
          renderUI();
        } else if (act === "collapse") {
          state.collapsed = true;
          state.drawerOpen = false;
          renderUI();
        } else if (act === "expand") {
          state.collapsed = false;
          renderUI();
        } else if (act === "toggle-drawer") {
          state.drawerOpen = !state.drawerOpen;
          state.selected = null;
          renderUI();
        } else if (act === "close-drawer") {
          state.drawerOpen = false;
          renderUI();
        } else if (act === "close-pop") {
          state.selected = null;
          state.selectedLookup = null;
          renderUI();
        } else if (act === "delete-hl" && state.selected) {
          removeHighlight(state.selected);
        }
      });
    });

    uiRoot.querySelectorAll("[data-color]").forEach((dot) => {
      dot.addEventListener("click", (e) => {
        e.stopPropagation();
        state.activeColor = dot.getAttribute("data-color") || "yellow";
        state.painting = true;
        renderUI();
      });
    });

    uiRoot.querySelectorAll("[data-pop-color]").forEach((dot) => {
      dot.addEventListener("click", (e) => {
        e.stopPropagation();
        const col = dot.getAttribute("data-pop-color");
        if (col && state.selected) changeHighlightColor(state.selected, col);
      });
    });

    uiRoot.querySelectorAll("[data-open-id]").forEach((row) => {
      row.addEventListener("click", (e) => {
        e.stopPropagation();
        const id = row.getAttribute("data-open-id");
        state.drawerOpen = false;
        openExistingHighlight(id, null);
      });
    });

    // Vertical & left/right edge drag for the floating toolbar
    const wrap = shadow.getElementById("rail-wrap");
    if (wrap) {
      let startX = 0, startY = 0, baseY = state.offsetY, moved = false;
      wrap.addEventListener("pointerdown", (e) => {
        if (e.target.closest("button")) return;
        startX = e.clientX;
        startY = e.clientY;
        baseY = state.offsetY;
        moved = false;
        const onMove = (ev) => {
          const dy = ev.clientY - startY;
          const dx = ev.clientX - startX;
          if (Math.hypot(dx, dy) > 6) moved = true;
          if (!moved) return;
          const limit = Math.max(window.innerHeight / 2 - 150, 40);
          state.offsetY = Math.min(Math.max(baseY + dy, -limit), limit);
          wrap.style.transform = `translateY(calc(-50% + ${Math.round(state.offsetY)}px))`;
        };
        const onUp = (ev) => {
          window.removeEventListener("pointermove", onMove);
          window.removeEventListener("pointerup", onUp);
          if (moved) {
            const dx = ev.clientX - startX;
            if (Math.abs(dx) > 90) {
              state.dockRight = ev.clientX > window.innerWidth / 2;
            }
            renderUI();
          }
        };
        window.addEventListener("pointermove", onMove);
        window.addEventListener("pointerup", onUp);
      });
    }
  }

  // Listen to popup toggle messages
  api.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (msg && msg.type === "TOGGLE_TOOLBAR") {
      state.visible = !state.visible;
      if (!state.visible) state.painting = false;
      renderUI();
      sendResponse({ visible: state.visible, painting: state.painting });
    } else if (msg && msg.type === "GET_STATE") {
      sendResponse({ visible: state.visible, painting: state.painting, count: state.highlights.length });
    }
  });

  async function openDocument() {
    state.highlights = [];
    state.anchors = {};
    state.selected = null;
    state.documentID = "";
    const resp = await sendNative("loadPage", { url: currentURL() });
    if (resp && resp.ok) {
      state.documentID = resp.documentID || "";
      // Keep anything painted while the saved highlights were still loading.
      const painted = { list: state.highlights, anchors: state.anchors };
      await loadAnchors();
      Object.assign(state.anchors, painted.anchors);
      const saved = Array.isArray(resp.highlights) ? resp.highlights : [];
      const savedIDs = new Set(saved.map((h) => h.id));
      state.highlights = saved.concat(painted.list.filter((h) => !savedIDs.has(h.id)));
    }
    renderUI();
  }

  // Show the toolbar at once; saved highlights follow when the dictionary side answers.
  renderUI();
  if (isViewer) {
    window.addEventListener("highlight:document", async (e) => {
      state.pageURL = e.detail.url;
      state.pageTitle = e.detail.title;
      await openDocument();
      document.querySelectorAll("[data-hl-scope]").forEach((el) => {
        restoreMarks(el.getAttribute("data-hl-scope"));
      });
    });
    window.addEventListener("highlight:scope-ready", (e) => restoreMarks(e.detail.scope));
  } else {
    openDocument().then(() => {
      restoreMarks("");
      // Pages that fill in their article after load.
      if (state.highlights.length) {
        setTimeout(() => restoreMarks(""), 1500);
        setTimeout(() => restoreMarks(""), 4000);
      }
    });
  }
})();
