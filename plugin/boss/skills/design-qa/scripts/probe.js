// Geometry probe for gate.mjs. Runs inside the page (plain browser JS, no dependencies).
// Input: window.__gqPseudo = { "<data-gq-id>": { before: [x,y,w,h], after: [x,y,w,h] } } (viewport
// px at scroll 0, measured over CDP because pseudo-elements have no getBoundingClientRect).
// Output: { fails: [{cat, kind, msg, rect:[x,y,w,h] page px}], stats }.
// cat is one of arrows | text | overlap | hscroll; the gate prints one count per cat.
(() => {
  const NEAR = 6;        // px: an arrow's start may sit this far from its source box
  const TIP_GAP = 16;    // px: a tip farther than this from the box it points at is detached
  const RAY = 48;        // px: how far to look for the source / target box
  const HEAD_MIN = 8;    // px: smallest visible arrowhead (base and length)
  const CENTRE = 4;      // px: allowed off-centre between two stacked boxes
  const AXIS = 1;        // px: allowed offset between a straight shaft and its head's tip
  const fails = [];
  const stats = { arrows: 0, glyphs: 0, glyphConnectors: 0, ignoredHeads: 0, boxes: 0, texts: 0, ellipsis: 0, optClip: 0 };
  window.scrollTo({ left: 0, top: 0, behavior: "instant" });
  const SX = 0, SY = 0;

  const csMap = new Map();
  const cs = (el, pseudo) => {
    const k = pseudo ? null : el;
    if (k && csMap.has(k)) return csMap.get(k);
    const s = getComputedStyle(el, pseudo || null);
    if (k) csMap.set(k, s);
    return s;
  };
  const alpha = (c) => {
    if (!c || c === "transparent" || c === "none") return 0;
    let m = c.match(/^rgba\([^,]+,[^,]+,[^,]+,\s*([\d.]+)\)/);
    if (m) return +m[1];
    m = c.match(/\/\s*([\d.]+)(%?)\s*\)\s*$/);
    if (m) return m[2] ? m[1] / 100 : +m[1];
    return 1;
  };
  const R = (x, y, w, h) => ({ l: x, t: y, r: x + w, b: y + h, w, h });
  const fromDom = (d) => R(d.left, d.top, d.width, d.height);
  const arr = (r) => [Math.round(r.l + SX), Math.round(r.t + SY), Math.round(r.w), Math.round(r.h)];
  const fail = (cat, kind, msg, r) => fails.push({ cat, kind, msg, rect: arr(r) });
  const bboxOf = (pts) => {
    const xs = pts.map((p) => p.x), ys = pts.map((p) => p.y);
    return R(Math.min(...xs), Math.min(...ys), Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys));
  };
  const sub = (a, b) => ({ x: a.x - b.x, y: a.y - b.y });
  const len = (v) => Math.hypot(v.x, v.y);
  const unit = (v) => { const l = len(v) || 1; return { x: v.x / l, y: v.y / l }; };
  const dot = (a, b) => a.x * b.x + a.y * b.y;
  const mid = (a, b) => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });
  const inside = (p, r, inset = 0) => p.x > r.l + inset && p.x < r.r - inset && p.y > r.t + inset && p.y < r.b - inset;
  const fmt = (p) => `${Math.round(p.x)},${Math.round(p.y)}`;
  const name = (el) => {
    if (!el || !el.tagName) return "?";
    let s = el.tagName.toLowerCase();
    if (el.id) s += "#" + el.id;
    const c = typeof el.className === "string" ? el.className : el.getAttribute("class") || "";
    if (c.trim()) s += "." + c.trim().split(/\s+/).slice(0, 2).join(".");
    return s;
  };
  const visible = (el) => {
    // checkVisibility also sees content-visibility:hidden (closed <details>, hidden="until-found")
    if (el.checkVisibility && !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
    for (let e = el; e && e.nodeType === 1; e = e.parentElement) {
      const s = cs(e);
      if (s.display === "none" || +s.opacity < 0.05) return false;
    }
    return cs(el).visibility === "visible";
  };
  // fixed/sticky chain: excluded from overlap and never counts as covering something
  const fixedChain = (el) => {
    for (let e = el; e && e.nodeType === 1 && e !== document.body; e = e.parentElement) {
      const p = cs(e).position;
      if (p === "fixed" || p === "sticky") return true;
    }
    return false;
  };
  const floatsChain = (el) => {
    for (let e = el; e && e.nodeType === 1 && e !== document.body; e = e.parentElement) {
      const p = cs(e).position;
      if (p === "fixed" || p === "sticky" || p === "absolute") return true;
    }
    return false;
  };
  const SKIP = new Set(["SCRIPT", "STYLE", "HEAD", "META", "LINK", "TITLE", "NOSCRIPT", "TEMPLATE", "BR", "WBR"]);
  const NOSVG = "marker, defs, symbol, pattern, clipPath, mask";
  const all = [...document.body.querySelectorAll("*")].filter((e) => !SKIP.has(e.tagName));
  const htmlEls = all.filter((e) => !(e instanceof SVGElement) || e.tagName.toLowerCase() === "svg");
  const svgEls = all.filter((e) => e instanceof SVGGraphicsElement && e.tagName.toLowerCase() !== "svg" && !e.closest(NOSVG));

  // ---------- boxes: what arrows connect and what must not overlap
  const painted = (s) =>
    ["Top", "Right", "Bottom", "Left"].some((k) => parseFloat(s[`border${k}Width`]) >= 0.5 && s[`border${k}Style`] !== "none" && alpha(s[`border${k}Color`]) > 0.1)
    || alpha(s.backgroundColor) > 0.1 || s.backgroundImage !== "none" || s.boxShadow !== "none";
  const boxes = [];
  for (const el of htmlEls) {
    if (el.tagName.toLowerCase() === "svg") continue;
    const s = cs(el);
    // inline elements (code, mark, padded badges in text) wrap across lines: not boxes
    if (s.display === "none" || s.display === "contents" || s.display === "inline" || !painted(s)) continue;
    const r = fromDom(el.getBoundingClientRect());
    if (r.w < 16 || r.h < 12 || !visible(el)) continue;
    boxes.push({ el, r, svg: null, fixed: fixedChain(el), floats: floatsChain(el) });
  }
  for (const el of svgEls) {
    const t = el.tagName.toLowerCase();
    if (t !== "rect" && t !== "circle" && t !== "ellipse") continue;
    const s = cs(el);
    if (!(alpha(s.fill) * +s.fillOpacity > 0.1 || (s.stroke !== "none" && alpha(s.stroke) > 0.1))) continue;
    const r = fromDom(el.getBoundingClientRect());
    if (r.w < 16 || r.h < 12 || !visible(el)) continue;
    boxes.push({ el, r, svg: el.ownerSVGElement, fixed: fixedChain(el), floats: false });
  }
  stats.boxes = boxes.length;

  // ---------- clipping rectangles of an element's ancestors (overflow hidden/clip, svg viewports)
  const clipsOf = (el, includeSelf) => {
    const out = [];
    for (let e = includeSelf ? el : el.parentElement; e && e.nodeType === 1; e = e.parentElement) {
      if (e === document.documentElement || e === document.body) break;
      const s = cs(e);
      const tag = e.tagName.toLowerCase();
      if (e instanceof SVGElement) {
        if (tag === "svg" && s.overflow !== "visible") out.push({ el: e, r: fromDom(e.getBoundingClientRect()) });
        continue;
      }
      const ox = s.overflowX, oy = s.overflowY;
      if (ox === "auto" || ox === "scroll" || oy === "auto" || oy === "scroll") return { out, scroller: true };
      if (ox === "hidden" || ox === "clip" || oy === "hidden" || oy === "clip") {
        const d = e.getBoundingClientRect();
        const bl = parseFloat(s.borderLeftWidth), bt = parseFloat(s.borderTopWidth);
        const r = R(d.left + bl, d.top + bt, e.clientWidth, e.clientHeight);
        out.push({ el: e, r, x: ox === "hidden" || ox === "clip", y: oy === "hidden" || oy === "clip" });
      }
    }
    return { out, scroller: false };
  };
  const clippedBy = (bb, el, includeSelf, tolY = 0.5, tolX = 0.5) => {
    const { out } = clipsOf(el, includeSelf);
    for (const c of out) {
      const cx = c.x !== false, cy = c.y !== false;
      if ((cx && (bb.l < c.r.l - tolX || bb.r > c.r.r + tolX)) || (cy && (bb.t < c.r.t - tolY || bb.b > c.r.b + tolY))) return c.el;
    }
    return null;
  };

  // ---------- pseudo-elements (geometry from CDP)
  const PS = window.__gqPseudo || {};
  const pseudos = [];
  for (const el of document.querySelectorAll("[data-gq-id]")) {
    const g = PS[el.getAttribute("data-gq-id")];
    if (!g) continue;
    for (const which of ["before", "after"]) {
      if (!g[which]) continue;
      const [x, y, w, h] = g[which];
      const host = fromDom(el.getBoundingClientRect());
      pseudos.push({ host: el, which, s: cs(el, "::" + which), r: R(x, y, w, h), off: { x: x - host.l, y: y - host.t } });
    }
  }

  // ---------- arrowheads
  const heads = [];
  const headKeys = new Set(); // element or pseudo object already used as an arrowhead
  const triFrom = (v) => {
    // tip = the vertex farthest from the midpoint of the other two (for an isosceles head that is
    // the apex); a shaft found later re-picks the tip as the vertex farthest from the shaft start
    let best = 0, bi = 0;
    for (let i = 0; i < 3; i++) {
      const a = v[(i + 1) % 3], b = v[(i + 2) % 3];
      const d = len(sub(v[i], mid(a, b)));
      if (d > best) { best = d; bi = i; }
    }
    return { tip: v[bi], base: [v[(bi + 1) % 3], v[(bi + 2) % 3]] };
  };
  const parsePathVerts = (d) => {
    if (!d || /[CcSsQqTtAa]/.test(d)) return null;
    const tok = d.match(/[MmLlHhVvZz]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?/g) || [];
    const pts = [];
    let cmd = "", x = 0, y = 0, i = 0;
    while (i < tok.length) {
      if (/[A-Za-z]/.test(tok[i])) { cmd = tok[i++]; if (/[Zz]/.test(cmd)) continue; }
      const n = () => +tok[i++];
      if (cmd === "M" || cmd === "L") { x = n(); y = n(); if (cmd === "M") cmd = "L"; }
      else if (cmd === "m" || cmd === "l") { x += n(); y += n(); if (cmd === "m") cmd = "l"; }
      else if (cmd === "H") x = n(); else if (cmd === "h") x += n();
      else if (cmd === "V") y = n(); else if (cmd === "v") y += n();
      else { i++; continue; }
      if (!pts.some((p) => Math.abs(p.x - x) < 0.01 && Math.abs(p.y - y) < 0.01)) pts.push({ x, y });
    }
    return pts;
  };
  const toScreen = (el, p) => {
    const m = el.getScreenCTM();
    const q = new DOMPoint(p.x, p.y).matrixTransform(m);
    return { x: q.x, y: q.y };
  };
  // SVG triangles (polygon or 3-vertex path), filled
  for (const el of svgEls) {
    const t = el.tagName.toLowerCase();
    if (t !== "polygon" && t !== "path") continue;
    const s = cs(el);
    if (!(alpha(s.fill) * +s.fillOpacity > 0.1) || !visible(el)) continue;
    let v;
    if (t === "polygon") v = [...el.points].map((p) => ({ x: p.x, y: p.y }));
    else v = parsePathVerts(el.getAttribute("d"));
    if (!v || v.length !== 3) continue;
    const sv = v.map((p) => toScreen(el, p));
    heads.push({ kind: "svg", el, tri: sv, pts: () => v.map((p) => toScreen(el, p)), allowed: [el, el.ownerSVGElement], clipEl: el });
  }
  // CSS border triangles (elements and pseudo-elements)
  const cssTri = (s, r) => {
    const bw = (k) => (s[`border${k}Style`] === "none" ? 0 : parseFloat(s[`border${k}Width`]) || 0);
    const T = bw("Top"), Rt = bw("Right"), B = bw("Bottom"), L = bw("Left");
    const cw = r.w - L - Rt - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight);
    const ch = r.h - T - B - parseFloat(s.paddingTop) - parseFloat(s.paddingBottom);
    if (cw > 1 || ch > 1) return null;
    const col = { Top: T && alpha(s.borderTopColor) > 0.1, Right: Rt && alpha(s.borderRightColor) > 0.1, Bottom: B && alpha(s.borderBottomColor) > 0.1, Left: L && alpha(s.borderLeftColor) > 0.1 };
    const on = Object.keys(col).filter((k) => col[k]);
    if (on.length !== 1) return null;
    const x0 = r.l, y0 = r.t, xR = r.r, yB = r.b, ax = r.l + L, ay = r.t + T;
    switch (on[0]) {
      case "Top": return L && Rt ? [{ x: x0, y: y0 }, { x: xR, y: y0 }, { x: ax, y: ay }] : null;
      case "Bottom": return L && Rt ? [{ x: x0, y: yB }, { x: xR, y: yB }, { x: ax, y: ay }] : null;
      case "Left": return T && B ? [{ x: x0, y: y0 }, { x: x0, y: yB }, { x: ax, y: ay }] : null;
      case "Right": return T && B ? [{ x: xR, y: y0 }, { x: xR, y: yB }, { x: ax, y: ay }] : null;
    }
    return null;
  };
  for (const el of htmlEls) {
    if (el.tagName.toLowerCase() === "svg" || el.children.length || el.textContent.trim()) continue;
    const s = cs(el);
    if (s.display === "none") continue;
    const r = fromDom(el.getBoundingClientRect());
    const v = cssTri(s, r);
    if (!v || !visible(el)) continue;
    const off = v.map((p) => ({ x: p.x - r.l, y: p.y - r.t }));
    headKeys.add(el);
    heads.push({ kind: "css", apex: 2, key: el, el, tri: v, pts: () => { const d = el.getBoundingClientRect(); return off.map((p) => ({ x: d.left + p.x, y: d.top + p.y })); }, allowed: [el], clipEl: el });
  }
  for (const p of pseudos) {
    if (p.s.display === "none" || (p.s.content !== '""' && p.s.content !== "''")) continue;
    const v = cssTri(p.s, p.r);
    if (!v || !visible(p.host)) continue;
    const off = v.map((q) => ({ x: q.x - p.r.l + p.off.x, y: q.y - p.r.t + p.off.y }));
    headKeys.add(p);
    heads.push({ kind: "css", apex: 2, key: p, el: p.host, label: `${name(p.host)}::${p.which}`, tri: v,
      pts: () => { const d = p.host.getBoundingClientRect(); return off.map((q) => ({ x: d.left + q.x, y: d.top + q.y })); },
      allowed: [p.host], clipEl: p.host, clipSelf: true });
  }

  // ---------- shafts
  const shafts = [];
  for (const el of svgEls) {
    const t = el.tagName.toLowerCase();
    if (t !== "line" && t !== "polyline" && t !== "path") continue;
    const s = cs(el);
    if (s.stroke === "none" || alpha(s.stroke) < 0.1 || !visible(el)) continue;
    if (t === "path" && heads.some((h) => h.el === el)) continue;
    const L = el.getTotalLength();
    if (!(L > 4)) continue;
    const at = (d) => toScreen(el, el.getPointAtLength(Math.max(0, Math.min(L, d))));
    const sample = [];
    for (let d = 0; d <= L; d += 4) sample.push(at(d));
    sample.push(at(L));
    const sw = parseFloat(s.strokeWidth) * Math.hypot(el.getScreenCTM().a, el.getScreenCTM().b);
    shafts.push({ kind: "svg", el, a: at(0), b: at(L), aIn: at(2), bIn: at(L - 2), width: sw, sample, allowed: [el, el.ownerSVGElement],
      markerEnd: s.markerEnd, markerStart: s.markerStart, straight: t === "line" || (t === "polyline" && el.points.length === 2) });
  }
  const thin = (r, s, el) => {
    if (!((r.w <= 6 && r.h >= 8) || (r.h <= 6 && r.w >= 8))) return null;
    if (!painted(s)) return null;
    const vert = r.w <= 6;
    const a = vert ? { x: r.l + r.w / 2, y: r.t } : { x: r.l, y: r.t + r.h / 2 };
    const b = vert ? { x: r.l + r.w / 2, y: r.b } : { x: r.r, y: r.t + r.h / 2 };
    const sample = [];
    const L = len(sub(b, a));
    for (let d = 0; d <= L; d += 4) sample.push({ x: a.x + (b.x - a.x) * d / L, y: a.y + (b.y - a.y) * d / L });
    return { kind: "css", el, a, b, aIn: a, bIn: b, width: vert ? r.w : r.h, sample, straight: true, allowed: [el] };
  };
  for (const el of htmlEls) {
    if (el.tagName.toLowerCase() === "svg" || el.textContent.trim()) continue;
    const r = fromDom(el.getBoundingClientRect());
    if (headKeys.has(el)) continue;
    const sh = visible(el) && thin(r, cs(el), el);
    if (sh) { sh.key = el; shafts.push(sh); }
  }
  for (const p of pseudos) {
    if (p.s.display === "none" || (p.s.content !== '""' && p.s.content !== "''") || !visible(p.host)) continue;
    if (headKeys.has(p)) continue;
    const sh = thin(p.r, p.s, p.host);
    if (sh) { sh.label = `${name(p.host)}::${p.which}`; sh.key = p; shafts.push(sh); }
  }

  // ---------- marker heads (marker-end / marker-start on an svg shaft)
  const markerHead = (sh, which) => {
    const ref = which === "end" ? sh.markerEnd : sh.markerStart;
    const id = ref && ref !== "none" && (ref.match(/url\(["']?#([^"')]+)["']?\)/) || [])[1];
    const mk = id && document.getElementById(id);
    if (!mk || mk.tagName.toLowerCase() !== "marker") return null;
    const shape = mk.querySelector("path, polygon");
    if (!shape) return null;
    let v = shape.tagName.toLowerCase() === "polygon" ? [...shape.points].map((p) => ({ x: p.x, y: p.y })) : parsePathVerts(shape.getAttribute("d"));
    if (!v || v.length < 3) return null;
    const vb = mk.viewBox.baseVal;
    const mw = mk.markerWidth.baseVal.value, mh = mk.markerHeight.baseVal.value;
    const units = mk.getAttribute("markerUnits") === "userSpaceOnUse" ? 1 : parseFloat(cs(sh.el).strokeWidth);
    const sx = vb && vb.width ? mw / vb.width : 1, sy = vb && vb.height ? mh / vb.height : 1;
    const k = Math.min(sx, sy) * units * Math.hypot(sh.el.getScreenCTM().a, sh.el.getScreenCTM().b);
    const rx = mk.refX.baseVal.value, ry = mk.refY.baseVal.value;
    const orient = mk.getAttribute("orient") || "0";
    const end = which === "end" ? sh.b : sh.a;
    let dir;
    if (orient === "auto" || orient === "auto-start-reverse") {
      dir = which === "end" ? unit(sub(sh.b, sh.bIn)) : unit(sub(sh.aIn, sh.a));
      if (which === "start" && orient === "auto-start-reverse") dir = { x: -dir.x, y: -dir.y };
    } else { const a = (parseFloat(orient) || 0) * Math.PI / 180; dir = { x: Math.cos(a), y: Math.sin(a) }; }
    const perp = { x: -dir.y, y: dir.x };
    const map = (p) => ({ x: end.x + dir.x * (p.x - rx) * k + perp.x * (p.y - ry) * k, y: end.y + dir.y * (p.x - rx) * k + perp.y * (p.y - ry) * k });
    const sv = v.map(map);
    // tip = vertex farthest along dir; base = the two farthest back
    const order = sv.map((p, i) => [dot(p, dir), i]).sort((a, b) => b[0] - a[0]);
    const tip = sv[order[0][1]];
    const back = order.slice(-2).map(([, i]) => sv[i]);
    return { kind: "marker", el: sh.el, tri: [back[0], back[1], tip], tipFixed: true, shaft: sh, startPt: which === "end" ? sh.a : sh.b,
      startIn: which === "end" ? sh.aIn : sh.bIn, allowed: [sh.el, sh.el.ownerSVGElement], clipEl: sh.el, pts: null };
  };
  for (const sh of shafts) {
    if (sh.kind !== "svg") continue;
    for (const w of ["end", "start"]) { const h = markerHead(sh, w); if (h) heads.push(h); }
  }

  // ---------- pair heads with shafts
  const connectors = [];
  for (const h of heads) {
    let tri = triFrom(h.tri);
    if (h.tipFixed) tri = { tip: h.tri[2], base: [h.tri[0], h.tri[1]] };
    let sh = h.shaft || null, start = h.startPt, startIn = h.startIn, chosen = null;
    if (!sh) {
      let best = Infinity;
      // any vertex may be the tip (near-equilateral heads): try all three against every shaft
      // the tip is the apex: known for CSS triangles; for SVG, a vertex whose two sides are about equal
      const apexOk = (ti) => {
        if (h.apex !== undefined) return ti === h.apex;
        const e1 = len(sub(h.tri[ti], h.tri[(ti + 1) % 3])), e2 = len(sub(h.tri[ti], h.tri[(ti + 2) % 3]));
        return Math.abs(e1 - e2) <= 0.2 * Math.max(e1, e2);
      };
      for (let ti = 0; ti < 3; ti++) for (const c of shafts) {
        if (!apexOk(ti) || (c.key && c.key === h.key)) continue;
        const cand = { tip: h.tri[ti], base: h.tri.filter((_, i) => i !== ti) };
        for (const [E, S, SIn] of [[c.a, c.b, c.bIn], [c.b, c.a, c.aIn]]) {
          // the shaft end must lie on the head's axis (near or inside it), the far end behind it
          const tri = cand;
          const B = mid(tri.base[0], tri.base[1]);
          const d = unit(sub(tri.tip, B));
          const hl = len(sub(tri.tip, B));
          const along = dot(sub(E, B), d) / (hl || 1);
          const perpD = Math.abs(dot(sub(E, B), { x: -d.y, y: d.x }));
          const baseW = len(sub(tri.base[0], tri.base[1]));
          if (along < -0.6 || along > 2.5 || perpD > Math.max(3, baseW / 2)) continue;
          if (dot(sub(S, B), d) >= 0) continue;
          if (dot(unit(sub(E, S)), d) < 0.9 && len(sub(E, S)) > 0 && c.straight) continue; // straight line must point the head's way
          const score = Math.abs(along) + perpD / 10;
          if (score < best) { best = score; sh = c; start = S; startIn = SIn; chosen = cand; }
        }
      }
    }
    if (!sh) {
      // a line ending inside a head that points another way: the head is turned wrong
      const hbx = bboxOf(h.tri);
      const wrong = shafts.find((c) => !(c.key && c.key === h.key) && [c.a, c.b].some((E) => inside(E, hbx, -2)));
      if (wrong) fail("arrows", "head-wrong-way", `${h.label || name(h.el)}: a line ends in this arrowhead but the head points another way`, bboxOf([...h.tri, wrong.a, wrong.b]));
      else stats.ignoredHeads++;
      continue;
    }
    if (chosen) tri = chosen;
    connectors.push({ h, sh, tip: tri.tip, base: tri.base, start, startIn });
  }
  stats.arrows = connectors.length;

  // ---------- glyph arrows (an element or block pseudo that is only an arrow character)
  const GLYPH = /^[←-↙⇐-⇕⟵-⟷➔➙-➡⬅-⬇▲▶►▼◀◄⏵⏷]$/u;
  const glyphDir = (ch) => {
    if (/[→⇒⟶➔➙-➡▶►⏵➜➝➞➟➠]/u.test(ch)) return { x: 1, y: 0 };
    if (/[←⇐⟵⬅◀◄]/u.test(ch)) return { x: -1, y: 0 };
    if (/[↓⇓⬇▼⏷]/u.test(ch)) return { x: 0, y: 1 };
    if (/[↑⇑⬆▲]/u.test(ch)) return { x: 0, y: -1 };
    return null;
  };
  const glyphs = [];
  for (const el of htmlEls) {
    if (el.children.length) continue;
    const t = el.textContent.trim();
    if (!GLYPH.test(t)) continue;
    const s = cs(el);
    if (s.display.startsWith("inline") && s.display !== "inline-block" && s.display !== "inline-flex") continue;
    if (!visible(el)) continue;
    const d = glyphDir(t);
    if (d) glyphs.push({ el, d, r: fromDom(el.getBoundingClientRect()), label: name(el), fs: parseFloat(s.fontSize) });
  }
  for (const p of pseudos) {
    const m = p.s.content.match(/^"(.)"$/u);
    if (!m || !GLYPH.test(m[1]) || !/^(block|flex|grid|inline-block)$/.test(p.s.display) || !visible(p.host)) continue;
    const d = glyphDir(m[1]);
    if (d) glyphs.push({ el: p.host, d, r: p.r, label: `${name(p.host)}::${p.which}`, fs: parseFloat(p.s.fontSize) });
  }
  stats.glyphs = glyphs.length;

  // ---------- helpers for source / target search
  const ray = (o, d, skip, max = RAY) => {
    let best = null;
    for (const b of boxes) {
      if (skip(b)) continue;
      const r = b.r;
      if (inside(o, r)) { const t = 0; if (!best || t < best.t) best = { b, t, inside: true }; continue; }
      let t0 = -Infinity, t1 = Infinity;
      for (const [o1, d1, lo, hi] of [[o.x, d.x, r.l, r.r], [o.y, d.y, r.t, r.b]]) {
        if (Math.abs(d1) < 1e-9) { if (o1 < lo || o1 > hi) { t0 = Infinity; break; } continue; }
        let a = (lo - o1) / d1, c = (hi - o1) / d1;
        if (a > c) [a, c] = [c, a];
        t0 = Math.max(t0, a); t1 = Math.min(t1, c);
      }
      if (t0 <= t1 && t0 >= -0.5 && t0 <= max && (!best || t0 < best.t)) best = { b, t: Math.max(0, t0), inside: false };
    }
    return best;
  };
  const containsBoth = (b, p, q) => inside(p, b.r, -0.5) && inside(q, b.r, -0.5);

  // pointer-events everywhere so elementFromPoint sees decorative (aria-hidden, pointer-events:none) shapes
  const pe = document.createElement("style");
  pe.textContent = "*, *::before, *::after { pointer-events: auto !important; }";
  document.head.appendChild(pe);
  const hitAt = (el, ptsFn, allowed) => {
    // scroll the element into view (also inside horizontal scrollers), then sample
    try { el.scrollIntoView({ block: "center", inline: "center", behavior: "instant" }); } catch {}
    const v = ptsFn();
    const c = { x: (v[0].x + v[1].x + v[2].x) / 3, y: (v[0].y + v[1].y + v[2].y) / 3 };
    const samples = [c, ...v.map((p) => ({ x: p.x + (c.x - p.x) * 0.35, y: p.y + (c.y - p.y) * 0.35 }))];
    let foreign = 0, by = null;
    for (const p of samples) {
      const stack = document.elementsFromPoint(p.x, p.y);
      const top = stack.find((e) => !fixedChain(e));
      if (!top) continue;
      if (allowed.some((a) => a === top || (a && a.tagName && a.tagName.toLowerCase() === "g" && a.contains(top)))) continue;
      if (allowed.includes(top)) continue;
      foreign++; by = top;
    }
    return foreign >= 2 ? by : null;
  };

  // ---------- arrow checks
  const coverJobs = [];
  for (const c of connectors) {
    const { h, sh, tip, base, start } = c;
    const B = mid(base[0], base[1]);
    const d = unit(sub(tip, B));
    const headLen = len(sub(tip, B)), baseW = len(sub(base[0], base[1]));
    const bb = bboxOf([tip, ...base, start]);
    const label = `${h.label || name(h.el)} arrow ${fmt(start)} -> ${fmt(tip)}`;
    const hb = bboxOf([tip, ...base]);
    stats.checked = (stats.checked || 0) + 1;
    // boxes that cannot be this arrow's source/target: boxes holding the whole arrow, the arrow's
    // own DOM ancestors (a diagram's frame) except a pseudo-element's host, fixed/sticky boxes
    const owner = h.kind === "css" ? h.el.parentElement : h.el;
    const notMine = (b) => (owner && b.el !== h.el && b.el.contains(owner)) || containsBoth(b, start, tip) || b.fixed;
    // target: box straight ahead of the tip
    const tgt = ray(tip, d, notMine);
    if (tgt && tgt.inside && inside(tip, tgt.b.r, 1.5)) fail("arrows", "tip-in-target", `${label}: tip is ${Math.round(Math.min(tip.y - tgt.b.r.t, tgt.b.r.b - tip.y, tip.x - tgt.b.r.l, tgt.b.r.r - tip.x))} px inside ${name(tgt.b.el)}`, hb);
    else if (tgt && tgt.t > TIP_GAP) fail("arrows", "tip-detached", `${label}: tip stops ${Math.round(tgt.t)} px short of ${name(tgt.b.el)} (max ${TIP_GAP})`, bboxOf([tip, ...base, { x: tip.x + d.x * tgt.t, y: tip.y + d.y * tgt.t }]));
    // shaft end past the tip (a line poking through the head = the "tick" look)
    const shaftEnd = len(sub(sh.a, tip)) < len(sub(sh.b, tip)) ? sh.a : sh.b;
    const over = dot(sub(shaftEnd, tip), d);
    if (h.kind !== "marker" && over > 1) fail("arrows", "shaft-past-tip", `${label}: line runs ${Math.round(over)} px past the arrow tip${tgt && inside(shaftEnd, tgt.b.r, 0.5) ? ` into ${name(tgt.b.el)}` : ""}`, bboxOf([tip, ...base, shaftEnd]));
    // source: box behind the start
    const back = unit(sub(start, c.startIn && len(sub(c.startIn, start)) > 0.5 ? c.startIn : tip));
    const src = ray(start, back, (b) => notMine(b) || (tgt && b === tgt.b));
    if (src && !src.inside && src.t > NEAR) fail("arrows", "start-detached", `${label}: line starts ${Math.round(src.t)} px away from ${name(src.b.el)} (max ${NEAR})`, bboxOf([start, { x: start.x + back.x * src.t, y: start.y + back.y * src.t }, tip]));
    // head size
    if (Math.min(headLen, baseW) < HEAD_MIN) fail("arrows", "head-too-small", `${label}: arrowhead ${Math.round(baseW)}x${Math.round(headLen)} px (min ${HEAD_MIN} px each way)`, hb);
    else if (baseW < 2 * sh.width) fail("arrows", "head-too-thin", `${label}: arrowhead ${Math.round(baseW)} px wide on a ${Math.round(sh.width)} px line (needs >= 2x)`, hb);
    // clipping: ancestors with overflow hidden/clip, svg viewports, the window
    const cl = clippedBy(hb, h.clipEl, !!h.clipSelf);
    if (cl) fail("arrows", "head-clipped", `${label}: arrowhead cut by ${name(cl)} (overflow)`, hb);
    else if (!clipsOf(h.clipEl, !!h.clipSelf).scroller && (hb.l < -0.5 || hb.r > innerWidth + 0.5)) fail("arrows", "head-clipped", `${label}: arrowhead outside the ${innerWidth} px window`, hb);
    // centring between two stacked boxes
    if (src && tgt && sh.straight) {
      const vert = Math.abs(d.x) < 0.05, horiz = Math.abs(d.y) < 0.05;
      if (vert || horiz) {
        const lo = vert ? Math.max(src.b.r.l, tgt.b.r.l) : Math.max(src.b.r.t, tgt.b.r.t);
        const hi = vert ? Math.min(src.b.r.r, tgt.b.r.r) : Math.min(src.b.r.b, tgt.b.r.b);
        const narrow = vert ? Math.min(src.b.r.w, tgt.b.r.w) : Math.min(src.b.r.h, tgt.b.r.h);
        const p = vert ? tip.x : tip.y;
        if (hi - lo >= narrow * 0.5 && Math.abs(p - (lo + hi) / 2) > CENTRE) fail("arrows", "off-centre", `${label}: ${Math.round(Math.abs(p - (lo + hi) / 2))} px off the centre between ${name(src.b.el)} and ${name(tgt.b.el)} (max ${CENTRE})`, bboxOf([tip, ...base, start, { x: vert ? (lo + hi) / 2 : p, y: vert ? p : (lo + hi) / 2 }]));
      }
    }
    if (sh.straight && h.kind !== "marker") {
      const n = { x: -d.y, y: d.x };
      const off = Math.abs(dot(sub(shaftEnd, tip), n));
      if (off > AXIS) fail("arrows", "shaft-off-axis", `${label}: line is ${off.toFixed(1)} px off the arrowhead's axis`, bboxOf([tip, ...base, shaftEnd]));
    }
    // line crossing a box on its way (not its own source/target)
    for (const p of sh.sample) {
      const hitBox = boxes.find((b) => b !== (src && src.b) && b !== (tgt && tgt.b) && !notMine(b) && inside(p, b.r, 2));
      if (hitBox) { fail("arrows", "crosses-box", `${label}: line crosses ${name(hitBox.el)} at ${fmt(p)}`, bboxOf([p, { x: p.x + 1, y: p.y + 1 }, start, tip])); break; }
    }
    coverJobs.push({ c, label, hb });
  }
  for (const g of glyphs) {
    // a glyph is a connector only between two boxes (a trend ▲ in a KPI tile is just text)
    const label = `${g.label} glyph arrow`;
    const r = g.r;
    const c = { x: r.l + r.w / 2, y: r.t + r.h / 2 };
    const tipP = { x: c.x + g.d.x * r.w / 2, y: c.y + g.d.y * r.h / 2 };
    const startP = { x: c.x - g.d.x * r.w / 2, y: c.y - g.d.y * r.h / 2 };
    const skip = (b) => b.el === g.el || b.el.contains(g.el) || b.fixed;
    const tgt = ray(tipP, g.d, skip), src = ray(startP, { x: -g.d.x, y: -g.d.y }, (b) => skip(b) || (tgt && b === tgt.b));
    if (!src || !tgt) continue;
    // inside a card, a glyph connects only two boxes inside that same card (a diagram in a panel);
    // a trend arrow in a KPI tile would reach out to the next tile: that is text, not a connector
    const holder = boxes.filter((b) => !b.svg && b.el !== g.el && b.el.contains(g.el)).sort((a, b) => a.r.w * a.r.h - b.r.w * b.r.h)[0];
    if (holder && !(holder.el.contains(src.b.el) && holder.el.contains(tgt.b.el))) continue;
    stats.glyphConnectors++;
    if (Math.min(r.w, r.h) < HEAD_MIN || g.fs < 12) fail("arrows", "head-too-small", `${label}: ${Math.round(r.w)}x${Math.round(r.h)} px, font ${g.fs} px`, r);
    const cl = clippedBy(r, g.el, g.label.includes("::"));
    if (cl) fail("arrows", "head-clipped", `${label}: cut by ${name(cl)} (overflow)`, r);
    if (tgt.inside) fail("arrows", "tip-in-target", `${label}: overlaps ${name(tgt.b.el)}`, r);
    {
      const vert = g.d.x === 0;
      const lo = vert ? Math.max(src.b.r.l, tgt.b.r.l) : Math.max(src.b.r.t, tgt.b.r.t);
      const hi = vert ? Math.min(src.b.r.r, tgt.b.r.r) : Math.min(src.b.r.b, tgt.b.r.b);
      const narrow = vert ? Math.min(src.b.r.w, tgt.b.r.w) : Math.min(src.b.r.h, tgt.b.r.h);
      const p = vert ? c.x : c.y;
      if (hi - lo >= narrow * 0.5 && Math.abs(p - (lo + hi) / 2) > CENTRE) fail("arrows", "off-centre", `${label}: ${Math.round(Math.abs(p - (lo + hi) / 2))} px off the centre between ${name(src.b.el)} and ${name(tgt.b.el)}`, r);
    }
  }

  // ---------- text overflow
  const scrollerOrClip = (el) => {
    for (let e = el; e && e.nodeType === 1 && e !== document.body; e = e.parentElement) {
      const s = cs(e);
      if (/(auto|scroll)/.test(s.overflowX + s.overflowY)) return "scroll";
    }
    return null;
  };
  const blockOf = (el) => {
    let e = el;
    while (e && e.nodeType === 1 && cs(e).display === "inline" && e.parentElement) e = e.parentElement;
    return e;
  };
  const tw = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  const seenText = new Set();
  for (let n = tw.nextNode(); n; n = tw.nextNode()) {
    const el = n.parentElement;
    if (!el || !n.textContent.trim() || SKIP.has(el.tagName) || el.closest("svg") || seenText.has(el)) continue;
    if (!visible(el)) continue;
    stats.texts++;
    if (scrollerOrClip(el)) continue;
    const range = document.createRange();
    range.selectNodeContents(n);
    const rects = [...range.getClientRects()].filter((q) => q.width > 0.5 && q.height > 0.5);
    if (!rects.length) continue;
    const blk = blockOf(el);
    const br = fromDom(blk.getBoundingClientRect());
    const snippet = JSON.stringify(n.textContent.trim().slice(0, 40));
    let done = false;
    for (const q of rects) {
      const qr = fromDom(q);
      // a text rect is the font's full content area, taller than its ink (much taller for fallback
      // glyphs): allow the part above/below the em box, so only lost ink counts
      const fs = parseFloat(cs(el).fontSize) || 16;
      const clV = clippedBy(qr, el, true, Math.max(0.5, (qr.h - fs) / 2 + 1), Infinity); // lines cut top/bottom
      const clH = clV ? null : clippedBy(qr, el, true, Infinity, 0.5);                  // a line cut at the side
      const cl = clV || clH;
      if (cl && cl.closest("[data-gate-clip]")) { stats.optClip++; done = true; break; } // declared: clips like the real product (terminal pane)
      if (clH && cs(clH).textOverflow === "ellipsis") { stats.ellipsis++; done = true; break; } // one line, deliberate ellipsis
      if (cl) { fail("text", "text-cut", `${snippet} is cut off by ${name(cl)} (overflow hidden / ellipsis)`, fromDom(cl.getBoundingClientRect())); done = true; break; }
      if (qr.r > br.r + 1 || qr.l < br.l - 1) {
        fail("text", "text-overflow", `${snippet} in ${name(blk)} runs ${Math.round(Math.max(qr.r - br.r, br.l - qr.l))} px out of its box`, R(Math.min(qr.l, br.l), qr.t, Math.max(qr.r, br.r) - Math.min(qr.l, br.l), qr.h));
        done = true; break;
      }
      if (qr.r > innerWidth + 1) { fail("text", "text-cut", `${snippet} runs past the ${innerWidth} px window`, qr); done = true; break; }
    }
    if (done) { seenText.add(el); seenText.add(blk); continue; }
    // single-line truncation (text-overflow: ellipsis or plain hidden)
    if (!done) {
      const s = cs(blk);
      if (/(hidden|clip)/.test(s.overflowX) && blk.scrollWidth > blk.clientWidth + 1 && !seenText.has(blk)) {
        seenText.add(blk);
        if (s.textOverflow === "ellipsis") { stats.ellipsis++; continue; }
        if (blk.closest("[data-gate-clip]")) { stats.optClip++; continue; }
        fail("text", "text-cut", `${snippet} in ${name(blk)} is cut off (${blk.scrollWidth} px of text in ${blk.clientWidth} px)`, br);
      }
    }
  }
  // svg text: inside the rect that holds it, with padding (pipeline-map rule), and inside the svg
  for (const t of document.querySelectorAll("svg text")) {
    if (t.closest(NOSVG) || !visible(t) || !t.textContent.trim()) continue;
    stats.texts++;
    const tr = fromDom(t.getBoundingClientRect());
    const c = { x: tr.l + tr.w / 2, y: tr.t + tr.h / 2 };
    const svg = t.ownerSVGElement;
    const holder = boxes.filter((b) => b.svg && b.svg === svg && inside(c, b.r)).sort((a, b) => a.r.w * a.r.h - b.r.w * b.r.h)[0];
    const snippet = JSON.stringify(t.textContent.trim().slice(0, 40));
    if (holder && (tr.l < holder.r.l - 1 || tr.r > holder.r.r + 1 || tr.t < holder.r.t - 1 || tr.b > holder.r.b + 1))
      fail("text", "text-overflow", `${snippet} spills out of its box in the diagram`, tr);
    else {
      const cl = clippedBy(tr, t, false);
      if (cl) fail("text", "text-cut", `${snippet} is cut by ${name(cl)}`, tr);
    }
  }

  // ---------- box overlap
  const flow = boxes.filter((b) => !b.fixed && !b.floats);
  for (let i = 0; i < flow.length; i++) {
    for (let j = i + 1; j < flow.length; j++) {
      const a = flow[i], b = flow[j];
      if (!!a.svg !== !!b.svg || (a.svg && a.svg !== b.svg)) continue;
      if (a.el.contains(b.el) || b.el.contains(a.el)) continue;
      const w = Math.min(a.r.r, b.r.r) - Math.max(a.r.l, b.r.l), h = Math.min(a.r.b, b.r.b) - Math.max(a.r.t, b.r.t);
      if (w <= 1 || h <= 1) continue;
      if (a.svg) { // nested group frames inside a diagram are fine; a partial overlap is not
        const aIn = a.r.l >= b.r.l && a.r.r <= b.r.r && a.r.t >= b.r.t && a.r.b <= b.r.b;
        const bIn = b.r.l >= a.r.l && b.r.r <= a.r.r && b.r.t >= a.r.t && b.r.b <= a.r.b;
        if (aIn || bIn) continue;
      }
      fail("overlap", "box-overlap", `${name(a.el)} and ${name(b.el)} overlap by ${Math.round(w)}x${Math.round(h)} px`, R(Math.max(a.r.l, b.r.l), Math.max(a.r.t, b.r.t), w, h));
    }
  }

  // ---------- horizontal scroll
  const sw = Math.max(document.documentElement.scrollWidth, document.body.scrollWidth);
  const noX = [document.documentElement, document.body].some((e) => /(hidden|clip)/.test(cs(e).overflowX));
  if (sw > innerWidth + 1 && !noX) {
    const wide = htmlEls.filter((e) => { const r = e.getBoundingClientRect(); return r.right > innerWidth + 1 && r.width > 0 && !scrollerOrClip(e.parentElement) && !fixedChain(e); })
      .filter((e, _, list) => !list.some((o) => o !== e && o.contains(e)));
    const who = wide.slice(0, 3).map((e) => `${name(e)} to ${Math.round(e.getBoundingClientRect().right)} px`).join(", ");
    fail("hscroll", "h-scroll", `page scrolls sideways: ${sw} px wide in a ${innerWidth} px window${who ? ` (${who})` : ""}`, R(Math.max(0, innerWidth - 120), 0, sw - innerWidth + 120, Math.min(innerHeight, document.documentElement.scrollHeight)));
  }

  // ---------- covered arrowheads (last: scrolls the page)
  const connEls = connectors.flatMap((c) => [c.h.el, c.sh.el]).filter((e) => e instanceof SVGElement);
  for (const { c, label, hb } of coverJobs) {
    const h = c.h;
    const ptsFn = h.pts || (() => { const m = markerHead(h.shaft, h.startPt === h.shaft.a ? "end" : "start"); return m ? m.tri : h.tri; });
    // marker geometry was measured at scroll 0: recompute after scrolling by re-measuring the shaft
    const fresh = h.kind === "marker" ? () => {
      const el = h.shaft.el, L = el.getTotalLength();
      const at = (d) => toScreen(el, el.getPointAtLength(Math.max(0, Math.min(L, d))));
      const end = h.startPt === h.shaft.a ? "end" : "start";
      const sh2 = { ...h.shaft, a: at(0), b: at(L), aIn: at(2), bIn: at(L - 2) };
      return (markerHead(sh2, end) || h).tri;
    } : ptsFn;
    // another connector drawn over this head (fan-in arrows sharing a tip) is not a cover
    const by = hitAt(h.kind === "marker" ? h.shaft.el : h.el, fresh, [...h.allowed, c.sh.el, ...(c.sh.allowed || []), ...connEls]);
    if (by) fail("arrows", "head-covered", `${label}: arrowhead is under ${name(by)}`, hb);
  }
  window.scrollTo({ left: 0, top: 0, behavior: "instant" });
  pe.remove();
  return JSON.stringify({ fails, stats });
})()
