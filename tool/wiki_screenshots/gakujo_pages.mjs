// Shoots the wiki images of what the app adds to Gakujo pages, using sample data only.
//   npm --prefix web_scripts ci
//   node tool/wiki_screenshots/gakujo_pages.mjs   (writes build/wiki/images)

import assert from 'node:assert/strict';
import { mkdir, readFile, stat } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const root = new URL('../../', import.meta.url);
const require = createRequire(new URL('web_scripts/package.json', root));
const { chromium } = require('playwright-core');
const output = new URL('build/wiki/images/', root);
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
// Use the origin expected by the scripts, with every request intercepted.
const fixedTime = new Date('2026-12-30T12:00:00+09:00');
const courses = ['データサイエンス総論Ⅰ', '日本国憲法', '情報科学入門', '英語リーディング', '物理学基礎'];
const generated = new Map();

async function source(name, config) {
  if (!generated.has(name)) {
    const dart = await readFile(new URL('lib/src/generated/' + name + '.g.dart', root), 'utf8');
    generated.set(name, [...dart.matchAll(/=\s*r'''(?:\r?\n)?([\s\S]*?)''';/g)].map(match => match[1]));
  }
  const parts = generated.get(name);
  assert.equal(parts.length, config === undefined ? 1 : 2, name);
  return config === undefined ? parts[0] : parts[0] + JSON.stringify(config) + parts[1];
}

const heading = label => '<h1 class="portlet-title">' + label + '</h1>';
const row = (cells, tag = 'td') => '<tr>' + cells.map(cell =>
  '<' + tag + '>' + cell + '</' + tag + '>').join('') + '</tr>';
const table = (headers, rows, attrs = '') => '<table ' + attrs + '><thead>' +
  row(headers, 'th') + '</thead><tbody>' + rows.map(cells => row(cells)).join('') + '</tbody></table>';

function portal(title, body) {
  return `<!doctype html><html lang="ja"><meta charset="utf-8"><title>${title}</title>
<style>
@font-face {font-family: Seed; src:url('/seed.ttf')}
* {box-sizing:border-box}
body {margin:0; color:#202722; background:white; font:14px/1.5 Seed,'Yu Gothic UI',sans-serif}
#page {padding:16px 22px 20px}
.header-area {border-bottom:1px solid #aab9af}
.logo-span {font-size:20px; padding:0 0 8px; color:#284634}
#tabmenu-area {background:#dcebe1; color:#224631; border:1px solid #aabfb1; padding:7px 10px}
#tabmenutable > span {display:inline-block; margin-right:10px}
#tabmenutable {display:flex; align-items:center; flex-wrap:wrap; gap:4px}
.body-span {margin-top:12px}
h1 {margin:0 0 12px; padding:7px 10px; background:#e9f0eb; border:1px solid #bdcec2; font-size:17px}
p {margin:8px 0}
table {border-collapse:collapse; width:100%; margin-top:6px}
th,td {border:1px solid #b9c7bd; padding:7px 9px; text-align:left}
th {background:#eef2ef; white-space:nowrap; font-weight:normal}
td {background:#fff}
.filter {width:auto; margin-bottom:10px}
#enqListForm table:nth-of-type(2) th:nth-child(2) {width:18%}
#enqListForm table:nth-of-type(2) th:last-child {width:21%}
#enqListForm table:nth-of-type(2) td:is(:first-child,:nth-child(6)) {white-space:nowrap}
a {color:#1d4f83}
button,input,textarea {font:inherit}
textarea {display:block; width:100%; resize:none; border:1px solid #aab9af; padding:7px 9px}
.subject {font-size:15px}
.actions {margin-top:10px; text-align:right}
.actions button {padding:4px 13px}
.attachment {border:1px solid #b9c7bd; padding:10px 12px; margin-top:12px}
.attachment label {display:block; margin-bottom:6px}
.student {display:grid; grid-template-columns:1fr auto; align-items:start; gap:22px}
figure {text-align:center; margin:6px 0 0}
figure img {display:block; border:1px solid #b9c7bd}
figcaption {margin-top:4px}
</style><body class="portal-body"><main id="page"><div class="header-area">
<div class="logo-span">学務情報システム</div><div id="tabmenu-area"><div id="tabmenutable">
<span>${title}</span></div></div></div><div class="body-span">${body}</div></main></body></html>`;
}

