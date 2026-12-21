// Run via flutter test test/preview_browser.dart against the real asset server.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {chromium, webkit} from 'playwright-core';
import {PNG} from 'pngjs';

const url = process.env.PREVIEW_URL;
assert.equal(new URL(url).hostname, '127.0.0.1');
const count = Number(process.env.PREVIEW_PAGES || 100);
assert(Number.isInteger(count) && count >= 4 && count <= 511);
const popup = process.env.PREVIEW_BROWSER === 'webkit';
const browser = await (popup ? webkit : chromium).launch();
const context = await browser.newContext({locale: 'ja-JP', viewport: {width: 900, height: 720}});
context.setDefaultTimeout(10000);
const external = [];
await context.route('**/*', route => {
  const target = new URL(route.request().url());
  if (target.origin === new URL(url).origin || ['blob:', 'data:'].includes(target.protocol)) return route.continue();
  external.push(target.origin);
  return route.abort();
});

// Each page contains a different 1 MiB gray image. Keep the fixture in memory
// and calculate a valid cross-reference table, without padding a tiny PDF.
function largeDocument(pages) {
  const parts = ['%PDF-1.7\n'], offsets = [];
  let size = parts[0].length;
  function object(...body) {
    offsets.push(String(size).padStart(10, '0'));
    for (const chunk of [offsets.length + ' 0 obj\n', ...body, '\nendobj\n']) {
      parts.push(chunk);
      size += chunk.length;
    }
  }
  object('<< /Type /Catalog /Pages 2 0 R >>');
  const kids = Array.from({length: pages}, (_, i) => (i * 3 + 3) + ' 0 R');
  object('<< /Type /Pages /Kids [' + kids.join(' ') + '] /Count ' + pages + ' >>');
  for (let i = 0; i < pages; i++) {
    object('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /XObject << /I ' +
      (i * 3 + 5) + ' 0 R >> >> /Contents ' + (i * 3 + 4) + ' 0 R >>');
    const draw = 'q 600 0 0 800 0 0 cm /I Do Q\n';
    object('<< /Length ' + draw.length + ' >>\nstream\n' + draw + 'endstream');
    const gray = i === pages - 1 ? 32 : 110 + i % 100;
    object('<< /Type /XObject /Subtype /Image /Width 1024 /Height 1024 /ColorSpace /DeviceGray ' +
      '/BitsPerComponent 8 /Length 1048576 >>\nstream\n', new Uint8Array(1048576).fill(gray), '\nendstream');
  }
  parts.push('xref\n0 ' + (offsets.length + 1) + '\n0000000000 65535 f \n',
    ...offsets.map(offset => offset + ' 00000 n \n'),
    'trailer\n<< /Size ' + (offsets.length + 1) + ' /Root 1 0 R >>\nstartxref\n' + size + '\n%%EOF\n');
  window.pdf = new File(parts, 'lecture.pdf', {type: 'application/pdf'});
}

async function open(kind) {
  const page = await context.newPage();
  await page.setContent('<style>body{margin:0}iframe{width:100%;height:100%;border:0}</style><input type=file hidden>');
  if (kind === 'image') await page.locator('input').setInputFiles('test/fixtures/auto_links/url.png');
  if (kind === 'pdf') await page.evaluate(largeDocument, count);
  const popupReady = popup ? page.waitForEvent('popup') : null;
  await page.evaluate(async ({url, kind, popup, endpoint}) => {
    const image = document.querySelector('input').files[0];
    const message = kind === 'text'
      ? {type: 'mbg-preview-text', text: '資料\n<script>danger()</script>\nhttps://example.org/test', note: 'テキストのみ'}
      : kind === 'image'
        ? {type: 'mbg-preview-image', mime: 'image/png', data: await image.arrayBuffer()}
        : {type: 'mbg-preview-pdf', data: window.pdf, initialPage: 3};
    window.events = [];
    window.addEventListener('message', ({data, source}) => {
      if (source !== window.viewer) return;
      window.events.push(data);
      if (data === 'mbg-preview-ready') {
        source.postMessage({type: 'mbg-preview-title', name: kind === 'image' ? '画像.png' : '資料',
          destination: 'remote', endpoint}, '*');
        source.postMessage(message, '*');
      }
    });
    if (popup) window.viewer = window.open(url);
    else {
      const frame = document.createElement('iframe');
      frame.sandbox = 'allow-scripts';
      frame.src = url;
      document.body.append(frame);
      window.viewer = frame.contentWindow;
    }
  }, {url, kind, popup, endpoint: process.env.EDIT_ENDPOINT});
  const child = popup ? await popupReady : page;
  await page.waitForFunction(() => events.some(x => x === 'mbg-preview-loaded' || x === 'mbg-preview-failed'));
  assert((await page.evaluate(() => events)).includes('mbg-preview-loaded'), kind);
  const frame = popup ? child.mainFrame() : page.frames()[1];
  async function close() {
    await frame.getByRole('button', {name: '閉じる', exact: true}).first().click();
    await page.waitForFunction(() => events.includes('mbg-preview-close'));
    if (popup) await child.close();
    await page.close();
  }
  return {frame, page, child, close};
}

