// Runs the generated privacy mask in a real browser on invented pages.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const root = new URL('../../', import.meta.url);
const require = createRequire(new URL('web_scripts/package.json', root));
const { chromium } = require('playwright-core');
const { PNG } = require('pngjs');
const dart = readFileSync(fileURLToPath(new URL('lib/src/generated/privacy_mask.g.dart', root)), 'utf8');
const part = name => dart.match(new RegExp(`_gakujoPrivacyMaskJs${name} =\\s*r'''([\\s\\S]*?)''';`))[1].replace(/^\r?\n/, '');
const script = config => part('Prefix') + JSON.stringify(config) + part('Suffix');

const frame = `<body>
<p id=heading>仮野 空 のスケジュール</p>
<table><tr><th>氏名${' '.repeat(80)}</th><td id=name>架空 花子</td><th>学年</th><td id=grade>3</td></tr>
<tr><th>学籍番号</th><td id=number>S99Z001X</td><th>所属</th><td id=dept>理学部</td></tr></table>
<table><tr><th>氏名</th><th>科目</th></tr><tr><td id=column>見本 太郎</td><td id=course>情報科学入門</td></tr></table>
<p id=mail>連絡先は sample@example.com です</p><p id=open>開講番号 253G1234 提出期限 2026/12/21</p>
<label for=tel>電話番号</label><input id=tel value="0250000000"><input id=plain value="ふつうの入力"></body>`;
const page1 = `<!doctype html><meta charset=utf-8><body><ul id=portaluser><li><span id=portal>仮野　空
      さん</span></li><li>前回：<span id=last>2026年12月21日 10時00分</span></li></ul><div id=header><span id=user>架空　花子</span><span id=hello>見本 次郎さん</span><span id=all>学生の皆様</span></div>
<div><div><p id=who>理学部 仮名 三郎</p></div><ul id=logout><li>ログアウト</li></ul></div>
<iframe id=main-frame-if width=900 height=420 srcdoc='${frame.replace(/'/g, '&#39;')}'></iframe></body>`;

