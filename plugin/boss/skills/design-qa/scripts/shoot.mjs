#!/usr/bin/env node
// Phone-true screenshots for design-qa. Headless Chrome's --window-size cannot go below
// 500 px, so this drives Chrome over CDP: Emulation.setDeviceMetricsOverride gives a real
// 390 px viewport, Emulation.setEmulatedMedia gives prefers-color-scheme dark (the page's
// own dark mode, as the user's Mac shows it; data-theme is never touched).
// Node 22+ (global fetch + WebSocket), no dependencies. Chrome is always closed at the end.
//
// usage: node shoot.mjs <url|file> <outdir> [--widths 390,1440] [--schemes light,dark]
//                       [--height 900] [--scale 1] [--wait 1000]
// writes <outdir>/w<W>-<scheme>.png (first screen) and w<W>-<scheme>-full.png (whole page)
// --wait: ms to let the page settle after load (animations, fetched data)
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

const args = process.argv.slice(2);
const opt = (name, def) => {
  const i = args.indexOf(`--${name}`);
  if (i < 0) return def;
  const v = args[i + 1] ?? "";
  args.splice(i, 2);
  return v;
};
const widths = opt("widths", "390,1440").split(",").map(Number);
const schemes = opt("schemes", "light,dark").split(",");
const height = Number(opt("height", "900"));
const scale = Number(opt("scale", "1"));
const settle = Number(opt("wait", "1000"));
const [target, outDir] = args;
if (!target || !outDir || widths.some((w) => !(w > 0)) || !(height > 0) || !(scale > 0) || !(settle >= 0)
    || schemes.some((s) => s !== "light" && s !== "dark")) {
  console.error("usage: node shoot.mjs <url|file> <outdir> [--widths 390,1440] [--schemes light,dark] [--height 900] [--scale 1] [--wait 1000]");
  process.exit(2);
}
if (typeof WebSocket === "undefined") {
  console.error(`needs Node 22+ (global WebSocket); this is ${process.version}`);
  process.exit(1);
}
const url = /^[a-z]+:/i.test(target) ? target : pathToFileURL(path.resolve(target)).href;
const chrome = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
if (!fs.existsSync(chrome)) {
  console.error(`no Chrome at ${chrome} (set CHROME=<path>)`);
  process.exit(1);
}
// Chrome shoots an error page as happily as a real one: refuse an HTTP error status up front.
// No answer (slow cold start, fetch refused) is left to Chrome; URLs with user:pass@ are skipped.
if (/^https?:/i.test(url) && !new URL(url).username) {
  const status = await fetch(url, { signal: AbortSignal.timeout(30_000) }).then((r) => r.status, () => 0);
  if (status >= 400) { console.error(`shoot: ${url} answered ${status}`); process.exit(1); }
}
fs.mkdirSync(outDir, { recursive: true });

// Chrome and its temp profile go away on every exit path: done, error, timeout, Ctrl-C.
const profile = fs.mkdtempSync(path.join(os.tmpdir(), "cdp-shoot-"));
let proc;
let done = false;
const cleanup = () => {
  try { proc?.kill("SIGKILL"); } catch {}
  try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
};
process.on("exit", cleanup); // last resort; finish() below closes Chrome gracefully first
// Ask Chrome to quit and wait (max 3 s) so no helper process outlives the script.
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
const fail = (msg) => { console.error(`shoot: ${msg}`); return finish(1); };
// Watchdog per shot (re-armed before each), so many widths on a slow page still finish.
let watchdog;
const arm = () => {
  clearTimeout(watchdog);
  watchdog = setTimeout(() => fail("a shot took over 60 s"), 60_000);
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
for (let i = 0; i < 50 && !page; i++) { // the about:blank tab can show up a moment after the port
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
const evaluate = async (expression) =>
  (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result.value;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

try {
  await send("Page.enable");
  for (const w of widths) {
    // phone widths: mobile layout (viewport meta honoured) and touch, so (pointer: coarse) and
    // (hover: none) rules apply as on a phone
    const mobile = w < 600;
    await send("Emulation.setDeviceMetricsOverride", { width: w, height, deviceScaleFactor: scale, mobile });
    await send("Emulation.setTouchEmulationEnabled", { enabled: mobile, maxTouchPoints: 5 });
    for (const scheme of schemes) {
      arm();
      await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: scheme }] });
      await send("Page.navigate", { url: "about:blank" }); // so a #fragment URL reloads too
      const nav = await send("Page.navigate", { url });
      if (nav.errorText) throw new Error(`cannot load ${url}: ${nav.errorText}`);
      // wait for load (max 15 s) and web fonts (max 3 s); a page that never finishes still gets shot
      for (let t = 0; t < 150 && await evaluate("document.readyState") !== "complete"; t++) await sleep(100);
      await evaluate("Promise.race([document.fonts ? document.fonts.ready : 1, new Promise((r) => setTimeout(r, 3000))]).then(() => 1)");
      await sleep(settle);
      const [iw, sw, sh, meta] = JSON.parse(await evaluate(`JSON.stringify([innerWidth,
        Math.max(document.documentElement.scrollWidth, document.body ? document.body.scrollWidth : 0),
        Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0),
        !!document.querySelector('meta[name="viewport"]')])`));
      const base = path.join(outDir, `w${w}-${scheme}`);
      const first = await send("Page.captureScreenshot", { format: "png" });
      fs.writeFileSync(`${base}.png`, Buffer.from(first.data, "base64"));
      // whole page without resizing the viewport, so 100vh sections keep their real height;
      // clip is in page px, zoomed so the layout width maps to <w> image px (a page without a
      // viewport meta lays out at 980); content wider than the layout shows as extra width
      const zoom = w / iw;
      const full = await send("Page.captureScreenshot", { format: "png", captureBeyondViewport: true,
        clip: { x: 0, y: 0, width: Math.max(sw, iw), height: Math.min(Math.max(sh, height / zoom), 16000 / zoom / scale), scale: zoom } });
      fs.writeFileSync(`${base}-full.png`, Buffer.from(full.data, "base64"));
      const note = iw === w ? "" : meta
        ? `  (page is ${iw} px wide: content or the viewport meta's width is wider than the ${w} px screen)`
        : `  (page lays out at ${iw} px: no <meta name="viewport">)`;
      console.log(`w${w} ${scheme.padEnd(5)} innerWidth=${iw} height=${sh} -> ${base}.png, ${base}-full.png${note}`);
    }
  }
} catch (e) {
  await fail(e.message);
}
ws.close();
await finish(0);
