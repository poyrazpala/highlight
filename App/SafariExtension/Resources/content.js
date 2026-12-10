(() => {
  if (window.__highlightFloatingToolbarLoaded) return;
  window.__highlightFloatingToolbarLoaded = true;

  const api = typeof browser !== "undefined" ? browser : chrome;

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
    highlights: [],
    selected: null,
    selectedLookup: null,
    anchorRect: null,
    drawerOpen: false
  };

  // Inject minimal page highlight mark CSS
  const pageStyle = document.createElement("style");
  pageStyle.textContent = `
    mark[data-hl-id] {
      border-radius: 4px;
      padding: 0 2px;
      color: inherit;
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
      .meta { margin-top: 8px; font-size: 12px; display: flex; flex-direction: column; gap: 2px; }
      .meanings {
        margin-top: 8px;
        padding-top: 8px;
        border-top: 1px solid rgba(120,120,128,0.2);
        max-height: 170px;
        overflow-y: auto;
        font-size: 13px;
        line-height: 1.45;
      }
      .pos-tag { font-size: 10px; font-weight: 700; letter-spacing: 0.5px; text-transform: uppercase; margin-top: 6px; }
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

  function sendNative(nativeAction, payload) {
    return new Promise((resolve) => {
      try {
        api.runtime.sendMessage({ nativeAction, payload }, (resp) => {
          resolve(resp || { ok: false });
        });
      } catch (_err) {
        resolve({ ok: false });
      }
    });
  }

  // Paint stroke state
  let drawing = false;
  let activePointerId = null;
  let strokePoints = [];
  let activeTouchCount = 0;

  canvas.addEventListener("touchstart", (e) => {
    activeTouchCount = e.touches.length;
    if (activeTouchCount >= 2) {
      // Yield to 2-finger page scroll / pinch zoom
      cancelLiveStroke();
      canvas.style.pointerEvents = "none";
      setTimeout(() => {
        if (state.painting) canvas.style.pointerEvents = "auto";
      }, 450);
    }
  }, { passive: true });

  canvas.addEventListener("touchend", (e) => {
    activeTouchCount = e.touches.length;
  }, { passive: true });

  canvas.addEventListener("pointerdown", (e) => {
    if (!state.painting) return;
    if (e.pointerType === "touch" && activeTouchCount >= 2) return;
    if (drawing) return;

    drawing = true;
    activePointerId = e.pointerId;
    strokePoints = [{ x: e.clientX, y: e.clientY }];
    state.selected = null;
    state.drawerOpen = false;
    renderUI();
    drawLiveStroke();
    e.preventDefault();
  });

  canvas.addEventListener("pointermove", (e) => {
    if (!drawing || e.pointerId !== activePointerId) return;
    if (e.pointerType === "touch" && activeTouchCount >= 2) {
      cancelLiveStroke();
      return;
    }
    const last = strokePoints[strokePoints.length - 1];
    const dx = e.clientX - last.x;
    const dy = e.clientY - last.y;
    if (dx * dx + dy * dy >= 3) {
      strokePoints.push({ x: e.clientX, y: e.clientY });
      drawLiveStroke();
    }
    e.preventDefault();
  });

  canvas.addEventListener("pointerup", async (e) => {
    if (!drawing || e.pointerId !== activePointerId) return;
    strokePoints.push({ x: e.clientX, y: e.clientY });
    const pts = strokePoints.slice();
    cancelLiveStroke();
    await processPaintedStroke(pts);
  });

  canvas.addEventListener("pointercancel", () => {
    cancelLiveStroke();
  });

  function cancelLiveStroke() {
    drawing = false;
    activePointerId = null;
    strokePoints = [];
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
  }

  function drawLiveStroke() {
    ctx.clearRect(0, 0, window.innerWidth, window.innerHeight);
    if (!strokePoints.length) return;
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

  function isWordChar(ch) {
    return /[A-Za-z0-9'\u2019-]/.test(ch);
  }

  function extractWordsUnderStroke(points) {
    const wasActive = canvas.classList.contains("active");
    canvas.style.pointerEvents = "none";
    host.style.display = "none";

    const samples = samplePolyline(points, 6);
    const seenKeys = new Set();
    const hits = [];

    try {
      // Check if user tapped an existing <mark data-hl-id>
      if (points.length >= 1) {
        const first = points[0];
        const last = points[points.length - 1];
        if (Math.hypot(last.x - first.x, last.y - first.y) < 10) {
          const el = document.elementFromPoint(first.x, first.y);
          const mark = el && el.closest ? el.closest("mark[data-hl-id]") : null;
          if (mark) {
            const existingId = mark.getAttribute("data-hl-id");
            const rect = mark.getBoundingClientRect();
            return { existingId, anchor: rect, hits: [] };
          }
        }
      }

      for (const pt of samples) {
        const caret = caretRangeAt(pt.x, pt.y);
        if (!caret || !caret.startContainer || caret.startContainer.nodeType !== Node.TEXT_NODE) {
          continue;
        }
        const textNode = caret.startContainer;
        const text = textNode.nodeValue || "";
        if (!text.trim()) continue;

        let idx = Math.min(Math.max(caret.startOffset, 0), text.length - 1);
        if (!isWordChar(text[idx]) && idx > 0 && isWordChar(text[idx - 1])) {
          idx -= 1;
        }
        if (!isWordChar(text[idx])) continue;

        let start = idx;
        let end = idx + 1;
        while (start > 0 && isWordChar(text[start - 1])) start--;
        while (end < text.length && isWordChar(text[end])) end++;

        const word = text.slice(start, end).replace(/^[^A-Za-z0-9]+|[^A-Za-z0-9]+$/g, "");
        if (!word) continue;

        const wordRange = document.createRange();
        wordRange.setStart(textNode, start);
        wordRange.setEnd(textNode, end);
        const rect = wordRange.getBoundingClientRect();
        if (!rect || rect.width === 0 || rect.height === 0) continue;

        // Verify stroke point is actually on/near the word bounding box
        const pad = 14;
        if (
          pt.x < rect.left - pad ||
          pt.x > rect.right + pad ||
          pt.y < rect.top - pad ||
          pt.y > rect.bottom + pad
        ) {
          continue;
        }

        const key = `${Math.round(rect.top / 4)}:${Math.round(rect.left / 4)}:${word.toLowerCase()}`;
        if (seenKeys.has(key)) continue;
        seenKeys.add(key);

        hits.push({ word, rect, range: wordRange.cloneRange() });
      }
    } finally {
      host.style.display = "";
      canvas.style.pointerEvents = wasActive ? "auto" : "none";
    }

    hits.sort((a, b) => {
      if (Math.abs(a.rect.top - b.rect.top) > Math.min(a.rect.height, b.rect.height) * 0.5) {
        return a.rect.top - b.rect.top;
      }
      return a.rect.left - b.rect.left;
    });

    return { existingId: null, hits };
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

  async function processPaintedStroke(points) {
    const result = extractWordsUnderStroke(points);
    if (result.existingId) {
      await openExistingHighlight(result.existingId, result.anchor);
      return;
    }
    if (!result.hits.length) return;

    const phrase = result.hits.map((h) => h.word).join(" ").trim();
    if (!phrase) return;

    const firstRect = result.hits[0].rect;
    const lastRect = result.hits[result.hits.length - 1].rect;
    const unionRect = {
      left: Math.min(firstRect.left, lastRect.left),
      right: Math.max(firstRect.right, lastRect.right),
      top: Math.min(firstRect.top, lastRect.top),
      bottom: Math.max(firstRect.bottom, lastRect.bottom)
    };

    const resp = await sendNative("paintPhrase", {
      text: phrase,
      color: state.activeColor,
      url: location.href,
      title: document.title,
      save: true
    });

    const highlight = (resp && resp.ok && resp.highlight) ? resp.highlight : {
      id: "local-" + Date.now(),
      documentID: state.documentID || ("web:" + location.href),
      extractedText: phrase,
      lookupTerm: phrase,
      turkishSummary: "",
      color: state.activeColor
    };

    wrapHitsWithMark(result.hits, highlight.id, highlight.color);
    state.highlights.push(highlight);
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
    const top = above >= 12 ? above : Math.min(anchor.bottom + 12, window.innerHeight - h - 12);
    return `left:${Math.round(left)}px;top:${Math.round(top)}px;`;
  }

  function renderPopoverHTML() {
    const hl = state.selected;
    if (!hl) return "";
    const lk = state.selectedLookup;
    let bodyHTML = "";

    if (lk && Array.isArray(lk.entries) && lk.entries.length > 0) {
      const ipaEntry = lk.entries.find((e) => e.ipa);
      bodyHTML += `<div class="meta">
        <div><strong>${escapeHTML(lk.matchedTerm)}</strong> ${lk.isPhrase ? '<span class="muted">(phrase)</span>' : ""}</div>
        ${lk.lemmaUsed ? `<div class="muted">kök: ${escapeHTML(lk.lemmaUsed)}</div>` : ""}
        ${ipaEntry ? `<div class="muted">/${escapeHTML(ipaEntry.ipa)}/</div>` : ""}
      </div><div class="meanings">`;

      const groups = {};
      for (const entry of lk.entries) {
        const key = entry.pos || "meaning";
        if (!groups[key]) groups[key] = [];
        groups[key].push(...(entry.meanings || []));
      }
      for (const [pos, list] of Object.entries(groups)) {
        bodyHTML += `<div class="pos-tag muted">${escapeHTML(pos)}</div>`;
        for (const m of list.slice(0, 5)) {
          bodyHTML += `<div>• ${escapeHTML(m)}</div>`;
        }
      }
      bodyHTML += `</div>`;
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
            <div class="pop-title">${escapeHTML(hl.extractedText)}</div>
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
            style="${state.painting ? `background:${activeCol.hex}` : ""}">
            <span style="font-size:16px;">🖍️</span>
            <span>${state.painting ? "Boya" : "Gezin"}</span>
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

  // Initial load
  (async () => {
    const resp = await sendNative("loadPage", { url: location.href });
    if (resp && resp.ok) {
      state.documentID = resp.documentID || "";
      state.highlights = Array.isArray(resp.highlights) ? resp.highlights : [];
    }
    renderUI();
  })();
})();