const profile = heading('学生情報照会') + '<div class="student">' +
  table(['項目', '登録内容'], [
    ['氏名', '架空 花子'],
    ['学籍番号', 'S99Z001X'],
    ['メールアドレス', '<a href="mailto:sample@example.com">sample@example.com</a>'],
  ]) + '<figure><img alt="顔写真" width="92" height="106" src="/portrait.svg"><figcaption>顔写真</figcaption></figure></div>';
const portrait = '<svg xmlns="http://www.w3.org/2000/svg" width="92" height="106" viewBox="0 0 92 106"><path fill="#e7eceb" d="M0 0h92v106H0z"/><circle cx="46" cy="35" r="18" fill="#718a85"/><path fill="#718a85" d="M14 96v-9a32 32 0 0 1 64 0v9z"/></svg>';

const reportTitle = 'レポート・小テスト・アンケート提出';
const reportList = heading(reportTitle) + '<form id="enqListForm">' +
  '<table class="filter"><tr><td>表示対象</td><td>すべての課題</td></tr></table>' +
  table(['種別', 'タイトル', '提出状況', '開講番号', '科目名', '担当教員', '添付', '提出期間'], [
    ['レポート', '第1回レポート', '提出済', '26A100', courses[3], '見本 太郎', '－', '2026/12/10 ～ 2027/01/08'],
    ['レポート', '分析結果のまとめ', '一時保存', '26A101', courses[0], '見本 太郎', '可', '2026/12/22 ～ 2027/01/12'],
    ['レポート', '講義の振り返り', '未提出', '26A102', courses[1], '見本 太郎', '－', '2026/12/22 ～ 2027/01/08'],
    ['レポート', '観測データの整理', '未提出', '26A103', courses[4], '見本 太郎', '可', '2026/12/22 ～ 2027/01/11'],
  ]) + '</form>';

const reportForm = heading('レポート提出') + '<form><p class="subject">' + courses[0] +
  '　／　分析結果のまとめ</p><p>提出期限　2027年1月12日 23:59</p>' +
  '<label for="report-body">レポート本文</label><textarea id="report-body" name="reportBody" rows="3"></textarea>' +
  '<div class="actions"><button type="button">確認画面へ</button></div></form>';
const attachmentForm = heading('レポート提出') + '<form><p class="subject">' + courses[0] +
  '　／　分析結果のまとめ</p><div class="attachment"><label for="upload">添付ファイル（最大 5 MB）</label>' +
  '<div><input id="upload" name="attachment" type="file"></div></div></form>';

const messageList = heading('連絡通知　未読一覧') + '<div class="messages">' +
  // The desktop reader recognizes the ninth child, as on the portal.
  '<span hidden></span>'.repeat(8) +
  table(['区分', '件名', '発信者', '掲載日'], [
    ['授業', '<a href="?_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=1">レポートの提出について</a>', '見本 太郎', '2026/12/28'],
    ['授業', '<a href="?_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=2">講義資料を掲載しました</a>', '見本 太郎', '2026/12/25'],
    ['その他', '<a href="?_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=3">施設点検のお知らせ</a>', '教務課', '2026/12/24'],
    ['お知らせ', '<a href="?_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=4">年末年始の窓口について</a>', '教務課', '2026/12/22'],
  ], 'class="normal"') + '</div>';

const grades = heading('単位修得状況照会') +
  '<p>2026年度　後期</p>' +
  table(['No.', '開講番号', '科目名', '単位数', '得点', '評価', 'GP'], courses.map((course, index) => [
    index + 1, '26A10' + index, course, 2, [93, 84, 88, 77, 90][index],
    ['秀', '優', '優', '良', '秀'][index], [4, 3, 3, 2, 4][index],
  ]));

const theme = { session: 'wiki-fixture', revision: 0, early: true, palette: {
  dark: false, font: 'Mochiy Pop One', background: '#fff0f4', card: '#fffcfd',
  text: '#392335', tint: '#ffd9e3', onTint: '#6f3349', accent: '#a43b66',
  onAccent: '#ffffff', line: '#d5c2c6', error: '#ba1a1a',
} };

const cases = [];
let fixtureHtml;
const browser = await chromium.launch({ channel: process.env.MBG_BROWSER || 'msedge',
  chromiumSandbox: true });
