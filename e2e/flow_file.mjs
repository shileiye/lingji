import { chromium } from 'playwright-core';
import fs from 'fs';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
const browser = await chromium.launch({ executablePath: CHROME, headless: true, args: ['--autoplay-policy=no-user-gesture-required', '--no-sandbox'] });
const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
await ctx.addInitScript(() => {
  const Orig = window.Audio;
  window.__audios = [];
  window.Audio = function (...args) { const a = new Orig(...args); window.__audios.push(a); return a; };
  window.Audio.prototype = Orig.prototype;
});
const page = await ctx.newPage();
const errors = [];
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
async function clickButton(part, { filter = null, last = false } = {}) {
  let bs = (await buttons()).filter((b) => b.text.includes(part) && b.w > 0 && b.h > 0);
  if (filter) bs = bs.filter(filter);
  const b = last ? bs[bs.length - 1] : bs[0];
  if (!b) throw new Error('button not found: ' + part + ' in ' + JSON.stringify((await buttons()).map((x) => x.text)));
  console.log('click:', JSON.stringify(b.text).replace(/\\n/g, ' | ').slice(0, 50), '@', b.x, b.y);
  await page.mouse.click(b.x, b.y);
}
async function texts() {
  return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean));
}
async function audioState() {
  return page.evaluate(() => { const a = (window.__audios || [])[(window.__audios || []).length - 1]; return a ? { time: +a.currentTime.toFixed(2), duration: +(isFinite(a.duration) ? a.duration : 0).toFixed(2), paused: a.paused, src: a.src.slice(0, 24) } : null; });
}
async function hasButton(part) { return (await buttons()).some((b) => b.text.includes(part)); }
async function waitFor(fn, timeout = 20000, step = 400) { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; }

await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
await enableSemantics();
console.log('ready:', await waitFor(async () => await hasButton('开始录音'), 30000, 500));

// Import audio via file chooser
const chooserPromise = page.waitForEvent('filechooser');
await clickButton('导入音频或视频', { filter: (b) => b.top < 120 });
const chooser = await chooserPromise;
await chooser.setFiles('E:/Code/AIWork/tinyasr/test_samples/zh_meeting.mp3');
await page.waitForTimeout(2500);
await page.screenshot({ path: `${outDir}/file_01_transcribing.png` });
console.log('done:', await waitFor(async () => (await hasButton('播放录音')) && (await texts()).some((t) => t.includes('转写完成')), 30000, 500));
await page.waitForTimeout(800);
await page.screenshot({ path: `${outDir}/file_02_done.png` });
const merged = (await texts()).filter((t) => t.includes('从这句开始播放')).sort((a, b) => b.length - a.length)[0] || '';
console.log('FILE TRANSCRIPT:\n' + merged.replace(/从这句开始播放\n?/g, '\n').slice(0, 1200));
console.log('audio after file:', JSON.stringify(await audioState()));
const bs = await buttons();
const lyricWords = bs.filter((b) => b.left > 300 && b.left < 800 && b.top > 130 && b.top < 560 && b.text.length <= 8 && !b.text.includes('从这句') && !b.text.includes('开始录音'));
const target = lyricWords.find((b) => /发布|计划|测试|验收/.test(b.text)) || lyricWords[Math.floor(lyricWords.length * 0.65)];
if (target) {
  await page.mouse.click(target.x, target.y);
  await page.waitForTimeout(1300);
  console.log('after clicking word', JSON.stringify(target.text), JSON.stringify(await audioState()));
  await page.screenshot({ path: `${outDir}/file_03_word_click.png` });
}

// Reload and verify history + audio persistence
await page.reload({ waitUntil: 'domcontentloaded' });
await enableSemantics();
console.log('ready after reload:', await waitFor(async () => await hasButton('开始录音'), 30000, 500));
const hist = (await buttons()).filter((b) => b.text.includes('zh_meeting'));
console.log('history buttons:', JSON.stringify(hist.map((b) => b.text.replace(/\\n/g, ' | '))));
if (hist.length) {
  await page.mouse.click(hist[0].x, hist[0].y);
  await page.waitForTimeout(1600);
  console.log('loaded history buttons:', JSON.stringify((await buttons()).map((b) => b.text.slice(0, 20))));
  const before = await audioState();
  console.log('history audio:', JSON.stringify(before));
  await page.screenshot({ path: `${outDir}/file_04_history_loaded.png` });
  if (await hasButton('播放录音')) {
    await clickButton('播放录音');
    await page.waitForTimeout(1600);
    console.log('history after play:', JSON.stringify(await audioState()));
  }
}

// Model library dialog
if (await hasButton('自动识别 · 中文')) {
  await clickButton('自动识别 · 中文');
  await page.waitForTimeout(1200);
  await page.screenshot({ path: `${outDir}/file_05_library.png` });
  console.log('library buttons:', JSON.stringify((await buttons()).map((b) => b.text.replace(/\\n/g, ' | ').slice(0, 30)).slice(-20)));
}
console.log('errors:', errors.length, errors.slice(0, 5));
await browser.close();