const profile = `<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width">
<header><a href="#"><span data-hide>仮空</span> <span data-hide>緑子</span></a>
  <span data-hide>Ｓ９９Ｚ００１Ｘ 例田 風太</span>
  <a data-show href="#">科目名</a><button data-show>ログアウト</button></header>
<p>ようこそ、<a data-hide href="#">例野 風子</a>さん。<span data-show>学生の皆様</span></p>
<div><span data-hide>見本</span> <span data-hide>空也</span><span>様</span></div>
<p data-hide="架空 太一">架空 太一 さん</p><p data-show>通知の仕様</p><p data-show>要求 仕様</p><p data-show>サークルの 学生様</p><p data-show>フォーラムの 模様</p><p data-show>皆さん</p>
<dl><dt>氏名（カナ）</dt><dd data-hide>ｶﾞｸｼﾞｮ ﾚｲ</dd>
  <dt>氏名（ローマ字）</dt><dd data-hide>GAKUJO Rei</dd>
  <dt>住所</dt><dd data-hide>架空県 見本市 例町一丁目</dd>
  <dt data-show>所属</dt><dd data-show>架空学部</dd></dl>
<div><div>学籍番号</div><div data-hide>９８７６５４３２</div></div>
<div><span>電話番号：</span><a data-hide href="tel:00011112222">０００－１１１１－２２２２</a></div>
<p><a href="#"><span data-hide>ガクジョ</span> <b data-hide>レイ</b></a></p>
<p data-hide>Ｇａｋｕｊｏ　Ｒｅｉ</p><p data-hide>98765432</p>
<p><span data-hide>ｶﾞｸｼﾞｮ ﾚｲ</span> <b data-show>評価 優</b></p>
<p data-hide>Ｓ９９Ｚ００１Ｘ</p><p data-hide>０９０１２３４５６７８</p>
<p data-hide="S99Z001X" data-partial>S99Z001X_report.pdf</p>
<p data-hide="S99Z001X" data-partial>第1回_S99Z001X.pdf</p>
<p data-hide="S99Z001XS99Z002X" data-partial>S99Z001X S99Z002X</p>
<p data-hide="S99Z001XS99Z002X" data-partial>S99Z001X_S99Z002X</p>
<p data-show>abcS99Z001X123</p>
<p data-hide>ｔｅｓｔ＠ｅｘａｍｐｌｅ．ｃｏｍ</p>
<table><tr><td data-hide="見本 美月">氏名：見本 美月</td><td data-show>学年 3</td></tr>
  <tr><td data-hide="架空県 空町 2-3-4">現住所：架空県 空町 2-3-4</td></tr>
  <tr><td data-hide="12345678">学籍番号 12345678</td></tr>
  <tr><td><span>氏名</span><span data-hide>空川</span> <span data-hide>青子</span> <span data-show>成績 A</span></td></tr>
  <tr><td>氏名：<a data-hide href="#">例田 秋子</a></td></tr></table>
<table><tr><td><table>
  <thead><tr><th rowspan=2>科目名</th><th colspan=2>履修者</th><th rowspan=2>評価</th></tr>
    <tr><th>氏名</th><th>学籍番号</th></tr></thead>
  <tr><td rowspan=2 data-show>情報科学入門</td><td data-hide>例山 春子</td><td data-hide>12345670</td><td data-show>A</td></tr>
  <tr><td data-hide>例山 夏子</td><td data-hide>12345671</td><td data-show>B</td></tr>
  <tfoot><tr><td colspan=4 data-show>平均点 82</td></tr></tfoot>
</table></td></tr></table>
<table><tr><th colspan=2>科目名</th><th>学籍番号</th><th>成績</th></tr>
  <tr><td data-show>253G1234</td><td data-show>情報科学</td><td data-hide>12345672</td><td data-show>優</td></tr></table>
<p data-show>開講番号 ２５３Ｇ１２３４ 提出期限 2026/12/21</p>
<div><span data-show>所属</span><span data-show>学年</span><span data-show>成績 優</span>
  <span data-show>2026/12/21</span><span data-show>253G1234</span><ul id=logout><li>ログアウト</li></ul></div>
<table><tr><th>掲載日時</th><th>表題</th><th>所属</th><th>氏名</th></tr>
  <tr><td data-show>2026/12/21</td><td data-show>お知らせ</td><td data-show>架空部</td><td data-show>架空支援課</td></tr></table>
<table><tr class=gakuseki><td>学籍</td></tr>
  <tr><td class=gakuseki-head>保証人住所</td><td class=gakuseki data-hide>架空県空町１－２</td>
    <td class=gakuseki-head>続柄</td><td class=gakuseki data-hide>父</td></tr>
  <tr><td class=gakuseki-head>学生身分</td><td class=gakuseki data-hide>架空生</td></tr></table>
<p data-show>父の日</p>
<img data-photo src="/campusweb/campussquare.do?_eventId=photo"><img data-photo alt="顔写真" src="/portrait">
<table><tr><th>画像</th><td><img data-photo src="/profile-image"></td></tr></table>
<img data-icon src="/theme/icon.png">
<form>
  <table><tr><th><span>都道府県</span></th><td><select data-hide name=ken><option>架空県</option></select></td></tr>
    <tr><th>町名・番地など</th><td><input data-hide name=add2 value="例町1-2-3"></td></tr>
    <tr><th>携帯電話番号</th><td><input data-hide name=keitai value="000-1111-2222"><small data-show>（半角）</small></td></tr></table>
  <label for=notes>住所</label><textarea id=notes data-hide name=address>架空県 空町 2-3-4</textarea>
  <label>現住所<textarea data-hide name=home>架空町 空通り</textarea></label>
  <textarea data-hide name=memo>連絡先は test@example.com です</textarea>
  <label>氏名<input data-hide name=full value="例田 雪子"></label>
  <input data-hide type=button value="ガクジョ レイ">
  <input data-hide type=button value="仮空緑子">
  <input data-hide name=recipient placeholder="氏名" value="例井 桃子">
  <div>住所<input data-hide name=street value="架空市 見本町"></div>
  <input data-hide name=contact placeholder="test@example.com">
  <select data-hide multiple name=users><option selected>全員</option><option selected>ガクジョ レイ</option></select>
  <select data-hide size=2 name=list><option selected>全員</option><option>ガクジョ レイ</option></select>
  <button title="ガクジョ レイ" data-show type=submit>送信</button>
  <input data-show name=course value="253G1234"><textarea data-show name=score>成績 優</textarea>
</form>`;

