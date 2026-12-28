import { chromium } from 'playwright-core';
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const outDir = 'E:/Code/AIWork/tinyasr/e2e/shots';
const browser = await chromium.launch({ executablePath: CHROME, headless: true, args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', '--use-file-for-fake-audio-capture=E:/Code/AIWork/tinyasr/test_samples/zh_meeting.wav', '--autoplay-policy=no-user-gesture-required', '--no-sandbox'] });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 600 } })).newPage();
const errors = [];
page.on('console', (m) => { if (m.type() === 'error') { errors.push(m.text()); console.log('[console.error]', m.text().slice(0, 200)); } });
page.on('pageerror', (e) => { errors.push(String(e)); console.log('[pageerror]', String(e).slice(0, 200)); });
await page.goto('http://127.0.0.1:8080/', { waitUntil: 'domcontentloaded' });
for (let i = 0; i < 70; i++) { const done = await page.evaluate(() => { const p = document.querySelector('flt-semantics-placeholder'); if (p) { p.click(); return false; } return document.querySelectorAll('flt-semantics').length > 8; }); if (done) break; await page.waitForTimeout(350); }
await page.waitForTimeout(700);
const buttons = () => page.evaluate(() => Array.from(document.querySelectorAll('flt-semantics[role="button"]')).map((e) => { const r = e.getBoundingClientRect(); return { text: (e.getAttribute('aria-label') || e.textContent || '').trim(), x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), w: Math.round(r.width), h: Math.round(r.height) }; }));
const click = async (part) => { const b = (await buttons()).find((x) => x.text.includes(part) && x.w > 0); if (!b) throw new Error('not found ' + part); await page.mouse.click(b.x, b.y); };
const waitFor = async (fn, t = 30000) => { const t0 = Date.now(); while (Date.now() - t0 < t) { if (await fn()) return true; await page.waitForTimeout(400); } return false; };
console.log('ready:', await waitFor(async () => (await buttons()).some((b) => b.text.includes('开始录音'))));
await click('开始录音');
await page.waitForTimeout(12000);
await page.screenshot({ path: `${outDir}/recscroll_01_following.png` });
await page.mouse.move(620, 360);
await page.mouse.wheel(0, -520);
await page.waitForTimeout(1200);
console.log('after scroll up, has back-to-live:', (await buttons()).some((b) => b.text.includes('回到实时')));
await page.screenshot({ path: `${outDir}/recscroll_02_browsing.png` });
await page.waitForTimeout(2500);
console.log('still browsing after 2.5s:', (await buttons()).some((b) => b.text.includes('回到实时')));
if ((await buttons()).some((b) => b.text.includes('回到实时'))) {
  await click('回到实时');
  await page.waitForTimeout(1100);
  console.log('after resume, has back-to-live:', (await buttons()).some((b) => b.text.includes('回到实时')));
  await page.screenshot({ path: `${outDir}/recscroll_03_resumed.png` });
}
await click('停止录音');
await waitFor(async () => (await buttons()).some((b) => b.text.includes('播放录音')), 12000);
console.log('stopped ok, errors:', errors.length);
await browser.close();
