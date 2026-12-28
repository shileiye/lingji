import { chromium } from 'playwright-core';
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
page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log('[console.error]', m.text().slice(0, 250)); } });
page.on('pageerror', (e) => { errors.push(String(e)); console.log('[pageerror]', String(e).slice(0, 250)); });
async function enableSemantics() {
  for (let i = 0; i < 70; i++) {
    const done = await page.evaluate(() => { const p = document.querySelector('flt-semantics-placeholder'); if (p) { p.click(); return false; } return document.querySelectorAll('flt-semantics').length > 8; });
    if (done) break; await page.waitForTimeout(350);
  }
  await page.waitForTimeout(650);
}
const buttons = () => page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics[role="button"], flt-semantics[role="switch"]')).map((e) => { const r = e.getBoundingClientRect(); return { text: (e.getAttribute('aria-label') || e.textContent || '').trim(), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), w: Math.round(r.width), h: Math.round(r.height), top: Math.round(r.y), left: Math.round(r.x) }; }));
const texts = () => page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics')).map((e) => (e.getAttribute('aria-label') || e.textContent || '').trim()).filter(Boolean));
const merged = async () => (await texts()).sort((a, b) => b.length - a.length)[0] || '';
const hasButton = async (part) => (await buttons()).some((b) => b.text.includes(part));
async function click(part, { filter = null, last = false } = {}) {
  let bs = (await buttons()).filter((b) => b.text.includes(part) && b.w > 0 && b.h > 0);
  if (filter) bs = bs.filter(filter);
  const b = last ? bs[bs.length - 1] : bs[0];
  if (!b) throw new Error('button not found: ' + part + ' in ' + JSON.stringify((await buttons()).map((x) => x.text)));
  console.log('click:', JSON.stringify(b.text).replace(/\\n/g, ' | ').slice(0, 54), '@', b.x, b.y);
  await page.mouse.click(b.x, b.y);
}
const waitFor = async (fn, timeout = 30000, step = 400) => { const t0 = Date.now(); while (Date.now() - t0 < timeout) { if (await fn()) return true; await page.waitForTimeout(step); } return false; };
const audioState = () => page.evaluate(() => { const a = (window.__audios || [])[(window.__audios || []).length - 1]; return a ? { time: +a.currentTime.toFixed(2), paused: a.paused, rate: a.playbackRate } : null; });
async function importFile() {
  const chooserPromise = page.waitForEvent('filechooser');
  await click('导入音频或视频', { filter: (b) => b.top < 120 });
  (await chooserPromise).setFiles('E:/Code/AIWork/tinyasr/test_samples/zh_meeting.mp3');
  await waitFor(async () => (await merged()).includes('转写完成'), 30000, 500);
  await page.waitForTimeout(600);
}

await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
await enableSemantics();
console.log('ready:', await waitFor(async () => await hasButton('开始录音'), 30000));

// open library and switch to manual via MiniSwitch semantics
await click('自动识别 · 中文');
await page.waitForTimeout(900);
await click('自动识别语言已开启');
await page.waitForTimeout(700);
console.log('after toggle, has manual banner:', (await merged()).includes('手动选择模型'));
await page.screenshot({ path: `${outDir}/manual_01_library_manual.png` });
await click('关闭');
await page.waitForTimeout(700);
console.log('top chip:', (await buttons()).filter((b) => b.text.includes('手动')).map((b) => b.text));
// choose Traditional Chinese variant in inspector
await click('选择语言 中文（繁体）');
await page.waitForTimeout(600);
console.log('top chip after variant:', (await buttons()).filter((b) => b.text.includes('手动')).map((b) => b.text));
await page.screenshot({ path: `${outDir}/manual_02_zh_hant_selected.png` });

// import -> expect Traditional Chinese transcript
await importFile();
const tr = await merged();
console.log('TRADITIONAL TRANSCRIPT SNIPPET:\n' + tr.replace(/从这句开始播放\n?/g, '\n').slice(0, 520));
console.log('has traditional chars:', /[歡參項目語識轉寫測試團隊準備驗收單確穩]/u.test(tr));
await page.screenshot({ path: `${outDir}/manual_03_traditional_done.png` });

// rate cycle then new meeting -> rate must reset to 1x
await click('播放录音');
await page.waitForTimeout(600);
await click('切换播放速度');
await page.waitForTimeout(500);
console.log('rate after cycle:', JSON.stringify(await audioState()));
if (await hasButton('暂停播放')) await click('暂停播放');
await page.waitForTimeout(300);
await click('新建会议');
await page.waitForTimeout(900);
console.log('new meeting empty:', (await merged()).includes('把每一句话'));
await importFile();
await click('播放录音');
await page.waitForTimeout(900);
console.log('rate after new meeting + play:', JSON.stringify(await audioState()));
if (await hasButton('暂停播放')) await click('暂停播放');
await page.waitForTimeout(400);
console.log('history count text present:', (await merged()).includes('2'));
console.log('errors:', errors.length, errors.slice(0, 3));
await browser.close();