try {
  const context = await browser.newContext({
    viewport: { width: 844, height: 680 }, deviceScaleFactor: 2,
    timezoneId: 'Asia/Tokyo', locale: 'ja-JP', reducedMotion: 'reduce', serviceWorkers: 'block',
  });
  context.setDefaultTimeout(6_000);
  await context.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (url.origin !== origin) return route.abort();
    if (url.pathname === '/seed.ttf') return route.fulfill({
      contentType: 'font/ttf', path: fileURLToPath(new URL('assets/fonts/LINESeedJP-Regular.ttf', root)),
    });
    if (url.pathname === '/portrait.svg') return route.fulfill({ contentType: 'image/svg+xml', body: portrait });
    if (route.request().isNavigationRequest()) return route.fulfill({
      contentType: 'text/html; charset=utf-8', body: fixtureHtml,
    });
    return route.abort();
  });
  await mkdir(output, { recursive: true });

  async function capture(names, title, html, prepare, early = []) {
    const page = await context.newPage();
    try {
      await page.clock.setFixedTime(fixedTime);
      await page.addInitScript(() => {
        for (const channel of ['GakujoMessageStars', 'GakujoGpaReport', 'MbgSessionExpired',
          'MbgAssignmentAttachment', 'MbgUploadCompression']) {
          window[channel] = { postMessage() {} };
        }
      });
      for (const [name, config] of early) await page.addInitScript({ content: await source(name, config) });
      fixtureHtml = portal(title, html);
      const inject = async (name, config) => page.evaluate(await source(name, config));
      const path = '/campusweb/campusportal.do?fixture=' + names[0];
      await page.goto(origin + path);
      const shot = async (name, selector = '#page') => {
        await page.evaluate(() => document.fonts.ready.then(() => undefined));
        const target = page.locator(selector);
        const bounds = await target.boundingBox();
        assert(bounds && bounds.width >= 480 && bounds.width <= 900, name);
        const file = new URL(name + '.png', output);
        await target.screenshot({ path: fileURLToPath(file), animations: 'disabled' });
        console.log(name + '.png ' + (await stat(file)).size + ' bytes');
      };
      await prepare({ page, inject, shot });
    } finally {
      await page.close();
    }
  }

  const single = (name, title, html, setup, selector) => cases.push(() =>
    capture([name], title, html, async env => {
      await setup(env);
      await env.shot(name, selector);
    }));

  single('reports', reportTitle, reportList, async ({ page, inject }) => {
    await inject('report_sorter', { initialSort: 'pending' });
    assert.equal(await page.locator('[data-mbg-report-sorter-owned]').count(), 4);
    assert.deepEqual(await page.locator('#enqListForm table:nth-of-type(2) tbody td:nth-child(3)').allTextContents(),
      ['未提出', '未提出', '一時保存', '提出済']);
    assert.equal(await page.getByText('一時保存', { exact: true }).evaluate(el => getComputedStyle(el).color),
      'rgb(0, 0, 255)');
  });

  single('report-draft', 'レポート提出', reportForm, async ({ page, inject }) => {
    await inject('report_draft');
    const field = page.getByLabel('レポート本文');
    const text = '観測したデータを表にまとめ、平均値とばらつきを比較した。';
    await field.fill(text);
    await page.getByText(/下書きを保存しました/).waitFor();
    await page.reload();
    await inject('report_draft');
    await page.getByText(/保存済みの下書きを復元しました/).waitFor();
    assert.equal(await field.inputValue(), text);
  });

  async function attachmentControls(inject) {
    await inject('upload_preview', { compactAndroid: false });
    await inject('assignment_attachment', { drop: true, scan: false, linuxFileDrop: false,
      shared: false, edited: false });
  }

  single('attachments', 'レポート提出', attachmentForm, async ({ page, inject }) => {
    await attachmentControls(inject);
    await page.locator('#upload').setInputFiles({
      name: '観測結果.csv', mimeType: 'text/csv', buffer: Buffer.from('日付,観測値\n2026-12-28,18\n'),
    });
    await page.getByRole('button', { name: '選択したファイルをプレビュー' }).waitFor();
    await page.getByText('観測結果.csv', { exact: true }).waitFor();
  });

  single('compression', 'レポート提出', attachmentForm, async ({ page, inject }) => {
    await attachmentControls(inject);
    await inject('upload_compression', { libraryChannelName: 'MbgUploadCompression' });
    const before = await page.evaluate(async () => {
      const canvas = document.createElement('canvas');
      canvas.width = 1600;
      canvas.height = 1300;
      const ctx = canvas.getContext('2d');
      const pixels = ctx.createImageData(canvas.width, canvas.height);
      let state = 0x13579bdf;
      for (let i = 0; i < pixels.data.length; i += 4) {
        state ^= state << 13;
        state ^= state >>> 17;
        state ^= state << 5;
        pixels.data[i] = state & 255;
        pixels.data[i + 1] = (state >>> 8) & 255;
        pixels.data[i + 2] = (state >>> 16) & 255;
        pixels.data[i + 3] = 255;
      }
      ctx.putImageData(pixels, 0, 0);
      const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/png'));
      const transfer = new DataTransfer();
      transfer.items.add(new File([blob], '観測画像.png', { type: 'image/png' }));
      document.querySelector('[data-mbg-attachment-drop]').dispatchEvent(
        new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: transfer }));
      return blob.size;
    });
    assert(before > 5_000_000);
    await page.getByText(/5MB以下に圧縮しました/).waitFor({ timeout: 30_000 });
    const after = await page.locator('#upload').evaluate(input => input.files[0].size);
    assert(after > 0 && after <= 5_000_000 && after < before);
    console.log('Image compression: ' + before + ' -> ' + after + ' bytes');
  });

  single('messages', '連絡通知', messageList, async ({ page, inject }) => {
    await inject('message_star', { initialIds: ['1|2|1'] });
    await inject('message_reader');
    await inject('message_filter', { keywords: ['施設点検'], notificationKeywords: [] });
    await page.locator('button[data-mbg-message-star][aria-pressed="true"]').waitFor();
    assert.equal(await page.locator('button[data-mbg-message-star][aria-pressed="false"]:visible').count(), 2);
    await page.getByText(/除外中: 1件/).waitFor();
    await page.getByRole('button', { name: '既読にする', exact: true }).waitFor();
    await page.getByRole('spinbutton', { name: '既読にする件数' }).fill('2');
    await page.getByRole('spinbutton', { name: '既読にする件数' }).blur();
  });

  single('grades', '単位修得状況照会', grades, async ({ page, inject }) => {
    await inject('gpa_display');
    await page.locator('.mbg-gpa-display').getByText(/GPA/).waitFor();
    assert.match(await page.locator('.mbg-gpa-display').innerText(), /3\.2/);
    assert.equal(await page.locator('button[data-mbg-gpa-display-owned]').count(), 3);
  });

  cases.push(() => capture(['privacy-off', 'privacy-on'], '学生情報照会', profile,
    async ({ page, inject, shot }) => {
      await page.locator('img').evaluate(img => img.decode());
      await inject('privacy_mask', { enabled: false, words: [] });
      await shot('privacy-off');
      await inject('privacy_mask', { enabled: true, words: [] });
      await page.waitForFunction(() => getComputedStyle(document.querySelector('img')).filter !== 'none');
      await shot('privacy-on');
    }));

  cases.push(() => capture(['site-theme'], '単位修得状況照会', grades, async ({ page, inject, shot }) => {
    const { early, ...settings } = theme;
    const revision = 1;
    assert.equal(await inject('site_theme', { ...settings, revision }), true);
    const font = await readFile(new URL('assets/fonts/MochiyPopOne-Regular.ttf', root));
    const chunkSize = 192 * 1024;
    for (let offset = 0; offset < font.length; offset += chunkSize) {
      assert.equal(await inject('site_theme', { revision, size: font.length, offset,
        data: font.subarray(offset, offset + chunkSize).toString('base64') }), true);
    }
    const faces = await page.evaluate(() => document.fonts.load('16px "MBG Mochiy Pop One"', '科目名'));
    assert.equal(faces.length, 1);
    await shot('site-theme');
  }, [['site_theme', theme]]));

  single('session-timeout', 'レポート提出', reportForm, async ({ page, inject }) => {
    await inject('timeout_popup');
    await page.getByLabel('レポート本文').fill('集計結果を確認した。');
    await page.evaluate(() => { window.open('/campusweb/theme/default/Timeout.html'); });
    await page.getByRole('button', { name: 'ログインし直す' }).waitFor();
  }, '#mbg-timeout-banner');

  for (const take of cases) {
    try {
      await take();
    } catch (error) {
      console.error(error);
      process.exitCode = 1;
    }
  }
} finally {
  await browser.close();
}
