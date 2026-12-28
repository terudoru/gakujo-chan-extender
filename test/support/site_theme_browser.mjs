import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web_scripts/package.json', import.meta.url));
const { chromium } = require('playwright-core');
const scripts = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const browser = await chromium.launch({ channel: process.env.MBG_BROWSER || 'msedge' });
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
const pageHtml = `<!doctype html><meta charset=utf-8>
  <style>
    body { font-family: serif; color: #252525; background-color: white; }
    table { border-collapse: collapse; } th, td { padding: 10px; border: 1px solid gray; }
    [data-mbg-privacy] { color: transparent !important; background-color: #8a9099 !important; }
  </style>
  <h2>学務情報システム</h2>
  <table><tr><th>科目名</th><th>提出状況</th></tr>
  <tr><td><a href="#course">情報科学入門 A</a></td><td>未提出</td></tr>
  <tr><td data-mbg-privacy>非表示</td><td><button>確認</button></td></tr></table>
  <p><input name="draft"></p>
  <dialog open>お知らせ</dialog>
  <table><tr><td style="background: yellow"><a id="status" href="#" style="color: blue"
      onclick="CallDetail()">253A0000</a></td></tr></table>
  <div class="mbg-preview-dialog" style="--mbg-preview-font: serif; --mbg-preview-primary: green">
    <div class="mbg-preview-bar mbg-design-glass">
      <button class="mbg-preview-button mbg-preview-button--primary">保存</button>
    </div>
  </div>
  <iframe id="inner" srcdoc="<a href='#'>講義資料</a>"></iframe>
  <iframe src="https://example.org/external"></iframe>`;
try {
  const page = await browser.newPage({ reducedMotion: 'reduce' });
  await page.route('**/*', route => route.fulfill({
    contentType: 'text/html',
    body: route.request().url().startsWith(origin) ? pageHtml : '<body>External</body>',
  }));
  await page.goto(origin + '/campusweb/campusportal.do');
  const style = (selector, key) => page.locator(selector).evaluate((el, name) => getComputedStyle(el)[name], key);
  const original = await style('a[href="#course"]', 'color');
  await page.fill('input', 'まだ入力中');
  const apply = async name => {
    const [start, ...chunks] = scripts[name];
    assert.equal(await page.evaluate(start), chunks.length > 0, name);
    for (const chunk of chunks) assert.equal(await page.evaluate(chunk), true);
    await page.evaluate(async () => { await document.fonts.ready; });
  };
  const verifyFace = async (frame, font) => {
    const loaded = await frame.evaluate(async font => {
      const faces = await document.fonts.load('16px "MBG ' + font + '"', '課題 Report');
      return faces.map(face => face.status);
    }, font);
    assert.deepEqual(loaded, ['loaded']);
  };
  await apply('kawaii');
  assert.match(await style('input', 'fontFamily'), /MBG Mochiy Pop One/);
  await verifyFace(page, 'Mochiy Pop One');
  await verifyFace(page.frames().find(f => f.url() === 'about:srcdoc'), 'Mochiy Pop One');
  const external = page.frames().find(f => f.url().startsWith('https://example.org'));
  assert.doesNotMatch(await external.evaluate(() => getComputedStyle(document.body).fontFamily), /MBG/);
  assert.equal(await style('a[href="#course"]', 'color'), 'rgb(164, 59, 102)');
  await apply('custom');
  assert.equal(await style('a[href="#course"]', 'color'), 'rgb(24, 64, 128)');
  assert.equal(await style('td button', 'backgroundColor'), 'rgb(24, 64, 128)');
  assert.equal(await style('#status', 'color'), 'rgb(0, 0, 255)');
  assert.equal(await style('#status >> ..', 'backgroundColor'), 'rgb(255, 255, 0)');
  await page.evaluate(scripts.timeout);
  await page.evaluate(() => { window.open('/theme/default/TimeoutAlert.html'); });
  const timeoutButton = '#mbg-timeout-banner .mbg-design-primary';
  for (const selector of [timeoutButton, '.mbg-preview-button']) {
    assert.match(await style(selector, 'fontFamily'), /MBG Mochiy Pop One/);
    assert.equal(await style(selector, 'backgroundColor'), 'rgb(24, 64, 128)');
  }
  assert.equal(await style('[data-mbg-privacy]', 'color'), 'rgba(0, 0, 0, 0)');
  await page.evaluate(() => new Promise(resolve => {
    const frame = document.createElement('iframe');
    frame.id = 'later';
    frame.onload = () => resolve(true);
    frame.srcdoc = '<a href="#">課題</a>';
    document.body.appendChild(frame);
  }));
  const frameColor = () => page.frameLocator('#later').locator('a').evaluate(el => getComputedStyle(el).color);
  assert.equal(await frameColor(), 'rgb(24, 64, 128)');
  await apply('dark');
  assert.equal(await style('body', 'backgroundColor'), 'rgb(33, 25, 31)');
  assert.equal(await style('dialog', 'backgroundColor'), 'rgb(51, 38, 47)');
  assert.match(await style('dialog', 'fontFamily'), /MBG Mochiy Pop One/);
  assert.match(await style('#mbg-timeout-banner', 'backgroundColor'), /^rgba?\(51, 38, 47/);
  await apply('reset');
  assert.equal(await frameColor(), 'rgb(164, 59, 102)');
  await apply('standard');
  await verifyFace(page, 'LINE Seed JP');
  assert.match(await style('td:first-of-type >> nth=0', 'fontFamily'), /MBG LINE Seed JP/);
  await apply('off');
  assert.equal(await style('a[href="#course"]', 'color'), original);
  assert.equal(await frameColor(), original);
  assert.equal(await style('body', 'fontFamily'), 'serif');
  assert.doesNotMatch(await style(timeoutButton, 'fontFamily'), /MBG/);
  assert.equal(await style('.mbg-preview-button', 'backgroundColor'), 'rgb(0, 128, 0)');
  assert.equal(await page.evaluate(() => document.fonts.size), 0);
  assert.equal(await page.inputValue('input'), 'まだ入力中');
  await page.evaluate(() => { document.querySelector('input').id = 'portal-header-bgcolor'; });
  assert.equal(await page.evaluate(scripts.kawaii[0]), false);
  assert.equal(await style('body', 'fontFamily'), 'serif');
  assert.equal(await page.inputValue('#portal-header-bgcolor'), 'まだ入力中');
  await page.goto('https://example.org/');
  assert.equal(await page.evaluate(scripts.kawaii[0]), false);
  assert.doesNotMatch(await style('body', 'fontFamily'), /MBG/);
} finally {
  await browser.close();
}