async function checkProfile(browser, highlights) {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true });
  if (!highlights) await page.addInitScript(() => { delete window.Highlight; });
  const photo = '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><path fill="red" d="M0 0h20v40H0z"/><path fill="lime" d="M20 0h20v40H20z"/></svg>';
  await page.route('**/*', route => route.fulfill(route.request().resourceType() === 'image'
    ? { contentType: 'image/svg+xml', body: photo } : { contentType: 'text/html', body: profile }));
  await page.goto('https://gakujo.example/profile');
  const snapshot = () => page.evaluate(() => [
    document.body.innerText, document.body.textContent, [...new FormData(document.forms[0])],
    [...document.forms[0].elements].map(el => [el.value, el.placeholder]),
  ]);
  const before = await snapshot();
  await page.evaluate(script({ enabled: true, words: [] }));
  const failures = await page.evaluate(highlights => {
    const ranges = [...(CSS.highlights.get('mbg-privacy') || [])];
    const failures = [];
    for (const el of document.querySelectorAll('[data-hide],[data-show]')) {
      const masked = !!el.closest('[data-mbg-privacy]');
      const hidden = ranges.filter(r => el.contains(r.startContainer)).map(r => r.toString()).join('').trim();
      if (el.hasAttribute('data-show')) {
        if (masked || hidden) failures.push('overmasked ' + (el.value || el.textContent));
      } else if (el.matches('input,textarea,select')) {
        const style = getComputedStyle(el, el.placeholder ? '::placeholder' : null);
        if (!masked || style.webkitTextFillColor !== 'rgba(0, 0, 0, 0)') failures.push('control ' + el.outerHTML);
      } else if ((!masked || (highlights && el.hasAttribute('data-partial'))) &&
          hidden !== (el.dataset.hide || el.textContent)) {
        failures.push(el.textContent + ' covered [' + hidden + ']');
      }
    }
    if (document.querySelector('form button').title) failures.push('tooltip');
    return failures;
  }, highlights);
  assert.deepEqual(failures, []);
  assert.deepEqual(await snapshot(), before);
  // Also check the painted pixels inside the link, since a registered range
  // alone does not guarantee that the browser actually suppressed the ink.
  const colorCount = async locator => {
    const { data, width, height } = PNG.sync.read(await locator.screenshot());
    const colors = new Set();
    for (let y = 2; y < height - 2; y++) {
      for (let x = 2; x < width - 2; x++) colors.add(data.readUInt32BE((y * width + x) * 4));
    }
    return colors.size;
  };
  assert.equal(await colorCount(page.locator('header span').first()), 1, 'the name should be painted over with a solid color');
  for (const image of await page.locator('[data-photo]').all()) {
    assert.equal(await colorCount(image), 1, 'a photo should be painted over: ' + await image.getAttribute('src'));
  }
  assert.ok(await colorCount(page.locator('[data-icon]')) > 1, 'an icon should stay visible');
  await page.evaluate(script({ enabled: false, words: [] }));
  assert.deepEqual(await snapshot(), before);
  assert.equal(await page.locator('form button').getAttribute('title'), 'ガクジョ レイ');
  await page.close();
}

