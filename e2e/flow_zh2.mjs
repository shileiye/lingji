import { chromium } from 'playwright-core';
import fs from 'fs';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
fs.mkdirSync(outDir, { recursive: true });

const browser = await chromium.launch({
  executablePath: CHROME,
  headless: true,
  args: [
    '--use-fake-ui-for-media-stream',
    '--use-fake-device-for-media-stream',
    '--use-file-for-fake-audio-capture=E:/Code/AIWork/tinyasr/test_samples/zh_meeting.wav',
    '--autoplay-policy=no-user-gesture-required',
    '--no-sandbox',
  ],
});
const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
await ctx.addInitScript(() => {
  const Orig = window.Audio;
  window.__audios = [];
  window.Audio = function (...args) {
    const a = new Orig(...args);
    window.__audios.push(a);
    return a;
  };
  window.Audio.prototype = Orig.prototype;
});
const page = await ctx.newPage();
const errors = [];
page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log('[console.error]', m.text().slice(0, 300)); } });
page.on('pageerror', (e) => { errors.push(String(e)); console.log('[pageerror]', String(e).slice(0, 400)); });

async function enableSemantics() {
  for (let i = 0; i < 50; i++) {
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
async function clickButton(part, { last = false, index = 0 } = {}) {
  const bs = await buttons();
  const cands = bs.filter((b) => b.text.includes(part) && b.w > 0 && b.h > 0);
  const b = last ? cands[cands.length - 1] : cands[index];
  if (!b) throw new Error('button not found: ' + part + ' in ' + JSON.stringify(bs.map((x) => x.text)));
  console.log('click:', JSON.stringify(b.text).replace(/\\n/g, ' | ').slice(0, 50), '@', b.x, b.y);
  await page.mouse.click(b.x, b.y);
}
async function texts() {
  return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean));
}
async function audioState() {
  return page.evaluate(() => { const a = (window.__audios || [])[(window.__audios || []).length - 1]; return a ? { time: +a.currentTime.toFixed(2), duration: +(isFinite(a.duration) ? a.duration : 0).toFixed(2), paused: a.paused, rate: a.playbackRate, src: a.src.slice(0, 24) } : null; });
}
async function hasButton(part) { return (await buttons()).some((b) => b.text.includes(part)); }
async function waitFor(fn, timeout = 15000, step = 300) { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; }

await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
await enableSemantics();
console.log('ready:', await waitFor(async () => await hasButton('开始录音'), 30000, 500));
await clickButton('开始录音');
await page.waitForTimeout(7000);
await page.screenshot({ path: `${outDir}/zh2_01_rec7s.png` });
await page.waitForTimeout(15500);
await page.screenshot({ path: `${outDir}/zh2_02_rec22s.png` });
await clickButton('停止录音');
console.log('finalized:', await waitFor(async () => (await hasButton('播放录音')) && !(await hasButton('停止录音')), 12000, 400));
await page.waitForTimeout(1500);
await page.screenshot({ path: `${outDir}/zh2_03_playback.png` });
const ts = await texts();
const merged = ts.filter((t) => t.includes('从这句开始播放')).sort((a, b) => b.length - a.length)[0] || '';
console.log('TRANSCRIPT:\n' + merged.replace(/从这句开始播放\n?/g, '\n').slice(0, 800));

// 1) click a later word
const bs = await buttons();
const lyricWords = bs.filter((b) => b.left > 300 && b.left < 800 && b.top > 130 && b.top < 560 && b.text.length <= 8 && !b.text.includes('从这句') && !b.text.includes('开始录音'));
console.log('lyric word buttons:', lyricWords.length, JSON.stringify(lyricWords.slice(0, 12).map((b) => b.text)));
const target = lyricWords.find((b) => /发布|测试|产品|版本|计划/.test(b.text)) || lyricWords[Math.floor(lyricWords.length * 0.6)];
if (target) {
  console.log('click word:', target.text, target.x, target.y);
  await page.mouse.click(target.x, target.y);
  await page.waitForTimeout(1500);
  console.log('after word click audio:', JSON.stringify(await audioState()));
  await page.screenshot({ path: `${outDir}/zh2_04_word_click.png` });
  // 2) pause
  if (await hasButton('暂停播放')) {
    await clickButton('暂停播放');
    await page.waitForTimeout(700);
  }
  console.log('after pause audio:', JSON.stringify(await audioState()));
  const before = await audioState();
  // 3) scroll lyrics down, expect audio seek
  await page.mouse.move(620, 360);
  await page.mouse.wheel(0, 520);
  await page.waitForTimeout(1400);
  const afterDown = await audioState();
  console.log('after wheel down:', JSON.stringify(afterDown), 'delta:', (afterDown.time - before.time).toFixed(2));
  await page.screenshot({ path: `${outDir}/zh2_05_scroll_seek.png` });
  await page.mouse.wheel(0, -900);
  await page.waitForTimeout(1400);
  const afterUp = await audioState();
  console.log('after wheel up:', JSON.stringify(afterUp), 'delta:', (afterUp.time - afterDown.time).toFixed(2));
  // 4) play, check time advances and speed cycle
  await clickButton('播放录音');
  await page.waitForTimeout(1800);
  console.log('after play audio:', JSON.stringify(await audioState()));
  await page.screenshot({ path: `${outDir}/zh2_06_playing.png` });
  if (await hasButton('切换播放速度')) {
    await clickButton('切换播放速度');
    await page.waitForTimeout(400);
    console.log('after speed click:', JSON.stringify(await audioState()));
  }
}
console.log('errors:', errors.length, errors.slice(0, 5));
await browser.close();
