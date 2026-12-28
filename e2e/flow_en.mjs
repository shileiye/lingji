import { chromium } from 'playwright-core';
import fs from 'fs';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
const MODEL_FILE = 'E:/Code/AIWork/tinyasr/test_samples/en-ru-uk.tzf.gz';
const browser = await chromium.launch({
  executablePath: CHROME,
  headless: true,
  args: [
    '--use-fake-ui-for-media-stream',
    '--use-fake-device-for-media-stream',
    '--use-file-for-fake-audio-capture=E:/Code/AIWork/tinyasr/test_samples/en_meeting.wav',
    '--autoplay-policy=no-user-gesture-required',
    '--no-sandbox',
  ],
});
const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
await ctx.addInitScript(() => {
  const Orig = window.Audio;
  window.__audios = [];
  window.Audio = function (...args) { const a = new Orig(...args); window.__audios.push(a); return a; };
  window.Audio.prototype = Orig.prototype;
});
const page = await ctx.newPage();
const errors = [];
const downloads = [];
// Intercept remote model downloads and serve the locally downloaded copy, while still
// exercising the engine's remote URL / progress / cache path.
await page.route('**/*en-ru-uk.tzf.gz', async (route) => {
  const url = route.request().url();
  downloads.push(url);
  console.log('[route] serve model for', url);
  const body = fs.readFileSync(MODEL_FILE);
  await route.fulfill({ status: 200, headers: { 'content-type': 'application/gzip', 'content-length': String(body.length), 'access-control-allow-origin': '*' }, body });
});
page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log('[console.error]', m.text().slice(0, 300)); } });
page.on('pageerror', (e) => { errors.push(String(e)); console.log('[pageerror]', String(e).slice(0, 400)); });

async function enableSemantics() {
  for (let i = 0; i < 60; i++) {
    const done = await page.evaluate(() => {
      const p = document.querySelector('flt-semantics-placeholder');
      if (p) { p.click(); return false; }
      return document.querySelectorAll('flt-semantics').length > 8;
    });
    if (done) break;
    await page.waitForTimeout(400);
  }
  await page.waitForTimeout(700);
}
async function buttons() {
  return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics[role="button"]')).map((e) => {
    const r = e.getBoundingClientRect();
    return { text: (e.getAttribute('aria-label') || e.textContent || '').trim(), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), w: Math.round(r.width), h: Math.round(r.height), left: Math.round(r.x), top: Math.round(r.y) };
  }));
}
async function clickButton(part, { last = false } = {}) {
  const cands = (await buttons()).filter((b) => b.text.includes(part) && b.w > 0 && b.h > 0);
  const b = last ? cands[cands.length - 1] : cands[0];
  if (!b) throw new Error('button not found: ' + part + ' in ' + JSON.stringify((await buttons()).map((x) => x.text)));
  console.log('click:', JSON.stringify(b.text).replace(/\\n/g, ' | ').slice(0, 60), '@', b.x, b.y);
  await page.mouse.click(b.x, b.y);
}
async function texts() {
  return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean));
}
async function hasButton(part) { return (await buttons()).some((b) => b.text.includes(part)); }
async function waitFor(fn, timeout = 20000, step = 300) { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; }
async function merged() { return (await texts()).sort((a, b) => b.length - a.length)[0] || ''; }

await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
await enableSemantics();
console.log('ready:', await waitFor(async () => await hasButton('开始录音'), 30000, 500));
await clickButton('开始录音');
await page.waitForTimeout(2600);
await page.screenshot({ path: `${outDir}/en_01_detecting.png` });
console.log('at 2.6s:', (await merged()).match(/检测到[^。]{0,80}/)?.[0] || (await merged()).slice(0, 300));
// wait for switch + model load
console.log('switched:', await waitFor(async () => (await merged()).includes('已切换到 英语') || (await merged()).includes('已切换到英语'), 25000, 400));
await page.waitForTimeout(6500);
await page.screenshot({ path: `${outDir}/en_02_switched_recording.png` });
console.log('after switch merged snippet:', (await merged()).slice(0, 600));
await clickButton('停止录音');
console.log('finalized:', await waitFor(async () => (await hasButton('播放录音')) && !(await hasButton('停止录音')), 15000, 400));
await page.waitForTimeout(1800);
await page.screenshot({ path: `${outDir}/en_03_done.png` });
const m = await merged();
console.log('ENGLISH TRANSCRIPT:\n' + m.replace(/从这句开始播放\n?/g, '\n').slice(0, 1000));
// Open library to verify model marked loaded & cached
await clickButton('自动识别 · 英语');
await page.waitForTimeout(1000);
await page.screenshot({ path: `${outDir}/en_04_library_loaded.png` });
const bs = await buttons();
console.log('library top buttons:', JSON.stringify(bs.filter((b) => b.left > 250 && b.left < 800 && b.top > 180 && b.top < 420).map((b) => b.text.replace(/\\n/g, ' | ').slice(0, 70))));
console.log('downloads served:', JSON.stringify(downloads));
console.log('errors:', errors.length, errors.slice(0, 5));
await browser.close();
