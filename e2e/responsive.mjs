import { chromium } from 'playwright-core';
import fs from 'fs';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
const browser = await chromium.launch({ executablePath: CHROME, headless: true, args: ['--autoplay-policy=no-user-gesture-required', '--no-sandbox'] });

async function run(name, viewport, mobile) {
  const ctx = await browser.newContext({ viewport, deviceScaleFactor: 1, isMobile: mobile, hasTouch: mobile });
  const page = await ctx.newPage();
  const errors = [];
  page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log(`[${name} console.error]`, m.text().slice(0, 200)); } });
  page.on('pageerror', (e) => { errors.push(String(e)); console.log(`[${name} pageerror]`, String(e).slice(0, 200)); });
  async function enableSemantics() {
    for (let i = 0; i < 60; i++) {
      const done = await page.evaluate(() => { const p = document.querySelector('flt-semantics-placeholder'); if (p) { p.click(); return false; } return document.querySelectorAll('flt-semantics').length > 8; });
      if (done) break; await page.waitForTimeout(400);
    }
    await page.waitForTimeout(700);
  }
  async function buttons() {
    return page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics[role="button"]')).map((e) => { const r = e.getBoundingClientRect(); return { text: (e.getAttribute('aria-label') || e.textContent || '').trim(), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), w: Math.round(r.width), h: Math.round(r.height), top: Math.round(r.y), left: Math.round(r.x) }; }));
  }
  async function click(part, { filter = null, last = false } = {}) {
    let bs = (await buttons()).filter((b) => b.text.includes(part) && b.w > 0 && b.h > 0);
    if (filter) bs = bs.filter(filter);
    const b = last ? bs[bs.length - 1] : bs[0];
    if (!b) throw new Error(`[${name}] button not found: ${part} in ${JSON.stringify((await buttons()).map((x) => x.text))}`);
    console.log(`[${name}] click`, JSON.stringify(b.text).replace(/\\n/g, ' | ').slice(0, 40), b.x, b.y);
    await page.mouse.click(b.x, b.y);
  }
  async function hasButton(part) { return (await buttons()).some((b) => b.text.includes(part)); }
  async function waitFor(fn, timeout = 30000, step = 500) { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; }
  await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
  await enableSemantics();
  await waitFor(async () => await hasButton('开始录音'), 30000);
  await page.waitForTimeout(500);
  await page.screenshot({ path: `${outDir}/${name}_01_home.png` });
  if (mobile) {
    if (await hasButton('会议列表')) {
      await click('会议列表');
      await page.waitForTimeout(700);
      await page.screenshot({ path: `${outDir}/${name}_02_drawer.png` });
      await page.mouse.click(viewport.width - 20, 400);
      await page.waitForTimeout(600);
    }
  }
  // open library via chip
  const chip = (await buttons()).find((b) => b.text.includes('自动识别 · 中文'));
  if (chip) {
    await page.mouse.click(chip.x, chip.y);
    await page.waitForTimeout(1000);
    await page.screenshot({ path: `${outDir}/${name}_03_library.png` });
    if (await hasButton('关闭')) await click('关闭');
    await page.waitForTimeout(600);
  }
  // import file to test lyrics layout at this width
  const chooserPromise = page.waitForEvent('filechooser');
  await click('导入音频', { filter: (b) => b.top < 120 && b.left > viewport.width * 0.45 });
  const chooser = await chooserPromise;
  await chooser.setFiles('E:/Code/AIWork/tinyasr/test_samples/zh_meeting.mp3');
  await waitFor(async () => (await hasButton('播放录音')), 30000);
  await page.waitForTimeout(1000);
  await page.screenshot({ path: `${outDir}/${name}_04_lyrics.png` });
  console.log(`[${name}] done, errors=${errors.length}`);
  await ctx.close();
}

await run('desktop1024', { width: 1024, height: 768 }, false);
await run('mobile390', { width: 390, height: 844 }, true);
await browser.close();
