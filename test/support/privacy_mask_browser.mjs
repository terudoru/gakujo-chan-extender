// Runs the generated privacy mask in a real browser on invented pages.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const root = new URL('../../', import.meta.url);
const require = createRequire(new URL('web_scripts/package.json', root));
const { chromium } = require('playwright-core');
const dart = readFileSync(fileURLToPath(new URL('lib/src/generated/privacy_mask.g.dart', root)), 'utf8');
const part = name => dart.match(new RegExp(`_gakujoPrivacyMaskJs${name} =\\s*r'''([\\s\\S]*?)''';`))[1].replace(/^\r?\n/, '');
const script = config => part('Prefix') + JSON.stringify(config) + part('Suffix');

const frame = `<body>
<table><tr><th>氏名</th><td id=name>架空 花子</td><th>学年</th><td id=grade>3</td></tr>
<tr><th>学籍番号</th><td id=number>S99Z001X</td><th>所属</th><td id=dept>理学部</td></tr></table>
<table><tr><th>氏名</th><th>科目</th></tr><tr><td id=column>見本 太郎</td><td id=course>情報科学入門</td></tr></table>
<p id=mail>連絡先は sample@example.com です</p><p id=open>開講番号 253G1234 提出期限 2026/12/21</p>
<label for=tel>電話番号</label><input id=tel value="0250000000"><input id=plain value="ふつうの入力"></body>`;
const page1 = `<!doctype html><meta charset=utf-8><body><div id=header><span id=user>架空　花子</span><span id=hello>見本 次郎さん</span><span id=all>学生の皆様</span></div>
<div><div><p id=who>理学部 仮名 三郎</p></div><ul id=logout><li>ログアウト</li></ul></div>
<iframe id=main-frame-if width=900 height=420 srcdoc='${frame.replace(/'/g, '&#39;')}'></iframe></body>`;

const browser = await chromium.launch({ channel: process.env.MBG_BROWSER || 'msedge' });
try {
  for (const highlights of [true, false]) {
    const page = await browser.newPage();
    // Without the Highlight API the script covers whole elements instead.
    if (!highlights) await page.addInitScript(() => { delete window.Highlight; });
    // A real origin, so the page has sessionStorage.
    await page.route('**/*', route => route.fulfill({ contentType: 'text/html', body: route.request().url().endsWith('/other') ? '<meta charset=utf-8><p id=own>架空花子</p><p id=course>情報科学入門</p>' : page1 }));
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
    await page.evaluate(script({ enabled: true, words: ['ab12345'] }));
    assert.deepEqual(await masked(), ['column', 'hello', 'mail', 'name', 'number', 'tel', 'user', 'who']);
    assert.deepEqual(await text(), before, 'the page text must not change');
    if (process.env.MBG_SHOT) await page.screenshot({ path: process.env.MBG_SHOT + (highlights ? '-highlight' : '-fallback') + '.png' });

    // Content added later is covered too.
    await inner.evaluate(() => { document.body.insertAdjacentHTML('beforeend', '<p id=late>AB12345</p>'); });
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
} finally {
  await browser.close();
}
