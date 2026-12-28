import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(new URL('../../web_scripts/package.json', import.meta.url));
const { chromium } = require('playwright-core');
const { PNG } = require('pngjs');
const scripts = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const browser = await chromium.launch({ channel: process.env.MBG_BROWSER || 'msedge' });
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
const pageHtml = `<!doctype html><meta charset=utf-8>
  <style>
    /* Leave room for the fixed timeout banner above the sampled pixels. */
    body { padding-top: 96px; font-family: serif; color: #252525; background-color: white; }
    table { border-collapse: collapse; } th, td { padding: 10px; border: 1px solid gray; }
    [data-mbg-privacy] { color: transparent !important; background-color: #8a9099 !important; }
    .tabcell-sel, div.tabmenu-span > div.tabmenu-area { color: white; background: #006642 !important; }
    #tabmenu-area { min-height: 60px; }
    #tabmenutable :is(small, span, a) { color: white !important; }
    .portlet-title { background: #ddd; }
    div.header-area > div.tab-span, body.portal-body > div.body-span { background: white !important; }
  </style>
  <body class="portal-body">
  <div id="portal-setting-area" style="display:none">
    <form class="portal-setting-form"><input id="portal-header-bgcolor" value="#006642"></form>
  </div>
  <div class="tab-span"><div class="tabcell tabcell-sel"><a href="#">連絡通知</a></div></div>
  <div class="tabmenu-span"><div class="tabmenu-area">連絡通知</div></div>
  <div class="header-area">
    <div class="logo-span" style="background:#fff !important">大学</div>
    <div id="tabmenu-area" style="background:#006642 !important">
      <div id="tabmenutable"><small style="font-family:serif">連絡通知</small>
        <span>メニュー</span><a href="#help">ヘルプ</a>
        <button class="mbg-design mbg-design-button mbg-design-primary">既読にする</button>
      </div>
    </div>
    <div id="tab-span"><div class="tabcell" style="border:1px solid white">HOME</div></div>
  </div>
  <div class="portlet" style="box-shadow:3px 3px 3px black">お知らせ</div>
  <input type="button" class="ui-button" value="更新">
  <div class="body-span"><div class="portlet-title">お知らせ</div></div>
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
  // An inline !important color can win even when the selected tab is themed.
  // Check the actual pixels at the far right of the strip, away from its text.
  const paintedColumn = async selector => {
    const { data, width, height } = PNG.sync.read(await page.locator(selector).screenshot());
    return fraction => {
      const offset = 4 * (Math.round((height - 1) * fraction) * width + width - 8);
      return 'rgb(' + [...data.subarray(offset, offset + 3)].join(', ') + ')';
    };
  };
  const painted = async selector => (await paintedColumn(selector))(.5);
  const verifyMenu = async () => {
    const background = await style('body', 'backgroundColor');
    const accent = await style('.tabcell-sel', 'backgroundColor');
    const channels = color => color.match(/\d+/g).map(Number);
    const base = channels(background);
    const ink = channels(accent);
    const column = await paintedColumn('#tabmenu-area');
    const strip = column(.5);
    assert.notEqual(strip, background);
    assert.notEqual(strip, accent);
    channels(strip).forEach((value, i) => {
      assert.ok(Math.abs(value - (base[i] * .92 + ink[i] * .08)) <= 1, strip);
    });
    // Sample both a tall menu with an inline color and a single-line menu.
    for (const sample of [column, await paintedColumn('.tabmenu-span .tabmenu-area')]) {
      const distance = y => Math.max(...channels(sample(y)).map((v, i) => Math.abs(v - base[i])));
      assert.equal(sample(.5), strip);
      for (const edge of [0, 1]) {
        assert.ok(distance(edge) <= 2, sample(edge));
        const halfway = distance(edge === 0 ? .15 : .85);
        assert.ok(halfway > distance(edge) && halfway < distance(.5));
      }
    }
    assert.equal(await style('#tabmenu-area', 'filter'), 'none');
    for (const selector of ['.tabmenu-area', '#tabmenutable small', '#tabmenutable span']) {
      assert.equal(await style(selector, 'color'), await style('body', 'color'));
    }
    assert.equal(await style('#tabmenutable a', 'color'), await style('a[href="#course"]', 'color'));
    assert.equal(accent, await style('td button', 'backgroundColor'));
  };
  const original = await style('a[href="#course"]', 'color');
  await page.fill('input[name=draft]', 'まだ入力中');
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
  assert.match(await style('input[name=draft]', 'fontFamily'), /MBG Mochiy Pop One/);
  await verifyFace(page, 'Mochiy Pop One');
  await verifyFace(page.frames().find(f => f.url() === 'about:srcdoc'), 'Mochiy Pop One');
  assert.equal(await style('.tabcell-sel', 'backgroundColor'), 'rgb(164, 59, 102)');
  await verifyMenu();
  assert.equal(await style('.tabcell-sel a', 'color'), await style('td button', 'color'));
  assert.equal(await style('.portlet-title', 'backgroundColor'), await style('th:first-child', 'backgroundColor'));
  assert.match(await style('.tabmenu-span .tabmenu-area', 'fontFamily'), /MBG Mochiy Pop One/);
  assert.equal(await style('.body-span', 'backgroundColor'), await style('body', 'backgroundColor'));
  assert.equal(await style('input.ui-button', 'backgroundColor'), await style('td button', 'backgroundColor'));
  assert.match(await style('#tabmenutable small', 'fontFamily'), /MBG Mochiy Pop One/);
  assert.equal(await style('#tab-span .tabcell', 'borderColor'), 'rgba(0, 0, 0, 0)');
  assert.equal(await painted('.logo-span'), await style('body', 'backgroundColor'));
  assert.doesNotMatch(await style('.portlet', 'boxShadow'), /rgb\(0, 0, 0\)/);
  const external = page.frames().find(f => f.url().startsWith('https://example.org'));
  assert.doesNotMatch(await external.evaluate(() => getComputedStyle(document.body).fontFamily), /MBG/);
  assert.equal(await style('a[href="#course"]', 'color'), 'rgb(164, 59, 102)');
  await apply('custom');
  assert.equal(await style('a[href="#course"]', 'color'), 'rgb(24, 64, 128)');
  assert.equal(await style('td button', 'backgroundColor'), 'rgb(24, 64, 128)');
  await verifyMenu();
  const toggleEditor = open => page.locator('#portal-setting-area').evaluate((el, open) => {
    el.style.display = open ? 'block' : 'none';
  }, open);
  await toggleEditor(true);
  await page.waitForFunction(() => getComputedStyle(document.body).fontFamily === 'serif');
  assert.equal(await style('.tabmenu-span .tabmenu-area', 'backgroundColor'), 'rgb(0, 102, 66)');
  assert.equal(await painted('#tabmenu-area'), 'rgb(0, 102, 66)');
  assert.equal(await page.inputValue('#portal-header-bgcolor'), '#006642');
  assert.equal(await page.frameLocator('#inner').locator('a').evaluate(el => getComputedStyle(el).fontFamily.includes('MBG')), false);
  await toggleEditor(false);
  await page.waitForFunction(() => getComputedStyle(document.body).fontFamily.includes('MBG'));
  await verifyMenu();
  assert.match(await page.frameLocator('#inner').locator('a').evaluate(el => getComputedStyle(el).fontFamily), /MBG Mochiy Pop One/);
  assert.equal(await style('#status', 'color'), 'rgb(0, 0, 255)');
  assert.equal(await style('#status >> ..', 'backgroundColor'), 'rgb(255, 255, 0)');
  await page.evaluate(scripts.timeout);
  await page.evaluate(() => { window.open('/theme/default/TimeoutAlert.html'); });
  const timeoutButton = '#mbg-timeout-banner .mbg-design-primary';
  for (const selector of [timeoutButton, '.mbg-preview-button', '#tabmenutable button']) {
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
  await verifyMenu();
  assert.equal(await style('body', 'backgroundColor'), 'rgb(33, 25, 31)');
  assert.equal(await style('dialog', 'backgroundColor'), 'rgb(51, 38, 47)');
  assert.match(await style('dialog', 'fontFamily'), /MBG Mochiy Pop One/);
  assert.match(await style('#mbg-timeout-banner', 'backgroundColor'), /^rgba?\(51, 38, 47/);
  await apply('reset');
  assert.equal(await frameColor(), 'rgb(164, 59, 102)');
  await apply('standard');
  await verifyMenu();
  await verifyFace(page, 'LINE Seed JP');
  assert.match(await style('td:first-of-type >> nth=0', 'fontFamily'), /MBG LINE Seed JP/);
  await apply('off');
  assert.equal(await style('a[href="#course"]', 'color'), original);
  assert.equal(await frameColor(), original);
  assert.equal(await style('body', 'fontFamily'), 'serif');
  assert.equal(await style('.tabcell-sel', 'backgroundColor'), 'rgb(0, 102, 66)');
  assert.equal(await painted('#tabmenu-area'), 'rgb(0, 102, 66)');
  assert.doesNotMatch(await style(timeoutButton, 'fontFamily'), /MBG/);
  assert.equal(await style('.mbg-preview-button', 'backgroundColor'), 'rgb(0, 128, 0)');
  assert.equal(await page.evaluate(() => document.fonts.size), 0);
  assert.equal(await page.inputValue('input[name=draft]'), 'まだ入力中');
  // The official color renderer is supplied by CampusSquare on the desktop
  // portal. Exercise its contract locally without an account or network access.
  await page.evaluate(() => {
    document.querySelector('.tab-span').id = 'tabtable';
    document.querySelector('.logo-span').id = 'logo-span';
    document.querySelector('.body-span').id = 'body-span';
    window.portalConf = { runMode: '' };
    window.tabSetting = Object.freeze({ tabBgColor: '#006642' });
    window.calls = [];
    window.jQuery = elements => ({ elements: Array.from(elements) });
    window.changeBackColorStyle = function (target, second, grad, down, reverse, color, end, end2) {
      for (const el of target.elements) {
        window.calls.push(el.id || el.className);
        el.style.background = color;
      }
    };
    window.portalSave = window.portalDesign = window.changeStyleSetting = () => window.calls.push('unsafe');
  });
  const inline = selector => page.locator(selector).evaluate(el => el.style.backgroundColor);
  const nativeState = () => page.evaluate(() => [
    document.querySelector('#portal-header-bgcolor').value, window.tabSetting.tabBgColor,
    window.calls.includes('unsafe'), document.querySelector('input[name=draft]').value,
  ]);
  const saved = await nativeState();
  await apply('kawaii');
  const calls = await page.evaluate(() => window.calls);
  for (const name of ['logo-span', 'body-span', 'tabtable', 'tabcell tabcell-sel',
    'tabmenu-area', 'portlet', 'portlet-title']) assert.ok(calls.includes(name), name);
  assert.equal(await inline('#logo-span'), await style('body', 'backgroundColor'));
  assert.equal(await inline('.tabcell-sel'), 'rgb(164, 59, 102)');
  assert.equal(await style('.tabcell-sel', 'boxShadow'), 'none');
  await verifyMenu();
  await apply('custom');
  assert.equal(await inline('.tabcell-sel'), 'rgb(24, 64, 128)');
  await page.evaluate(() => {
    const title = document.createElement('div');
    title.className = 'portlet-title';
    document.querySelector('.portlet-title').replaceWith(title);
    const oldTab = document.querySelector('.tabcell-sel');
    oldTab.classList.remove('tabcell-sel');
    const newTab = document.createElement('div');
    newTab.className = 'tabcell tabcell-sel';
    oldTab.after(newTab);
  });
  await page.waitForFunction(() => document.querySelector('.portlet-title').style.backgroundColor &&
    document.querySelector('.tabcell-sel').style.backgroundColor === 'rgb(24, 64, 128)', null, { timeout: 3000 });
  assert.equal(await inline('#tabtable .tabcell:first-child'), '');
  await page.locator('#body-span').evaluate(el => { el.style.backgroundSize = 'contain'; });
  await page.locator('#logo-span').evaluate(el => { el.style.width = '120px'; });
  await toggleEditor(true);
  await page.waitForFunction(() => getComputedStyle(document.body).fontFamily === 'serif');
  assert.equal(await inline('.tabcell-sel'), '');
  assert.equal(await inline('#body-span'), '');
  assert.equal(await page.locator('#body-span').evaluate(el => el.style.backgroundSize), 'contain');
  assert.equal(await painted('#tabmenu-area'), 'rgb(0, 102, 66)');
  assert.equal(await page.locator('#logo-span').evaluate(el => el.style.getPropertyPriority('background-color')), 'important');
  assert.equal(await style('#logo-span', 'width'), '120px');
  // Preview hides the panel without leaving the portal's preview mode.
  await page.evaluate(() => { window.portalConf.runMode = 'preview'; });
  await toggleEditor(false);
  await apply('dark');
  assert.equal(await style('body', 'fontFamily'), 'serif');
  assert.equal(await painted('#tabmenu-area'), 'rgb(0, 102, 66)');
  await page.evaluate(() => { window.portalConf.runMode = ''; });
  await apply('dark');
  await verifyMenu();
  assert.equal(await inline('#body-span'), 'rgb(33, 25, 31)');
  await apply('off');
  assert.deepEqual(await nativeState(), saved);
  assert.equal(await painted('#tabmenu-area'), 'rgb(0, 102, 66)');
  assert.equal(await inline('.portlet-title'), '');
  assert.equal(await page.locator('#logo-span').evaluate(el => el.style.width), '120px');
  // Partial failures must be reversible, with the CSS fallback still active.
  await page.evaluate(() => {
    window.changeBackColorStyle = function (target, second, grad, down, reverse, color, end, end2) {
      target.elements[0].style.background = 'red';
      throw new Error('incompatible version');
    };
  });
  await apply('kawaii');
  await verifyMenu();
  assert.equal(await inline('#logo-span'), 'rgb(255, 255, 255)');
  await apply('off');
  assert.deepEqual(await nativeState(), saved);
  assert.equal(await painted('#tabmenu-area'), 'rgb(0, 102, 66)');
  await page.evaluate(() => {
    document.querySelector('#portal-setting-area').remove();
    document.querySelector('input[name=draft]').id = 'portal-header-bgcolor';
  });
  assert.equal(await page.evaluate(scripts.kawaii[0]), false);
  assert.equal(await style('body', 'fontFamily'), 'serif');
  assert.equal(await page.inputValue('#portal-header-bgcolor'), 'まだ入力中');
  // Hold the iframe load open. The report must already use the app font
  // and spacing before the late page-finished callbacks get a chance to run.
  await apply('off');
  await page.addInitScript({ content: scripts.early });
  let finishImage;
  let held = new Promise(resolve => { finishImage = resolve; });
  await page.route(origin + '/hold', async route => {
    await held;
    await route.fulfill({ status: 204 });
  });
  await page.route(origin + '/list', route => route.fulfill({
    contentType: 'text/html',
    body: `<!doctype html><meta charset=utf-8>
      <style>tr { height: 34px } button { height: 20px } body { font: 12px serif }</style>
      <form id="enqListForm">
        <table><tr id="filter"><td>検索</td></tr></table>
        <table><tr id="header"><th colspan=8>タイトル</th></tr>
          <tr id="report"><td>レポート</td><td>第1回</td><td>未提出</td>
            <td>番号</td><td>科目</td><td>学期</td><td>曜日</td><td><button>提出</button></td></tr>
        </table>
        <ul class="campussmart-list"><li class="header">見出し</li>
          <li id="mobile"><span class="h3">小テスト</span></li></ul>
      </form>
      <table><tr id="other"><td>お知らせ</td></tr></table>
      <img src="/hold">`,
  }));
  await page.route(origin + '/portal', route => route.fulfill({
    contentType: 'text/html',
    body: '<!doctype html><meta charset=utf-8><body><a href="#">学情</a><iframe id="main-frame-if" src="/list"></iframe>',
  }));
  await page.goto(origin + '/portal', { waitUntil: 'domcontentloaded' });
  const list = page.frameLocator('#main-frame-if');
  const height = selector => list.locator(selector).evaluate(el => el.getBoundingClientRect().height);
  const checkSpacing = async () => {
    assert.ok(await height('#report') >= 52, 'roomier report row');
    assert.ok(await height('#report button') >= 30, 'larger submit control');
    for (const id of ['filter', 'header', 'other']) assert.equal(await height('#' + id), 34);
    assert.ok(await height('#mobile') >= 52);
    assert.ok(await height('li.header') < 30);
  };
  await checkSpacing();
  assert.doesNotMatch(await style('body', 'fontFamily'), /MBG/);
  finishImage();
  await page.waitForLoadState();
  await apply('kawaii');
  await apply('custom');
  await page.waitForFunction(async () => (await (await caches.open('mbg-site-font-v1')).keys()).length === 2);
  held = new Promise(resolve => { finishImage = resolve; });
  await page.goto(origin + '/portal', { waitUntil: 'domcontentloaded' });
  await page.waitForFunction(() => [...document.fonts].some(f => f.status === 'loaded'), null, { timeout: 3000 });
  assert.equal(await style('a', 'color'), 'rgb(24, 64, 128)');
  await verifyFace(page, 'Mochiy Pop One');
  await list.locator('#report').waitFor();
  assert.equal(await page.evaluate(() => document.readyState), 'interactive');
  await verifyFace(page.frames().find(f => f.url() === origin + '/list'), 'Mochiy Pop One');
  finishImage();
  await page.waitForLoadState();
  assert.equal(await page.evaluate(scripts.custom[0]), false, 'no second font transfer');
  await checkSpacing();

  // Switching just the report tab must reuse the current face even while
  // the iframe is waiting on an image and its load event has not fired.
  held = new Promise(resolve => { finishImage = resolve; });
  const nav = page.waitForEvent('framenavigated', f => f.url() === origin + '/list');
  await page.locator('iframe').evaluate(frame => frame.contentWindow.location.reload());
  const next = await nav;
  await next.waitForLoadState('domcontentloaded');
  await verifyFace(next, 'Mochiy Pop One');
  await checkSpacing();
  finishImage();
  await next.waitForLoadState();
  await apply('off');
  await page.reload();
  assert.doesNotMatch(await style('body', 'fontFamily'), /MBG/);
  assert.equal(await page.evaluate(() => document.fonts.size), 0);
  await checkSpacing();
  // A new WebView uses its own initial settings. Corrupted cached font data
  // must request a fresh asset, not get registered as the chosen typeface.
  await page.evaluate(async () => {
    sessionStorage.clear();
    const cache = await caches.open('mbg-site-font-v1');
    for (const key of await cache.keys()) await cache.put(key, new Response('invalid'));
  });
  await page.reload();
  assert.match(await style('body', 'fontFamily'), /MBG Mochiy Pop One/);
  await apply('kawaii');
  await verifyFace(page, 'Mochiy Pop One');
  await page.goto('https://example.org/');
  assert.equal(await page.evaluate(scripts.kawaii[0]), false);
  assert.doesNotMatch(await style('body', 'fontFamily'), /MBG/);
} finally {
  await browser.close();
}
