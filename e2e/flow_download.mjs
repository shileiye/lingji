import { chromium } from 'playwright-core';
import fs from 'fs';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
const browser = await chromium.launch({
  executablePath: CHROME,
  headless: true,
  args: ['--no-sandbox', '--proxy-server=http://127.0.0.1:9018'],
});
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log('[console.error]', m.text().slice(0, 300)); } });
page.on('pageerror', (e) => { errors.push(String(e)); console.log('[pageerror]', String(e).slice(0, 300)); });
async function enableSemantics() {
  for (let i = 0; i < 60; i++) {
    const done = await page.evaluate(() => { const p = document.querySelector('flt-semantics-placeholder'); if (p) { p.click(); return false; } return document.querySelectorAll('flt-semantics').length > 8; });
    if (done) break;
    await page.waitForTimeout(400);
  }
  await page.waitForTimeout(700);
}
async function buttons() {
  return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics[role="button"]')).map((e) => { const r = e.getBoundingClientRect(); return { text: (e.getAttribute('aria-label') || e.textContent || '').trim(), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), w: Math.round(r.width), h: Math.round(r.height), top: Math.round(r.y), left: Math.round(r.x) }; }));
}
async function texts() { return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean)); }
async function hasButton(part) { return (await buttons()).some((b) => b.text.includes(part)); }
async function waitFor(fn, timeout = 20000, step = 500) { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; }
await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
await enableSemantics();
console.log('ready:', await waitFor(async () => await hasButton('开始录音'), 30000, 500));
// open library
const chip = (await buttons()).find((b) => b.text.includes('自动识别 · 中文'));
await page.mouse.click(chip.x, chip.y);
await page.waitForTimeout(1200);
let bs = await buttons();
const dl = bs.filter((b) => b.text.includes('下载并加载') && b.top > 250 && b.top < 450).sort((a, b) => a.top - b.top)[0];
if (!dl) { console.log('no download button', JSON.stringify(bs.map((b) => [b.text.slice(0, 20), b.top]))); await browser.close(); process.exit(1); }
console.log('clicking:', JSON.stringify(dl.text.replace(/\n/g, ' | ')), dl.x, dl.y);
await page.mouse.click(dl.x, dl.y);
const t0 = Date.now();
let lastLog = 0, done = false;
while (Date.now() - t0 < 420000) {
  await page.waitForTimeout(1000);
  const m = (await texts()).join(' ').replace(/\s+/g, ' ');
  const prog = m.match(/正在下载[^。]{0,120}/)?.[0] || '';
  const loaded = m.includes('已加载') && !m.includes('正在下载');
  if (Date.now() - lastLog > 8000) { console.log(`[${Math.round((Date.now() - t0) / 1000)}s]`, prog.slice(0, 120) || m.match(/读取内置模型|解压模型|热加载中|正在下载/)?.[0] || '...'); lastLog = Date.now(); }
  if (Date.now() - t0 > 9000 && Date.now() - t0 < 14000) await page.screenshot({ path: `${outDir}/download_progress.png` });
  if (loaded && Date.now() - t0 > 3000) { done = true; break; }
}
console.log('done:', done, 'in', Math.round((Date.now() - t0) / 1000), 's');
await page.waitForTimeout(1000);
await page.screenshot({ path: `${outDir}/download_done.png` });
const cacheInfo = await page.evaluate(async () => { const keys = await caches.keys(); const c = await caches.open('lingji-models-v1'); const reqs = await c.keys(); return { keys, entries: reqs.map((r) => r.url) }; });
console.log('cache:', JSON.stringify(cacheInfo));
console.log('errors:', errors.length, errors.slice(0, 5));
await browser.close();
