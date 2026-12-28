import { chromium } from 'playwright-core';
import fs from 'fs';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
const browser = await chromium.launch({ executablePath: CHROME, headless: true, args: ['--autoplay-policy=no-user-gesture-required', '--no-sandbox'] });

async function setupPage(ctx) {
  await ctx.addInitScript(() => {
    const Orig = window.Audio;
    window.__audios = [];
    window.Audio = function (...args) { const a = new Orig(...args); window.__audios.push(a); return a; };
    window.Audio.prototype = Orig.prototype;
  });
  const page = await ctx.newPage();
  const errors = [];
  page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log('[console.error]', m.text().slice(0, 250)); } });
  page.on('pageerror', (e) => { errors.push(String(e)); console.log('[pageerror]', String(e).slice(0, 250)); });
  return { page, errors };
}
function helpers(page) {
  async function enableSemantics() {
    for (let i = 0; i < 70; i++) {
      const done = await page.evaluate(() => { const p = document.querySelector('flt-semantics-placeholder'); if (p) { p.click(); return false; } return document.querySelectorAll('flt-semantics').length > 8; });
      if (done) break; await page.waitForTimeout(350);
    }
    await page.waitForTimeout(650);
  }
  const buttons = () => page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics[role="button"]')).map((e) => { const r = e.getBoundingClientRect(); return { text: (e.getAttribute('aria-label') || e.textContent || '').trim(), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), w: Math.round(r.width), h: Math.round(r.height), top: Math.round(r.y), left: Math.round(r.x) }; }));
  const texts = () => page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean));
  const merged = async () => (await texts()).sort((a, b) => b.length - a.length)[0] || '';
  const hasButton = async (part) => (await buttons()).some((b) => b.text.includes(part));
  const click = async (part, { filter = null, last = false } = {}) => {
    let bs = (await buttons()).filter((b) => b.text.includes(part) && b.w > 0 && b.h > 0);
    if (filter) bs = bs.filter(filter);
    const b = last ? bs[bs.length - 1] : bs[0];
    if (!b) throw new Error('button not found: ' + part + ' in ' + JSON.stringify((await buttons()).map((x) => x.text)));
    console.log('click:', JSON.stringify(b.text).replace(/\\n/g, ' | ').slice(0, 46), '@', b.x, b.y);
    await page.mouse.click(b.x, b.y);
  };
  const waitFor = async (fn, timeout = 30000, step = 400) => { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; };
  const audioState = () => page.evaluate(() => { const a = (window.__audios || [])[(window.__audios || []).length - 1]; return a ? { time: +a.currentTime.toFixed(2), duration: +(isFinite(a.duration) ? a.duration : 0).toFixed(2), paused: a.paused, rate: a.playbackRate } : null; });
  return { enableSemantics, buttons, texts, merged, hasButton, click, waitFor, audioState };
}

// ---------- Desktop: splash, file import, scroll->seek down ----------
{
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const { page, errors } = await setupPage(ctx);
  const h = helpers(page);
  await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
  // Wait for Flutter's first frame (HTML boot splash removed), then capture the Flutter splash.
  await page.waitForFunction(() => !document.getElementById('boot-splash'), null, { timeout: 30000 }).catch(() => {});
  await page.screenshot({ path: `${outDir}/final_splash.png` });
  await h.enableSemantics();
  console.log('[desktop] ready:', await h.waitFor(async () => await h.hasButton('开始录音'), 30000));
  const chooserPromise = page.waitForEvent('filechooser');
  await h.click('导入音频或视频', { filter: (b) => b.top < 120 });
  (await chooserPromise).setFiles('E:/Code/AIWork/tinyasr/test_samples/zh_meeting.mp3');
  console.log('[desktop] transcribed:', await h.waitFor(async () => (await h.merged()).includes('转写完成'), 30000, 500));
  await page.waitForTimeout(700);
  await page.screenshot({ path: `${outDir}/final_desktop_lyrics.png` });
  // click first line timestamp to start at 0, then pause, then wheel down -> audio should seek forward
  const bs = await h.buttons();
  const firstLine = bs.filter((b) => b.text.includes('从这句开始播放') && b.left < 340 && b.top > 130).sort((a, b) => a.top - b.top)[0];
  if (firstLine) {
    await page.mouse.click(firstLine.x, firstLine.y);
    await page.waitForTimeout(900);
    if (await h.hasButton('暂停播放')) await h.click('暂停播放');
    await page.waitForTimeout(400);
    const before = await h.audioState();
    await page.mouse.move(620, 360);
    await page.mouse.wheel(0, 420);
    await page.waitForTimeout(1300);
    const after = await h.audioState();
    console.log('[desktop] scroll down seek:', JSON.stringify(before), '->', JSON.stringify(after), 'delta', (after.time - before.time).toFixed(2));
    await page.screenshot({ path: `${outDir}/final_desktop_scrolled.png` });
  } else {
    console.log('[desktop] no first line timestamp found');
  }
  console.log('[desktop] errors:', errors.length);
  await ctx.close();
}

// ---------- Mobile: library + completed lyrics ----------
{
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, isMobile: true, hasTouch: true });
  const { page, errors } = await setupPage(ctx);
  const h = helpers(page);
  await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
  await h.enableSemantics();
  console.log('[mobile] ready:', await h.waitFor(async () => await h.hasButton('开始录音'), 30000));
  const chip = (await h.buttons()).find((b) => b.text.includes('自动识别 · 中文'));
  await page.mouse.click(chip.x, chip.y);
  await page.waitForTimeout(1000);
  await page.screenshot({ path: `${outDir}/final_mobile_library.png` });
  if (await h.hasButton('关闭')) await h.click('关闭');
  await page.waitForTimeout(500);
  const chooserPromise = page.waitForEvent('filechooser');
  await h.click('导入音频', { filter: (b) => b.top < 120 && b.left > 180 });
  (await chooserPromise).setFiles('E:/Code/AIWork/tinyasr/test_samples/zh_meeting.mp3');
  console.log('[mobile] transcribed:', await h.waitFor(async () => (await h.merged()).includes('转写完成'), 30000, 500));
  await page.waitForTimeout(700);
  await page.screenshot({ path: `${outDir}/final_mobile_lyrics.png` });
  // open drawer with history
  if (await h.hasButton('会议列表')) {
    await h.click('会议列表');
    await page.waitForTimeout(700);
    await page.screenshot({ path: `${outDir}/final_mobile_drawer.png` });
  }
  console.log('[mobile] errors:', errors.length);
  await ctx.close();
}
await browser.close();