async function localEdit() {
  const page = await context.newPage();
  await page.setContent('<form><input type=hidden name="id" value="1"><input type=file multiple></form>');
  const picker = page.locator('[type=file]');
  await picker.setInputFiles([
    {name: 'one.txt', mimeType: 'text/plain', buffer: Buffer.from('one')},
    {name: 'two.csv', mimeType: 'text/csv', buffer: Buffer.from('\ufeff日本語,2\r\n')},
  ]);
  await page.evaluate(({url, popup}) => {
    window.__MBG_PDF_PREVIEW_URL = url;
    window.__MBG_PDF_PREVIEW_POPUP = popup;
    window.submitted = false;
    document.forms[0].onsubmit = event => { event.preventDefault(); window.submitted = true; };
  }, {url, popup});
  await page.addScriptTag({path: process.env.UPLOAD_SCRIPT});
  await page.getByText('選択したファイルをプレビュー').click();
  const opened = popup ? page.waitForEvent('popup') : null;
  await page.getByRole('button', {name: 'two.csv'}).click();
  const frame = popup ? (await opened).mainFrame() : page.frameLocator('iframe');
  await frame.getByRole('button', {name: '編集', exact: true}).click();
  await frame.locator('.cm-content').fill('提出用');
  await page.waitForFunction(() => !!window.__MBG_ACTIVE_UPLOAD_PREVIEW?.requestDiscard);
  assert.equal(await page.evaluate(() => window.__MBG_PREVIEW_NAVIGATE('back')), true);
  await frame.getByRole('button', {name: '破棄して閉じる'}).waitFor();
  assert.equal(await page.evaluate(() => window.__MBG_ACTIVE_UPLOAD_PREVIEW.visible), true);
  await frame.getByRole('button', {name: '添付欄に反映'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  assert.deepEqual(await picker.evaluate(input => Promise.all([...input.files].map(f => f.text()))), ['one', '提出用']);
  assert.deepEqual(await picker.evaluate(async input =>
    Array.from(new Uint8Array(await input.files[1].slice(0, 3).arrayBuffer()))), [239, 187, 191]);
  assert.equal(await page.evaluate(() => submitted), false);
  await page.close();
}

async function resubmitCopy() {
  const page = await context.newPage();
  // Both the portal and its attachment are synthetic. No portal traffic is allowed.
  const base = 'https://gakujo.iess.niigata-u.ac.jp';
  // Standalone headless Chromium prompts for loopback navigation. Grant only
  // the mocked page in this ephemeral context. Non-fixture network access
  // remains blocked by the context router above.
  if (!popup) await context.grantPermissions(['local-network-access'], {origin: base});
  await page.route(base + '/fixture', route => route.fulfill({contentType: 'text/html', body:
    '<form><input type=file accept=".txt"><input type=file accept=".txt"></form>'}));
  await page.route(base + '/answer.txt', route => route.fulfill({contentType: 'text/plain', body: 'original'}));
  await page.goto(base + '/fixture');
  await page.evaluate(({url, popup}) => {
    window.__MBG_PDF_PREVIEW_URL = url;
    window.__MBG_PDF_PREVIEW_POPUP = popup;
    window.MbgAssignmentAttachment = {postMessage(message) { window.request = JSON.parse(message); }};
    window.submitted = false;
    document.forms[0].onsubmit = event => { event.preventDefault(); window.submitted = true; };
  }, {url, popup});
  await page.addScriptTag({path: process.env.ATTACHMENT_SCRIPT});
  await page.addScriptTag({path: process.env.UPLOAD_SCRIPT});
  const opened = popup ? page.waitForEvent('popup') : null;
  assert.equal(await page.evaluate(() => window.__MBG_OPEN_REMOTE_PREVIEW({
    url: '/answer.txt', method: 'GET', fileName: 'answer.txt', formFields: {},
  })), true);
  const frame = popup ? (await opened).mainFrame() : page.frameLocator('iframe');
  await frame.getByRole('button', {name: '編集', exact: true}).click();
  await frame.locator('.cm-content').fill('書き直した答案');
  await frame.getByRole('button', {name: '再提出用に保持'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  const bytes = await readFile(process.env.EDIT_FIXTURE);
  assert.equal(bytes.toString(), '書き直した答案');
  // Replay native confirmation and transfer, using the bytes received by Dart.
  await page.evaluate(endpoint => {
    window.__MBG_ASSIGNMENT_ATTACHMENT.setShared(false, true, endpoint);
  }, process.env.EDIT_ENDPOINT);
  await page.getByRole('button', {name: '編集したファイルを添付'}).last().click();
  assert.equal(await page.evaluate(({size, payload}) => {
    const api = window.__MBG_ASSIGNMENT_ATTACHMENT;
    const {kind, id} = window.request;
    return kind === 'edited' && api.pending(id) && api.begin(id, 'answer.txt', 'text/plain', size) &&
      api.chunk(id, 0, payload) && api.finish(id);
  }, {size: bytes.length, payload: bytes.toString('base64')}), true);
  const inputs = page.locator('input[type=file]');
  if (!popup) await context.clearPermissions();
  assert.equal(await inputs.first().evaluate(input => input.files.length), 0);
  assert.equal(await inputs.last().evaluate(input => input.files[0].text()), '書き直した答案');
  assert.equal(await page.evaluate(() => submitted), false);
  await page.close();
}

try {
  await localEdit();
  await resubmitCopy();
  const text = await open('text');
  assert.equal(await text.frame.locator('.cm-content').getAttribute('contenteditable'), 'false');
  assert.equal(await text.frame.getByRole('button', {name: '編集', exact: true}).count(), 0);
  assert.match(await text.frame.locator('.cm-content').textContent(), /<script>danger/);
  await text.frame.locator('a[data-url]').click();
  await text.frame.getByRole('button', {name: '検索'}).click();
  await text.frame.locator('input[main-field]').fill('資料');
  await text.frame.locator('input[main-field]').press('Enter');
  await text.frame.locator('.cm-searchMatch').first().waitFor();
  await text.close();

  const image = await open('image');
  await image.frame.locator('.pswp__img').first().waitFor();
  await image.frame.getByRole('button', {name: 'QRコードを開く'}).click();
  await image.frame.getByRole('button', {name: '編集', exact: true}).click();
  await image.frame.locator('.cropper-container').waitFor();
  await image.frame.getByRole('button', {name: '右に回転'}).click();
  await image.frame.getByRole('button', {name: '再提出用に保持'}).click();
  await image.page.waitForFunction(() => events.includes('mbg-preview-close'));
  if (popup) await image.child.close();
  await image.page.close();

  const pdf = await open('pdf');
  await pdf.frame.waitForFunction(n => {
    const stage = document.querySelector('embedpdf-viewer')?.viewer?.get('stage');
    return stage?.getPageCount() === n && stage.getCurrentPageIndex() === 2;
  }, count);
  await pdf.frame.evaluate(n => {
    document.querySelector('embedpdf-viewer').viewer.get('stage').goToPage(n - 1, {behavior: 'instant'});
  }, count);
  await pdf.page.waitForFunction(n => events.some(x => x.type === 'mbg-preview-page' && x.page === n), count);
  // A page-change event alone does not prove the last page painted.
  let painted = false;
  for (let attempt = 0; attempt < 25 && !painted; attempt++) {
    const shot = PNG.sync.read(await pdf.child.screenshot({clip: {x: 440, y: 350, width: 20, height: 20}}));
    painted = shot.data.every((v, i) => i % 4 === 3 || Math.abs(v - 32) < 4);
  }
  assert(painted, 'last page was blank or stale');
  await pdf.close();
  assert.deepEqual(external, []);
} finally {
  await browser.close();
}
