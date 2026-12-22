// Run via flutter test test/preview_browser.dart against the real asset server.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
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
        source.postMessage({type: 'mbg-preview-title', name: kind === 'image' ? '画像.png' : window.pdf?.name || '資料',
          original: window.pdf,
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

async function openSelection(files, inline = false) {
  const page = await context.newPage();
  await page.setContent('<form><input type=hidden name="id" value="1"><input type=file multiple></form>');
  const picker = page.locator('[type=file]');
  await picker.setInputFiles(files);
  await page.evaluate(({url, popup}) => {
    window.__MBG_PDF_PREVIEW_URL = url;
    window.__MBG_PDF_PREVIEW_POPUP = popup;
    window.submitted = false;
    document.forms[0].onsubmit = event => { event.preventDefault(); window.submitted = true; };
  }, {url, popup});
  await page.addScriptTag({path: process.env.UPLOAD_SCRIPT});
  const opened = popup && !inline ? page.waitForEvent('popup') : null;
  await page.getByText('選択したファイルをプレビュー').click();
  if (files.length > 1) await page.getByRole('button', {name: files.at(-1).name}).click();
  const frame = inline ? page : popup ? (await opened).mainFrame() : page.frameLocator('iframe');
  return {page, picker, frame};
}

async function share(frame) {
  const response = context.waitForEvent('response', {
    predicate: r => r.url().includes('/share-file/'), timeout: 60000,
  });
  await frame.getByRole('button', {name: '共有', exact: true}).first().click();
  assert.equal((await response).status(), 204);
}

async function structuredPreview() {
  const csv = '番号,備考,文字列\r\n001,"改行\r\nあり","1,2"\r\n002,"""引用""",<img src=x>\r\n';
  const tsv = '番号\t備考\n001\t1,2';
  const md = '# 出席状況\n\n- **太字**\n\n|科目|点|\n|---|---|\n|数学|90|\n\n' +
    '[資料](https://example.org/doc) ![図](https://example.org/img) <script>bad()</script>';
  for (const [name, source, label] of [
    ['出席.CSV', csv, '表で表示'], ['出席.tsv', tsv, '表で表示'], ['出席.md', md, 'プレビュー'],
  ]) {
    const {page, picker, frame} = await openSelection([
      {name, mimeType: 'text/plain', buffer: Buffer.from(source)},
    ]);
    const toggle = frame.getByRole('button', {name: label, exact: true});
    const raw = frame.locator('.cm-content');
    await toggle.waitFor();
    assert(await raw.isVisible());
    assert.equal(await frame.locator('.markdown-body > *').count(), 0);
    assert.equal(await raw.evaluate(() => performance.getEntriesByType('resource')
      .some(r => /\/formatted\.(css|js)$/.test(r.name))), false);
    await toggle.click();
    const output = frame.locator('.markdown-body');
    await output.waitFor();
    assert(!await raw.isVisible());
    assert.equal(await output.locator('script, img, [href]').count(), 0);
    if (source === md) {
      assert.equal(await output.locator('h1').textContent(), '出席状況');
      assert.equal(await output.locator('li strong').textContent(), '太字');
      assert.equal(await output.locator('a').getAttribute('data-url'), 'https://example.org/doc');
      assert.deepEqual(await output.locator('td').allTextContents(), ['数学', '90']);
      assert.match(await output.textContent(), /<script>bad/);
    } else {
      assert.deepEqual(await output.locator('td').allTextContents(), source === csv ?
        ['番号', '備考', '文字列', '001', '改行\nあり', '1,2', '002', '"引用"', '<img src=x>'] :
        ['番号', '備考', '001', '1,2']);
    }
    await frame.getByRole('button', {name: '原文', exact: true}).click();
    assert(await raw.isVisible());
    assert.equal(await picker.evaluate(input => input.files[0].text()), source);
    if (source === md) {
      await toggle.click();
      await frame.getByRole('button', {name: '編集', exact: true}).click();
      await raw.fill('# 書き直した見出し');
      await toggle.click();
      assert.equal(await output.locator('h1').textContent(), '書き直した見出し');
      await frame.getByRole('button', {name: '添付欄に反映'}).click();
    } else {
      await frame.getByRole('button', {name: '閉じる', exact: true}).click();
    }
    await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
    assert.equal(await picker.evaluate(input => input.files[0].text()), source === md ? '# 書き直した見出し' : source);
    assert.equal(await page.evaluate(() => submitted), false);
    await page.close();
  }
  const {page, frame} = await openSelection([
    {name: 'wide.csv', mimeType: 'text/csv', buffer: Buffer.from('a,'.repeat(512) + 'b')},
  ]);
  await frame.getByRole('button', {name: '表で表示'}).click();
  await frame.getByText('表が大きすぎます。原文で確認してください').waitFor();
  assert(await frame.locator('.cm-content').isVisible());
  await frame.getByRole('button', {name: '閉じる', exact: true}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  await page.close();
}

async function textRoundTrip() {
  const source = '学籍番号,備考\r001,"1,2"\r002,日本語\r';
  const {page, picker, frame} = await openSelection([
    {name: '出席.csv', mimeType: 'text/csv', buffer: Buffer.from(source)},
  ]);
  const button = name => frame.getByRole('button', {name, exact: true});
  const editor = frame.locator('.cm-content');
  await button('編集').click();
  await editor.press('Control+End');
  await editor.pressSequentially('003,OK');
  await button('表で表示').click();
  assert.equal(await frame.locator('.delimited td').last().textContent(), 'OK');
  await button('編集に戻る').click();
  await editor.press('Control+z');
  const undone = !(await editor.textContent()).includes('003');
  await editor.press('Control+Shift+z');
  await button('表で表示').click();
  await frame.locator('.delimited').waitFor();
  await button('添付欄に反映').click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  const saved = await picker.evaluate(input => input.files[0].text());
  assert.equal(await page.evaluate(() => submitted), false);
  await page.close();

  assert(undone);
  assert.equal(saved, source + '003,OK');
  for (const [name, mimeType, content, selector] of [
    ['課題.MARKDOWN', 'text/markdown', '# 課題', 'h1'],
    ['資料', 'text/markdown', '# 資料', 'h1'],
    ['出席', 'text/csv', '001,002', 'td'],
    ['集計', 'text/tab-separated-values', '001\t002', 'td'],
    ['集計.tsv', 'text/markdown', '001\t002', 'td'],
  ]) {
    const item = await openSelection([{name, mimeType, buffer: Buffer.from(content)}]);
    await item.frame.locator('.cm-content').waitFor();
    const action = label => item.frame.getByRole('button', {name: label, exact: true});
    const editable = name.includes('.');
    assert.equal(await action('編集').count(), Number(editable));
    assert.equal(await action('共有').count(), Number(editable));
    await action(selector === 'td' ? '表で表示' : 'プレビュー').click();
    const output = item.frame.locator('.markdown-body');
    await output.waitFor();
    assert.deepEqual(await output.locator(selector).allTextContents(),
      selector === 'td' ? ['001', '002'] : [content.slice(2)]);
    if (name.endsWith('.MARKDOWN')) {
      await share(item.frame);
      await action('編集').click();
      await item.frame.locator('.cm-content').fill('# 修正版');
      await action('プレビュー').click();
      assert.equal(await output.locator('h1').textContent(), '修正版');
      await action('添付欄に反映').click();
    } else await action('閉じる').click();
    await item.page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
    assert.equal(await item.picker.evaluate(el => el.files[0].text()), name.endsWith('.MARKDOWN') ? '# 修正版' : content);
    await item.page.close();
  }
}

async function mixedBreaksAndReselection() {
  const name = '回答.csv';
  const source = '項目,備考\r\n001,"1行目\n2行目"\r\n002,ABC';
  const file = text => ({name, mimeType: 'text/csv', buffer: Buffer.from(text)});
  const {page, picker, frame} = await openSelection([file(source)]);
  const button = label => frame.getByRole('button', {name: label, exact: true});
  await button('編集').click();
  const raw = frame.locator('.cm-content');
  // Delete and undo the embedded LF before appending another CRLF record.
  await raw.press('Control+Home');
  await raw.press('ArrowDown');
  await raw.press('End');
  await raw.press('Delete');
  assert.equal(await raw.locator('.cm-line').count(), 3);
  await raw.press('Control+z');
  assert.equal(await raw.locator('.cm-line').count(), 4);
  await raw.press('Control+End');
  await raw.press('Enter');
  await raw.pressSequentially('003,DEF');
  assert.deepEqual(await raw.locator('.cm-line').allTextContents(),
    ['項目,備考', '001,"1行目', '2行目"', '002,ABC', '003,DEF']);
  await button('表で表示').click();
  await frame.locator('.delimited').waitFor();
  assert.deepEqual(await frame.locator('.delimited td').allTextContents(),
    ['項目', '備考', '001', '1行目\n2行目', '002', 'ABC', '003', 'DEF']);
  await share(frame);
  await picker.setInputFiles([file('同名の別ファイル')]);
  await button('添付欄に反映').click();
  await frame.getByText('元の添付欄を確認してください').waitFor();
  assert.equal(await picker.evaluate(el => el.files[0].text()), '同名の別ファイル');
  assert.equal(await frame.locator('.delimited td').last().textContent(), 'DEF');
  assert.equal(await page.evaluate(() => submitted), false);
  await button('編集を破棄').click();
  await button('破棄して閉じる').click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  await page.close();
}

// The click itself must commit the active editor. No Enter, blur or delay
// before applying. Inspect the file actually returned to the form.
async function appliedBytes({page, frame, picker}, name) {
  await frame.getByRole('button', {name: '添付欄に反映'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  assert.equal(await page.evaluate(() => submitted), false);
  assert.equal(await picker.evaluate(input => input.files[0].name), name);
  const bytes = await picker.evaluate(async input => Array.from(new Uint8Array(await input.files[0].arrayBuffer())));
  await page.close();
  return Uint8Array.from(bytes);
}

const require = createRequire(import.meta.url);
const Zip = require('../../assets/js/upload_compression/jszip.min.js');
const schema = 'http://schemas.openxmlformats.org/';
const rel = schema + 'officeDocument/2006/relationships';
const office = 'application/vnd.openxmlformats-officedocument.';

function officePackage(main, type, child) {
  const zip = new Zip();
  const folder = main.slice(0, main.indexOf('/') + 1);
  zip.file('[Content_Types].xml', '<Types xmlns="' + schema + 'package/2006/content-types">' +
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
    '<Override PartName="/' + main + '" ContentType="' + office + type + '.main+xml"/>' +
    (child ? '<Override PartName="/' + folder + child.path + '" ContentType="' +
      office + type.split('.')[0] + '.' + child.type + '+xml"/>' : '') + '</Types>');
  function relationship(path, type, target) {
    zip.file(path, '<Relationships xmlns="' + schema + 'package/2006/relationships">' +
      '<Relationship Id="rId1" Type="' + rel + '/' + type + '" Target="' + target + '"/></Relationships>');
  }
  relationship('_rels/.rels', 'officeDocument', main);
  if (child) relationship(folder + '_rels/' + main.slice(folder.length) + '.rels', child.type, child.path);
  return zip;
}

async function checkOfficeCommands(frame) {
  // A different document must never replace the selected attachment under its original name.
  await frame.getByRole('button', {name: '添付欄に反映'}).waitFor();
  assert.equal(await frame.getByText(/^(File|ファイル)$/).filter({visible: true}).count(), 0);
  const unblocked = await frame.locator('.edit-bar').evaluate(bar => {
    const keys = [];
    for (const modifier of ['ctrlKey', 'metaKey']) {
      for (const key of ['n', 'o', 's']) {
        const event = new KeyboardEvent('keydown', {key, [modifier]: true, bubbles: true, cancelable: true});
        if (bar.dispatchEvent(event)) keys.push(modifier + '+' + key);
      }
    }
    return keys;
  });
  assert.deepEqual(unblocked, []);
}

async function fitWorksheet() {
  const type = 'spreadsheetml.sheet';
  const zip = officePackage('xl/workbook.xml', type, {type: 'worksheet', path: 'worksheets/sheet1.xml'});
  const xml = schema + 'spreadsheetml/2006/main';
  zip.file('xl/workbook.xml', '<workbook xmlns="' + xml + '" xmlns:r="' + rel + '">' +
    '<sheets><sheet name="出席" sheetId="1" r:id="rId1"/></sheets></workbook>');
  zip.file('xl/worksheets/sheet1.xml', '<worksheet xmlns="' + xml + '">' +
    '<sheetViews><sheetView zoomScale="110" workbookViewId="0"/></sheetViews>' +
    '<sheetData><row r="1"><c r="H1"><v>42</v></c></row></sheetData></worksheet>');
  const selection = await openSelection([{
    name: '出席.xlsx', mimeType: office + type, buffer: await zip.generateAsync({type: 'nodebuffer'}),
  }]);
  const {page, frame} = selection;
  const editor = frame.locator('xlsx-editor');
  const edit = frame.getByRole('button', {name: '編集', exact: true});
  await edit.waitFor({timeout: 30000});
  const zoom = () => editor.evaluate(el => el.workbook.sheets[0].view.zoom);
  assert.equal(await zoom(), 110);
  const viewer = popup ? frame.page() : page;
  await viewer.setViewportSize({width: 390, height: 844});
  const normal = frame.getByRole('button', {name: '100%', exact: true});
  await normal.waitFor();
  assert(await zoom() < 100);
  await normal.click();
  assert.equal(await zoom(), 100);
  await frame.getByRole('button', {name: '幅に合わせる', exact: true}).click();
  assert(await zoom() < 100);
  await viewer.setViewportSize({width: 844, height: 390});
  await normal.waitFor({state: 'hidden'});
  assert.equal(await zoom(), 110, 'rotation should restore the saved worksheet zoom');
  await viewer.setViewportSize({width: 390, height: 844});
  await normal.waitFor();
  assert(await zoom() < 100);
  await edit.click();
  await checkOfficeCommands(frame);
  await editor.locator('.xg-tx').filter({hasText: /^42$/}).click();
  await viewer.keyboard.type('785');
  const saved = await Zip.loadAsync(await appliedBytes(selection, '出席.xlsx'));
  const sheet = await saved.file('xl/worksheets/sheet1.xml').async('text');
  assert.match(sheet, /zoomScale="110"/);
  assert.match(sheet, /<c r="H1"[^>]*><v>785<\/v>/);
}

// The app sends only a factor. Zooming must keep the text being read in place,
// and trackpad steps below one percent must add up.
async function zoomDocument() {
  const type = 'wordprocessingml.document';
  const zip = officePackage('word/document.xml', type);
  zip.file('word/document.xml', '<w:document xmlns:w="' + schema + 'wordprocessingml/2006/main"><w:body>' +
    Array.from({length: 150}, (_, i) => '<w:p><w:r><w:t>Line ' + i + '</w:t></w:r></w:p>').join('') +
    '</w:body></w:document>');
  const {page, frame} = await openSelection([{
    name: '資料.docx', mimeType: office + type, buffer: await zip.generateAsync({type: 'nodebuffer'}),
  }]);
  await frame.getByRole('button', {name: '編集', exact: true}).waitFor({timeout: 30000});
  const editor = frame.locator('docx-editor');
  const line = frame.getByText('Line 75', {exact: true});
  const offset = () => line.evaluate(el => {
    const canvas = el.getRootNode().querySelector('.dve-canvas').getBoundingClientRect();
    const box = el.getBoundingClientRect();
    return box.top + box.height / 2 - canvas.top - canvas.height / 2;
  });
  const percent = () => editor.evaluate(el => el.getStatusProps().zoom);
  const zoomBy = async (factor, times) => {
    for (let i = 0; i < times; i++) {
      await page.evaluate(factor => window.__MBG_PREVIEW_ZOOM(factor), factor);
      await editor.evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
    }
  };
  await line.evaluate(el => el.scrollIntoView({block: 'center'}));
  const start = await percent();
  for (const factor of [1.2, 1 / 1.2, 1 / 1.2]) {
    await zoomBy(factor, 2);
    assert(Math.abs(await offset()) < 20, 'zoom should keep the centre line in place');
  }
  const before = await percent();
  assert(before < start);
  await zoomBy(1.004, 25);
  assert(await percent() > before * 1.07, 'small zoom steps should add up');
  await page.close();
}

async function editDocument(extension) {
  const slide = extension === 'pptx';
  const type = slide ? 'presentationml.presentation' : 'wordprocessingml.document';
  const name = '資料.' + extension;
  const part = slide ? 'ppt/slides/slide1.xml' : 'word/document.xml';
  const zip = slide
    ? officePackage('ppt/presentation.xml', type, {type: 'slide', path: 'slides/slide1.xml'})
    : officePackage(part, type);
  if (slide) {
    const ns = schema + 'presentationml/2006/main';
    zip.file('ppt/presentation.xml', '<p:presentation xmlns:p="' + ns + '" xmlns:r="' + rel + '">' +
      '<p:sldIdLst><p:sldId id="256" r:id="rId1"/></p:sldIdLst>' +
      '<p:sldSz cx="9144000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>');
    zip.file(part, '<p:sld xmlns:p="' + ns + '" xmlns:a="' + schema + 'drawingml/2006/main">' +
      '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>' +
      '<p:grpSpPr/><p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>' +
      '<p:spPr><a:xfrm><a:off x="914400" y="914400"/><a:ext cx="6858000" cy="914400"/></a:xfrm></p:spPr>' +
      '<p:txBody><a:bodyPr/><a:p><a:r><a:t>Lecture</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>');
  } else {
    zip.file(part, '<w:document xmlns:w="' + schema + 'wordprocessingml/2006/main">' +
      '<w:body><w:p><w:r><w:t>Lecture</w:t></w:r></w:p></w:body></w:document>');
  }
  const selection = await openSelection([{
    name, mimeType: office + type, buffer: await zip.generateAsync({type: 'nodebuffer'}),
  }]);
  const {page, frame} = selection;
  const viewer = popup ? frame.page() : page;
  const edit = frame.getByRole('button', {name: '編集', exact: true});
  await edit.waitFor({timeout: 30000});
  if (slide) {
    const text = frame.locator('.pptxv-viewport').getByText('Lecture', {exact: true}).first();
    const {width} = await text.boundingBox();
    await page.evaluate(() => window.__MBG_PREVIEW_ZOOM(1.25));
    await viewer.waitForTimeout(200);
    assert((await text.boundingBox()).width > width * 1.2, 'the app zoom should reach slides');
    await page.evaluate(() => window.__MBG_PREVIEW_ZOOM(.8));
    await viewer.waitForTimeout(200);
  }
  await edit.click();
  await checkOfficeCommands(frame);
  if (slide) await frame.getByText('Lecture', {exact: true}).filter({visible: true}).last().dblclick();
  else await frame.locator('.ProseMirror').click();
  await frame.locator('[contenteditable=true]:visible').first().waitFor();
  await viewer.keyboard.insertText('第2回');
  const saved = await Zip.loadAsync(await appliedBytes(selection, name));
  assert.match((await saved.file(part).async('text')).replace(/<[^>]+>/g, ''), /第2回/);
}

async function editAnnotation() {
  const {PDFDocument, PDFName} = require('../../assets/js/upload_compression/pdf-lib.min.js');
  const pdf = await PDFDocument.create();
  pdf.addPage([600, 800]);
  const selection = await openSelection([{
    name: '講義.pdf', mimeType: 'application/pdf', buffer: Buffer.from(await pdf.save()),
  }]);
  const {page, frame} = selection;
  const viewer = popup ? frame.page() : page;
  const click = name => frame.getByRole('button', {name, exact: true}).click();
  await click('編集');
  await click('テキストボックス');
  assert.equal(await frame.getByRole('button', {name: '編集', exact: true}).count(), 0);
  await viewer.mouse.click(380, 400);
  await frame.locator('[contenteditable=true]:visible').waitFor();
  await viewer.keyboard.insertText('出席 第2回');
  const saved = await PDFDocument.load(await appliedBytes(selection, '講義.pdf'));
  const annotations = saved.getPage(0).node.Annots().asArray();
  assert.equal(annotations.length, 1);
  const note = saved.context.lookup(annotations[0]);
  assert.equal(note.lookup(PDFName.of('Subtype')).toString(), '/FreeText');
  assert.equal(note.lookup(PDFName.of('Contents')).decodeText(), '出席 第2回');
}

async function localEdit() {
  const {page, picker, frame} = await openSelection([
    {name: 'one.txt', mimeType: 'text/plain', buffer: Buffer.from('one')},
    {name: 'two.csv', mimeType: 'text/csv', buffer: Buffer.from('\ufeff日本語,2\r\n')},
  ]);
  await share(frame);
  await frame.getByRole('button', {name: '編集', exact: true}).click();
  await frame.locator('.cm-content').fill('提出用');
  await frame.getByRole('button', {name: '表で表示'}).click();
  assert.equal(await frame.locator('.delimited td').textContent(), '提出用');
  await frame.getByRole('button', {name: '編集に戻る'}).click();
  await page.waitForFunction(() => !!window.__MBG_ACTIVE_UPLOAD_PREVIEW?.requestDiscard);
  assert.equal(await page.evaluate(() => window.__MBG_PREVIEW_NAVIGATE('back')), true);
  await frame.getByRole('button', {name: '破棄して閉じる'}).waitFor();
  await frame.locator('.cm-content').press('Escape');
  await frame.locator('.cm-content').press('Escape');
  assert.equal(await frame.locator('.cm-content').textContent(), '提出用');
  assert.equal(await page.evaluate(() => window.__MBG_ACTIVE_UPLOAD_PREVIEW.visible), true);
  await picker.evaluate(input => { input.name = 'changed'; input.dispatchEvent(new Event('change')); });
  await frame.getByRole('button', {name: '添付欄に反映'}).click();
  await frame.getByText('元の添付欄を確認してください').waitFor();
  await share(frame);
  assert.equal(await frame.locator('.cm-content').textContent(), '提出用');
  assert.equal(await picker.evaluate(input => input.files[1].text()), '日本語,2\r\n');
  await picker.evaluate(input => input.removeAttribute('name'));
  await frame.getByRole('button', {name: '添付欄に反映'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  assert.deepEqual(await picker.evaluate(input => Promise.all([...input.files].map(f => f.text()))), ['one', '提出用']);
  assert.deepEqual(await picker.evaluate(async input =>
    Array.from(new Uint8Array(await input.files[1].slice(0, 3).arrayBuffer()))), [239, 187, 191]);
  assert.equal(await page.evaluate(() => submitted), false);
  await page.close();
}

async function rotatePhoto() {
  const sample = new PNG({width: 320, height: 180});
  for (let i = 0; i < sample.width * sample.height; i++) {
    sample.data.writeUInt32BE(i % sample.width < 160 ? 0xff0000ff : 0x0000ffff, i * 4);
  }
  const {page, frame, picker} = await openSelection([
    {name: 'landscape.png', mimeType: 'image/png', buffer: PNG.sync.write(sample)},
  ]);
  await share(frame);
  await frame.getByRole('button', {name: '編集', exact: true}).click();
  await frame.locator('.cropper-crop-box').waitFor();
  await frame.getByRole('button', {name: '右に回転'}).click();
  await frame.getByRole('button', {name: '添付欄に反映'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  const bytes = await picker.evaluate(async input => [...new Uint8Array(await input.files[0].arrayBuffer())]);
  const photo = PNG.sync.read(Buffer.from(bytes));
  assert.deepEqual([photo.width, photo.height], [180, 320], 'rotation should preserve the entire photo');
  assert.equal(photo.data.readUInt32BE(0), 0xff0000ff);
  assert.equal(photo.data.readUInt32BE(photo.data.length - 4), 0x0000ffff);
  const opened = popup ? page.waitForEvent('popup') : null;
  await page.getByText('選択したファイルをプレビュー').click();
  const again = popup ? (await opened).mainFrame() : page.frameLocator('iframe');
  await again.getByRole('button', {name: '編集', exact: true}).click();
  await again.locator('.cropper-crop-box').waitFor();
  await again.getByRole('button', {name: '左に回転'}).click();
  await again.getByRole('button', {name: '添付欄に反映'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  const restored = PNG.sync.read(Buffer.from(await picker.evaluate(async input =>
    [...new Uint8Array(await input.files[0].arrayBuffer())])));
  assert.deepEqual([restored.width, restored.height], [320, 180]);
  assert(restored.data.equals(sample.data), 'round-trip should restore all pixels');
  await page.close();
}

async function trimAudio() {
  // Two seconds of 8 kHz mono PCM. Simulate a WebView with no WAV player.
  const pcm = Buffer.alloc(32044);
  pcm.write('RIFF');
  pcm.writeUInt32LE(pcm.length - 8, 4);
  pcm.write('WAVEfmt ', 8);
  pcm.writeUInt32LE(16, 16);
  pcm.writeUInt16LE(1, 20);
  pcm.writeUInt16LE(1, 22);
  pcm.writeUInt32LE(8000, 24);
  pcm.writeUInt32LE(16000, 28);
  pcm.writeUInt16LE(2, 32);
  pcm.writeUInt16LE(16, 34);
  pcm.write('data', 36);
  pcm.writeUInt32LE(pcm.length - 44, 40);
  const {page, picker} = await openSelection([{name: 'audio.wav', mimeType: 'audio/wav', buffer: pcm}], true);
  await page.locator('audio').dispatchEvent('error');
  await share(page);
  const opened = popup ? page.waitForEvent('popup') : null;
  await page.getByRole('button', {name: '切り取り'}).click();
  const frame = popup ? (await opened).mainFrame() : page.frameLocator('iframe');
  await frame.locator('input[type=number]').last().fill('1');
  await share(frame);
  assert.equal(await picker.evaluate(input => input.files[0].size), pcm.length);
  await frame.getByRole('button', {name: '添付欄に反映'}).click();
  await page.waitForFunction(() => !window.__MBG_ACTIVE_UPLOAD_PREVIEW);
  const size = await picker.evaluate(input => input.files[0].size);
  assert(size > 16000 && size < 17000, 'one second of mono PCM');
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
  await share(frame);
  assert.equal(await page.evaluate(() => submitted), false);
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
  await structuredPreview();
  await textRoundTrip();
  await mixedBreaksAndReselection();
  await fitWorksheet();
  await zoomDocument();
  await editDocument('docx');
  await editDocument('pptx');
  await editAnnotation();
  await localEdit();
  await rotatePhoto();
  await trimAudio();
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
  await pdf.frame.getByRole('button', {name: '共有', exact: true}).waitFor();
  if (count > 16) {
    // Fetch interception serializes the entire POST into a DevTools string
    // (over Node's string limit for a 511 MiB PDF). Only the synthetic PDF
    // viewer remains here. Its CSP restricts connect-src to blob and loopback.
    context.on('request', request => {
      const target = new URL(request.url());
      if (target.origin !== new URL(url).origin && !['blob:', 'data:'].includes(target.protocol)) {
        external.push(target.origin);
      }
    });
    await context.unrouteAll();
  }
  await share(pdf.frame);
  await pdf.close();
  assert.deepEqual(external, []);
} finally {
  await browser.close();
}
