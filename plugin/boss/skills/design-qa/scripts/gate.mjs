#!/usr/bin/env node
// Geometry gate for design-qa: loads a page in headless Chrome at real phone and laptop widths
// (CDP device emulation, like shoot.mjs) and fails on broken connectors (arrows), text overflow,
// box overlap and horizontal scroll. Prints every failure, one RESULT line per width and a final
// RESULT line, and writes a zoomed crop of each failure. Exit 0 = all counts 0, 1 = failures,
// 2 = usage. Node 22+, no dependencies. The page file is never changed.
//
// usage: node gate.mjs <url|file> <outdir> [--widths 390,1440] [--schemes light] [--wait 1000] [--height 900]
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL, fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const opt = (name, def) => {
  const i = args.indexOf(`--${name}`);
  if (i < 0) return def;
  const v = args[i + 1] ?? "";
  args.splice(i, 2);
  return v;
};
const widths = opt("widths", "390,1440").split(",").map(Number);
const schemes = opt("schemes", "light").split(",");
const height = Number(opt("height", "900"));
const settle = Number(opt("wait", "1000"));
const [target, outDir] = args;
if (args.length !== 2 || args.some((a) => a.startsWith("--")) || !target || !outDir || widths.some((w) => !(w > 0)) || !(height > 0) || !(settle >= 0)
    || schemes.some((s) => s !== "light" && s !== "dark")) {
  console.error("usage: node gate.mjs <url|file> <outdir> [--widths 390,1440] [--schemes light] [--wait 1000] [--height 900]");
  process.exit(2);
}
if (typeof WebSocket === "undefined") {
  console.error(`needs Node 22+ (global WebSocket); this is ${process.version}`);
  process.exit(2);
}
const PROBE = fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), "probe.js"), "utf8");
const url = /^[a-z]+:/i.test(target) ? target : pathToFileURL(path.resolve(target)).href;
const chrome = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
if (!fs.existsSync(chrome)) {
  console.error(`no Chrome at ${chrome} (set CHROME=<path>)`);
  process.exit(2);
}
if (/^https?:/i.test(url) && !new URL(url).username) {
  const status = await fetch(url, { signal: AbortSignal.timeout(30_000) }).then((r) => r.status, () => 0);
  if (status >= 400) { console.error(`gate: ${url} answered ${status}`); process.exit(2); }
}
fs.mkdirSync(outDir, { recursive: true });
for (const f of fs.readdirSync(outDir)) if (/^gate-w\d+-.*\.png$/.test(f)) fs.rmSync(path.join(outDir, f)); // no stale crops

const profile = fs.mkdtempSync(path.join(os.tmpdir(), "cdp-gate-"));
let proc;
let done = false;
const cleanup = () => {
  try { proc?.kill("SIGKILL"); } catch {}
  try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
};
process.on("exit", cleanup);
const finish = async (code) => {
  done = true;
  if (proc && proc.exitCode === null && proc.signalCode === null) {
    const exited = new Promise((r) => proc.once("exit", r));
    proc.kill("SIGTERM");
    await Promise.race([exited, new Promise((r) => setTimeout(r, 3000))]);
  }
  process.exit(code);
};
for (const [sig, n] of [["SIGINT", 2], ["SIGTERM", 15], ["SIGHUP", 1]]) process.on(sig, () => finish(128 + n));
const fail = (msg) => { console.error(`gate: ${msg}`); return finish(2); };
let watchdog;
const arm = () => {
  clearTimeout(watchdog);
  watchdog = setTimeout(() => fail("one width took over 90 s"), 90_000);
  watchdog.unref();
};
arm();

proc = spawn(chrome, ["--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
  "--no-default-browser-check", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "about:blank"],
  { stdio: ["ignore", "ignore", "pipe"] });
proc.on("exit", (code) => { if (!done) fail(`Chrome exited early (code ${code})`); });
const browserWs = await new Promise((resolve) => {
  let buf = "";
  proc.stderr.on("data", (d) => {
    buf += d;
    const m = buf.match(/(ws:\/\/\S+)\s/);
    if (m) resolve(m[1]);
  });
});
const port = new URL(browserWs).port;
let page;
for (let i = 0; i < 50 && !page; i++) {
  const tabs = await fetch(`http://127.0.0.1:${port}/json`).then((r) => r.json()).catch(() => []);
  page = tabs.find((t) => t.type === "page");
  if (!page) await new Promise((r) => setTimeout(r, 100));
}
if (!page) await fail("Chrome opened no page");
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = () => reject(new Error("CDP connect failed")); })
  .catch((e) => fail(e.message));