// Pages arrive in pieces here, and every painted frame is checked for a name
// that is still readable.
async function checkNavigation(browser, highlights) {
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  const server = createServer(async (request, response) => {
    response.setHeader('content-type', 'text/html; charset=utf-8');
    const send = async text => { response.write(text); await wait(120); };
    if (request.url.startsWith('/frame')) {
      await send('<!doctype html><body><table><tr><th>氏名</th>');
      await send('<td>架空　花子</td><th>在籍番号</th><td>S99Z001X</td></tr></table>');
      await send('<div id=tab></div><p>架空　花子 のスケジュール</p>');
    } else {
      await send('<!doctype html><body><ul id=portaluser><li><span>');
      await send('架空　花子 さん</span></li></ul>');
      await send('<iframe id=main-frame-if src="/frame?1"></iframe><p>氏名：架空　花子</p>');
    }
    response.end();
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const origin = 'http://127.0.0.1:' + server.address().port;
  const page = await browser.newPage();
  if (!highlights) await page.addInitScript(() => { delete window.Highlight; });
  await page.addInitScript({ content: script({ enabled: true, words: [], early: true }) });
  await page.addInitScript(() => {
    const check = () => {
      const ranges = [...(CSS.highlights.get('mbg-privacy') || [])];
      const walker = document.createTreeWalker(document, 4);
      for (let node; (node = walker.nextNode());) {
        const at = node.data.indexOf('架空');
        if (at < 0) continue;
        sessionStorage.seen = Number(sessionStorage.seen || 0) + 1;
        if (!node.parentElement.closest('[data-mbg-privacy]') &&
          !ranges.some(r => r.startContainer === node && r.startOffset <= at && r.endOffset >= at + 5)) {
          sessionStorage.leaks = Number(sessionStorage.leaks || 0) + 1;
        }
      }
      requestAnimationFrame(check);
    };
    requestAnimationFrame(check);
  });
  const counts = () => page.evaluate(() => {
    const result = [Number(sessionStorage.seen || 0), Number(sessionStorage.leaks || 0)];
    delete sessionStorage.seen;
    delete sessionStorage.leaks;
    return result;
  });
  // Off by default.
  await page.goto(origin + '/');
  assert.ok((await counts())[1] > 0, 'the mask should start off');
  await page.evaluate(script({ enabled: true, words: [] }));
  await counts();
  for (const step of [
    () => page.goto(origin + '/?next'),
    async () => {
      await page.evaluate(() => { document.getElementById('main-frame-if').src = '/frame?2'; });
      await page.waitForTimeout(700);
    },
    async () => {
      await page.frames()[1].evaluate(() => { document.getElementById('tab').innerHTML = '<p>架空　花子</p>'; });
      await page.waitForTimeout(100);
    },
  ]) {
    await step();
    const [seen, leaks] = await counts();
    assert.ok(seen > 0);
    assert.equal(leaks, 0, 'a name was painted while loading: ' + step);
  }
  await page.evaluate(script({ enabled: false, words: [] }));
  await counts();
  await page.goto(origin + '/?off');
  assert.ok((await counts())[1] > 0, 'the mask should stay off');
  await page.close();
  server.close();
  server.closeAllConnections();
}

const browser = await chromium.launch({ channel: process.env.MBG_BROWSER || 'msedge' });
try {
  for (const highlights of [true, false]) {
    await checkProfile(browser, highlights);
    await checkNavigation(browser, highlights);
    const page = await browser.newPage();
    // Without the Highlight API the script covers whole elements instead.
    if (!highlights) await page.addInitScript(() => { delete window.Highlight; });
    // A real origin, so the page has sessionStorage.
    await page.route('**/*', route => route.fulfill({ contentType: 'text/html', body: route.request().url().endsWith('/other') ? '<meta charset=utf-8><p id=own>架空花子</p><p id=course>情報科学入門</p><p id=other>見本 太郎</p>' : page1 }));
    await page.goto('https://gakujo.example/');
    const inner = page.frames()[1];
    await inner.waitForSelector('#plain');
    const text = () => page.evaluate(() => [document, frames[0].document]
      .map(doc => doc.body.innerText + [...doc.querySelectorAll('input')].map(i => i.value)));
    const before = await text();
    const masked = () => page.evaluate(() => {
      const ids = [];
      for (const win of [window, frames[0]]) {
        for (const range of win.CSS.highlights.get('mbg-privacy') || []) ids.push(range.startContainer.parentElement.id);
        win.document.querySelectorAll('[data-mbg-privacy]').forEach(el => ids.push(el.id));
      }
      return [...new Set(ids)].sort();
    });
    await page.evaluate(script({ enabled: true, words: [] }));
    assert.deepEqual(await masked(), ['heading', 'hello', 'mail', 'name', 'number', 'portal', 'tel', 'user', 'who']);
    assert.deepEqual(await text(), before, 'the page text must not change');
    if (process.env.MBG_SHOT) await page.screenshot({ path: process.env.MBG_SHOT + (highlights ? '-highlight' : '-fallback') + '.png' });

    // Content added later is covered too.
    await page.evaluate(script({ enabled: true, words: ['ab12345'] }));
    await inner.evaluate(() => { document.body.insertAdjacentHTML('beforeend', '<p id=late>ＡＢ１２３４５</p>'); });
    await page.waitForFunction(() => {
      const marks = frames[0].CSS.highlights.get('mbg-privacy');
      return frames[0].document.querySelector('#late[data-mbg-privacy]') ||
        marks && [...marks].some(r => r.startContainer.parentElement.id === 'late');
    });

    await page.evaluate(script({ enabled: false, words: [] }));
    assert.deepEqual(await masked(), []);
    assert.equal(await page.evaluate(() => document.querySelectorAll('#mbg-privacy-style').length + frames[0].document.querySelectorAll('#mbg-privacy-style').length), 0);
    // The user's own name stays covered on a page that does not label it.
    await page.goto('https://gakujo.example/other');
    await page.evaluate(script({ enabled: true, words: [] }));
    assert.deepEqual(await page.evaluate(() => [...document.querySelectorAll('[data-mbg-privacy]')].map(e => e.id)
      .concat([...(CSS.highlights.get('mbg-privacy') || [])].map(r => r.startContainer.parentElement.id))), ['own']);
    await page.close();
  }
  console.log('privacy mask: ok');
} catch (error) {
  console.error(error);
  process.exitCode = 1;
}
// Edge can take 20 seconds to close politely; leaving kills it.
process.exit();