let nextId = 0;
const pending = new Map();
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) {
    const { resolve, reject } = pending.get(m.id);
    pending.delete(m.id);
    m.error ? reject(new Error(`${m.error.message}`)) : resolve(m.result);
  }
};
const send = (method, params = {}) => new Promise((resolve, reject) => {
  const id = ++nextId;
  pending.set(id, { resolve, reject });
  ws.send(JSON.stringify({ id, method, params }));
});
const evaluate = async (expression) => {
  const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  if (r.exceptionDetails) throw new Error(`in-page error: ${r.exceptionDetails.exception?.description || r.exceptionDetails.text}`);
  return r.result.value;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const load = async () => {
  await send("Page.navigate", { url: "about:blank" });
  const nav = await send("Page.navigate", { url });
  if (nav.errorText) throw new Error(`cannot load ${url}: ${nav.errorText}`);
  for (let t = 0; t < 150 && await evaluate("document.readyState") !== "complete"; t++) await sleep(100);
  await evaluate("Promise.race([document.fonts ? document.fonts.ready : 1, new Promise((r) => setTimeout(r, 3000))]).then(() => 1)");
  await sleep(settle);
};

// Pseudo-elements have no getBoundingClientRect: tag their hosts, then read each ::before/::after
// border box over CDP (DOM.getBoxModel takes pseudo-element node ids).
const measurePseudos = async () => {
  await evaluate(`(() => { let n = 0; window.scrollTo({left: 0, top: 0, behavior: "instant"});
    for (const el of document.body.querySelectorAll("*")) for (const w of ["::before", "::after"]) {
      const c = getComputedStyle(el, w).content;
      if (c && c !== "none" && c !== "normal" && !el.hasAttribute("data-gq-id")) el.setAttribute("data-gq-id", String(n++));
    } return n; })()`);
  const { root } = await send("DOM.getDocument", { depth: -1 });
  const out = {};
  const walk = async (node) => {
    if (node.pseudoElements && node.attributes) {
      const a = node.attributes, i = a.indexOf("data-gq-id");
      if (i >= 0) {
        const id = a[i + 1];
        for (const p of node.pseudoElements) {
          if (p.pseudoType !== "before" && p.pseudoType !== "after") continue;
          try {
            const { model } = await send("DOM.getBoxModel", { nodeId: p.nodeId });
            const q = model.border;
            const xs = [q[0], q[2], q[4], q[6]], ys = [q[1], q[3], q[5], q[7]];
            (out[id] ||= {})[p.pseudoType] = [Math.min(...xs), Math.min(...ys), Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys)];
          } catch {} // display:none pseudo: no box
        }
      }
    }
    for (const c of node.children || []) await walk(c);
    if (node.contentDocument) return; // iframes: out of scope
  };
  await walk(root);
  return out;
};

const total = { arrows: 0, text: 0, overlap: 0, hscroll: 0 };
const CATS = ["arrows", "text", "overlap", "hscroll"];
try {
  await send("Page.enable");
  await send("DOM.enable");
  for (const w of widths) {
    const mobile = w < 600;
    await send("Emulation.setDeviceMetricsOverride", { width: w, height, deviceScaleFactor: 1, mobile });
    await send("Emulation.setTouchEmulationEnabled", { enabled: mobile, maxTouchPoints: 5 });
    for (const scheme of schemes) {
      arm();
      await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: scheme }] });
      await load();
      const tag = `w${w}${schemes.length > 1 ? "-" + scheme : ""}`;
      const iw = await evaluate("innerWidth");
      const pseudo = await measurePseudos();
      await evaluate(`window.__gqPseudo = ${JSON.stringify(pseudo)}; 1`);
      const res = JSON.parse(await evaluate(PROBE));
      // A page that lays out wider than the screen (no viewport meta, or a min-width) breaks on a
      // phone even when the gate's own checks pass: count it as horizontal scroll.
      if (iw !== w) res.fails.unshift({ cat: "hscroll", kind: "layout-width", rect: [0, 0, Math.min(iw, 600), 200],
        msg: `page lays out at ${iw} px, not ${w} px (${await evaluate("!!document.querySelector('meta[name=viewport]')") ? "content wider than the screen" : "no <meta name=viewport>"})` });
      const s = res.stats;
      console.log(`gate ${tag}: innerWidth=${iw}, ${s.arrows} arrows + ${s.glyphs} arrow glyphs, ${s.boxes} boxes, ${s.texts} texts checked${s.ignoredHeads ? `, ${s.ignoredHeads} lone triangles ignored (no line)` : ""}${s.ellipsis ? `, ${s.ellipsis} ellipsis truncations not counted (check the full text is reachable)` : ""}${s.optClip ? `, ${s.optClip} clipped texts inside data-gate-clip not counted (name them in the log)` : ""}`);
      const count = { arrows: 0, text: 0, overlap: 0, hscroll: 0 };
      if (res.fails.length) await load(); // fresh layout (the probe scrolled) for the crops
      let k = 0;
      for (const f of res.fails) {
        count[f.cat]++;
        k++;
        let crop = "";
        if (k <= 40) {
          const [x, y, cw, ch] = f.rect;
          const pad = 24, cwp = Math.max(cw + 2 * pad, 160), chp = Math.max(ch + 2 * pad, 100);
          const cx = Math.max(0, x + cw / 2 - cwp / 2), cy = Math.max(0, y + ch / 2 - chp / 2);
          const shot = await send("Page.captureScreenshot", { format: "png", captureBeyondViewport: true,
            clip: { x: cx, y: cy, width: Math.min(cwp, 2400), height: Math.min(chp, 1600), scale: 3 } });
          crop = path.join(outDir, `gate-${tag}-${String(k).padStart(2, "0")}-${f.kind}.png`);
          fs.writeFileSync(crop, Buffer.from(shot.data, "base64"));
        }
        console.log(`  FAIL ${f.cat}/${f.kind} ${tag}: ${f.msg}${crop ? `\n       crop: ${crop}` : ""}`);
      }
      for (const c of CATS) total[c] += count[c];
      console.log(`RESULT ${tag} arrows/text-overflow/box-overlap/h-scroll = ${CATS.map((c) => count[c]).join("/")}`);
    }
  }
} catch (e) {
  await fail(e.message);
}
const bad = CATS.some((c) => total[c]);
console.log(`RESULT arrows/text-overflow/box-overlap/h-scroll = ${CATS.map((c) => total[c]).join("/")} at ${widths.join(",")} -> ${bad ? "FAIL: page is not done, fix and rerun" : "PASS"}`);
ws.close();
await finish(bad ? 1 : 0);
