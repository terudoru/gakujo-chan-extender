// Shoots the wiki images of the file preview, using sample documents only.
//   npm --prefix web_scripts ci
//   node tool/wiki_screenshots/preview_pages.mjs   (writes build/wiki/images)

import assert from 'node:assert/strict';
import {once} from 'node:events';
import {mkdir, readdir, readFile, stat} from 'node:fs/promises';
import {createServer} from 'node:http';
import {createRequire} from 'node:module';
import {basename, extname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../../', import.meta.url));
const require = createRequire(new URL('../../web_scripts/package.json', import.meta.url));
const {chromium} = require('playwright-core');
const Zip = require('../assets/js/upload_compression/jszip.min.js');
const {PDFDocument} = require('../assets/js/upload_compression/pdf-lib.min.js');
const output = resolve(root, 'build/wiki/images');
const office = 'application/vnd.openxmlformats-officedocument.';
const lecture = 'データサイエンス総論Ⅰ 第3回';
const readings = [
  ['地点', '午前（℃）', '午後（℃）', '差（℃）'],
  ['中庭', 18.2, 22.6, 4.4],
  ['図書館前', 17.6, 21.0, 3.4],
  ['実習棟前', 19.1, 23.3, 4.2],
  ['並木道', 17.8, 20.7, 2.9],
  ['正門前', 18.7, 23.8, 5.1],
];
const prose = [
  ['観測データの整理', 'title'],
  [lecture, 'subtitle'],
  ['1. 実習の目的', 'heading'],
  ['学内の5地点で午前と午後の気温を測定し、場所と時間帯による違いを比べる。'],
  ['2. 結果', 'heading'],
  ['すべての地点で午後の気温が高くなった。増加幅は正門前が5.1℃で最も大きく、並木道は2.9℃で最も小さかった。'],
  ['3. 次回の観測', 'heading'],
  ['日陰の有無と風の強さを記録し、気温の差との関係を調べる。'],
];

const schema = 'http://schemas.openxmlformats.org/';
const relationships = schema + 'officeDocument/2006/relationships';
const escapeXml = value => String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;');

function officePackage(main, type, sheet) {
  const zip = new Zip();
  zip.file('[Content_Types].xml', `<Types xmlns="${schema}package/2006/content-types">
    <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
    <Override PartName="/${main}" ContentType="${office}${type}.main+xml"/>
    ${sheet ? `<Override PartName="/xl/${sheet}" ContentType="${office}spreadsheetml.worksheet+xml"/>` : ''}
    </Types>`);
  function relationship(path, type, target) {
    zip.file(path, `<Relationships xmlns="${schema}package/2006/relationships">
      <Relationship Id="rId1" Type="${relationships}/${type}" Target="${target}"/>
      </Relationships>`);
  }
  relationship('_rels/.rels', 'officeDocument', main);
  if (sheet) relationship('xl/_rels/workbook.xml.rels', 'worksheet', sheet);
  return zip;
}

async function word() {
  const type = 'wordprocessingml.document';
  const main = 'word/document.xml';
  const zip = officePackage(main, type);
  const formats = {
    title: '<w:b/><w:color w:val="183F53"/><w:sz w:val="48"/>',
    subtitle: '<w:color w:val="41616F"/><w:sz w:val="23"/>',
    heading: '<w:b/><w:color w:val="183F53"/><w:sz w:val="29"/>',
  };
  const body = prose.map(([line, style]) => `<w:p>
    <w:pPr><w:spacing w:before="${style === 'heading' ? 180 : 0}" w:after="120"/></w:pPr>
    <w:r><w:rPr>${formats[style] || '<w:sz w:val="23"/>'}</w:rPr><w:t>${escapeXml(line)}</w:t></w:r>
    </w:p>`).join('');
  zip.file(main, `<w:document xmlns:w="${schema}wordprocessingml/2006/main"><w:body>${body}
    <w:sectPr><w:pgSz w:w="11906" w:h="16838"/>
    <w:pgMar w:top="630" w:bottom="720" w:left="900" w:right="900"/></w:sectPr></w:body></w:document>`);
  return {kind: 'office', format: 'docx', name: '観測データの整理.docx', mime: office + type,
    bytes: await zip.generateAsync({type: 'nodebuffer'})};
}

async function excel() {
  const type = 'spreadsheetml.sheet';
  const sheet = 'worksheets/sheet1.xml';
  const zip = officePackage('xl/workbook.xml', type, sheet);
  const xml = schema + 'spreadsheetml/2006/main';
  zip.file('xl/workbook.xml', `<workbook xmlns="${xml}" xmlns:r="${relationships}">
    <sheets><sheet name="気温の観測記録" sheetId="1" r:id="rId1"/></sheets></workbook>`);
  const rows = readings.map((row, index) => {
    const cells = row.map((value, col) => {
      const address = 'ABCD'[col] + (index + 1);
      return typeof value === 'number' ? `<c r="${address}"><v>${value}</v></c>`
        : `<c r="${address}" t="inlineStr"><is><t>${escapeXml(value)}</t></is></c>`;
    }).join('');
    return `<row r="${index + 1}" ht="24" customHeight="1">${cells}</row>`;
  }).join('');
  zip.file('xl/' + sheet, `<worksheet xmlns="${xml}">
    <cols><col min="1" max="4" width="19" customWidth="1"/></cols><sheetData>${rows}</sheetData></worksheet>`);
  return {kind: 'office', format: 'xlsx', name: '気温の観測記録.xlsx', mime: office + type,
    bytes: await zip.generateAsync({type: 'nodebuffer'})};
}

// Draw the sample attachments in a scratch browser page. The screenshots
// below are unmodified PNGs captured from the real preview.
async function visualFixtures(page) {
  return page.evaluate(async ({lecture, readings}) => {
    const {BufferTarget, CanvasSource, Output, WebMOutputFormat} = await import('/fixture-video.mjs');
    const canvas = document.createElement('canvas');
    const ink = '#183f53';
    function start(width, height, background) {
      canvas.width = width;
      canvas.height = height;
      fill(background, 0, 0, width, height);
    }
    function fill(color, x, y, w, h) {
      const g = canvas.getContext('2d');
      g.fillStyle = color;
      g.fillRect(x, y, w, h);
    }
    function text(value, x, y, size, color = ink, weight = 400) {
      const g = canvas.getContext('2d');
      g.fillStyle = color;
      g.font = `${weight} ${size}px "Yu Gothic", "Hiragino Sans", "Noto Sans CJK JP", sans-serif`;
      g.fillText(value, x, y);
    }
    function lecturePage() {
      start(1200, 820, '#fff');
      fill(ink, 0, 0, 1200, 14);
      text(lecture, 82, 88, 26);
      text('観測データを読み解く', 82, 167, 56, ink, 700);
      text('気温の違いから、測定条件の影響を考える。', 82, 224, 29);
      fill('#eaf2f2', 82, 269, 1036, 101);
      text('測定する時刻と条件をそろえる。', 108, 330, 32, ink, 700);
      text('実習の手順', 82, 445, 35, ink, 700);
      const steps = ['学内の5地点で午前と午後の気温を測る。', '地点ごとに午後と午前の差を計算する。', '日陰の有無を記録して結果を比較する。'];
      steps.forEach((line, i) => {
        const y = 511 + i * 61;
        fill('#3a7a79', 84, y - 17, 16, 16);
        text(line, 130, y, 28);
      });
      fill('#d0dfe1', 82, 734, 1036, 2);
      text('講義資料  /  観測と集計', 82, 778, 24);
    }
    function chart(count, title, subtitle) {
      start(820, 475, '#eff4f2');
      fill(ink, 0, 0, 820, 10);
      text(title, 56, 67, 36, ink, 700);
      text(subtitle, 56, 106, 21);
      for (const step of [0, 1, 2, 3, 4, 5]) {
        const x = 184 + step * 100;
        fill('#cbd8d6', x, 139, 1, 236);
        text(String(step), x - 5, 405, 20);
      }
      readings.slice(1, 1 + count).forEach(([label, , , diff], i) => {
        const y = 148 + i * 46;
        text(label, 55, y + 22, 22);
        fill('#377c77', 185, y, diff * 100, 28);
        text(diff.toFixed(1), 194 + diff * 100, y + 22, 20);
      });
      text('午後と午前の気温差（℃）', 185, 444, 22);
    }
    lecturePage();
    const pdfArt = canvas.toDataURL('image/png').split(',')[1];
    chart(5, '地点別の気温差', lecture);
    const image = canvas.toDataURL('image/png').split(',')[1];

    // The animated observation chart is the source video. It has no soundtrack.
    const target = new BufferTarget();
    const output = new Output({format: new WebMOutputFormat(), target});
    const source = new CanvasSource(canvas, {codec: 'vp8', bitrate: 650000});
    output.addVideoTrack(source, {frameRate: 8});
    await output.start();
    for (let frame = 0; frame < 40; frame++) {
      if (frame % 5 === 0 && frame < 25) chart(frame / 5 + 1, '観測結果の集計', lecture);
      await source.add(frame / 8, 1 / 8);
    }
    await output.finalize();
    const video = new Uint8Array(target.buffer).toBase64();
    return {pdfArt, image, video};
  }, {lecture, readings});
}

async function pdf(art) {
  const document = await PDFDocument.create();
  const page = document.addPage([510, 348.5]);
  const png = await document.embedPng(Buffer.from(art, 'base64'));
  page.drawImage(png, {x: 0, y: 0, width: page.getWidth(), height: page.getHeight()});
  return {kind: 'pdf', name: '観測データを読み解く.pdf', mime: 'application/pdf', bytes: await document.save()};
}

const staticAssets = new Set(await readdir(resolve(root, 'assets/preview')));
const fonts = new Set(['NotoSansCJK-Regular.ttc', 'unifont.otf']);
const relay = (await readFile(resolve(root, 'lib/src/generated/popup_relay.g.dart'), 'utf8')).split("'''")[1];
const mimeTypes = {'.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript',
  '.css': 'text/css', '.wasm': 'application/wasm', '.ttc': 'font/collection', '.otf': 'font/otf'};
const server = createServer(async (req, res) => {
  try {
    const path = new URL(req.url, 'http://127.0.0.1').pathname;
    const name = basename(path);
    let body;
    if (path === '/') {
      body = '<!doctype html><html lang="ja"><meta charset="utf-8"></html>';
    } else if (path === '/fixture-video.mjs') {
      body = await readFile(resolve(root, 'web_scripts/node_modules/mediabunny/dist/bundles/mediabunny.mjs'));
    } else if (path === '/popup_relay.js') {
      body = relay;
    } else if (path === '/' + name && staticAssets.has(name)) {
      body = await readFile(resolve(root, 'assets/preview', name));
    } else if (path === '/assets/assets/' + name && fonts.has(name)) {
      body = await readFile(resolve(root, 'assets/fonts', name));
    } else {
      res.writeHead(404).end();
      return;
    }
    res.writeHead(200, {'Content-Type': path === '/' ? mimeTypes['.html'] : mimeTypes[extname(path)],
      'Access-Control-Allow-Origin': '*'}).end(body);
  } catch {
    res.writeHead(500).end();
  }
});

async function openPreview(opener, fixture) {
  const {bytes, ...fileInfo} = fixture;
  const popup = opener.waitForEvent('popup');
  await opener.evaluate(({base64, kind, name, mime, format}) => {
    const data = Uint8Array.fromBase64(base64).buffer;
    const file = new File([data], name, {type: mime});
    window.previewState = 'waiting';
    window.addEventListener('message', ({source, data: message}) => {
      if (source !== window.viewer) return;
      if (message === 'mbg-preview-ready') {
        source.postMessage({type: 'mbg-preview-title', original: file, name, destination: 'local'}, '*');
        source.postMessage({type: 'mbg-preview-' + kind, data, file, mime, format,
          text: kind === 'text' ? new TextDecoder().decode(data) : undefined}, '*');
      } else if (message === 'mbg-preview-loaded' || message === 'mbg-preview-failed') {
        window.previewState = message;
      }
    });
    window.viewer = window.open('/index.html');
  }, {...fileInfo, base64: Buffer.from(bytes).toString('base64')});
  const page = await popup;
  await opener.waitForFunction(() => window.previewState !== 'waiting');
  assert.equal(await opener.evaluate(() => window.previewState), 'mbg-preview-loaded', fixture.name);
  return page;
}

function button(frame, name) {
  return frame.getByRole('button', {name, exact: true});
}

async function drag(page, from, to) {
  await page.mouse.move(...from);
  await page.mouse.down();
  await page.mouse.move(...to, {steps: 15});
  await page.mouse.up();
}

async function capture(context, origin, name, fixture, action, phone = false) {
  const opener = await context.newPage();
  let page;
  try {
    await opener.goto(origin);
    page = await openPreview(opener, fixture);
    if (phone) await page.setViewportSize({width: 390, height: 760});
    await action(page, page);
    await page.mouse.move(phone ? 389 : 959, phone ? 759 : 639);
    await page.locator('body').evaluate(async () => {
      await document.fonts.ready;
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    });
    const target = resolve(output, `preview-${name}.png`);
    await page.screenshot({path: target, animations: 'disabled', caret: 'hide'});
    const bytes = (await stat(target)).size;
    console.log(`preview-${name}.png (${Math.round(bytes / 1024)} KiB)`);
  } finally {
    await page?.close();
    await opener.close();
  }
}

let browser;
try {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const origin = `http://127.0.0.1:${server.address().port}`;
  browser = await chromium.launch({channel: process.env.MBG_BROWSER || (process.platform === 'win32' ? 'msedge' : undefined),
    chromiumSandbox: true});
  const context = await browser.newContext({locale: 'ja-JP', viewport: {width: 960, height: 640},
    deviceScaleFactor: 2, colorScheme: 'light', reducedMotion: 'reduce', serviceWorkers: 'block'});
  context.setDefaultTimeout(20000);
  await context.route('**/*', route => {
    const url = new URL(route.request().url());
    return url.origin === origin || ['blob:', 'data:'].includes(url.protocol) ? route.continue() : route.abort();
  });
  await mkdir(output, {recursive: true});
  const scratch = await context.newPage();
  await scratch.goto(origin);
  const art = await visualFixtures(scratch);
  await scratch.close();
  const report = await word();
  const textFile = (name, mime, content) => ({kind: 'text', name, mime, bytes: Buffer.from(content)});
  const csv = textFile('気温の観測記録.csv', 'text/csv', readings.map(row => row.join(',')).join('\r\n'));
  const markdown = textFile('第3回_実習ノート.md', 'text/markdown', `# 観測データの整理

${lecture}

## 実習の目的

学内の5地点で気温を測り、午前と午後の違いを調べる。

## 観測結果

| 地点 | 午前 | 午後 | 気温差 |
| --- | ---: | ---: | ---: |
| 中庭 | 18.2℃ | 22.6℃ | 4.4℃ |
| 並木道 | 17.8℃ | 20.7℃ | 2.9℃ |
| 正門前 | 18.7℃ | 23.8℃ | 5.1℃ |

## 次回までに

- 日陰の有無を記録する
- **測定時刻**をそろえて再測定する
`);
  const shots = [
    ['pdf', await pdf(art.pdfArt), async (frame, page) => {
      await button(frame, '編集').click();
      await button(frame, '蛍光ペン').click();
      await drag(page, [203, 350], [459, 350]);
    }],
    ['csv', csv, async frame => {
      await button(frame, '表で表示').click();
      await frame.locator('.delimited td').last().waitFor();
    }],
    ['markdown', markdown, async frame => {
      await button(frame, 'プレビュー').click();
      await frame.locator('.markdown-body h1').waitFor();
    }],
    ['word', report, async frame => {
      await button(frame, '編集').click();
      await frame.locator('.ProseMirror[contenteditable=true]').first().waitFor();
    }],
    ['excel', await excel(), async frame => {
      await frame.getByText('図書館前', {exact: true}).first().waitFor();
    }],
    ['image', {kind: 'image', name: '地点別の気温差.png', mime: 'image/png', bytes: Buffer.from(art.image, 'base64')},
      async (frame, page) => {
        await button(frame, '編集').click();
        const crop = frame.locator('.cropper-crop-box');
        await crop.waitFor();
        const box = await crop.boundingBox();
        await drag(page, [box.x + box.width - 2, box.y + box.height - 2],
          [box.x + box.width - 63, box.y + box.height - 38]);
      }],
    ['media', {kind: 'media', name: '観測結果の集計.webm', mime: 'video/webm', bytes: Buffer.from(art.video, 'base64')},
      async frame => {
        const player = frame.locator('video');
        await player.evaluate(async video => {
          await video.play();
          const reached = new Promise(resolve => video.addEventListener('seeked', resolve, {once: true}));
          video.currentTime = 3;
          await reached;
          await new Promise(resolve => video.requestVideoFrameCallback(resolve));
          video.pause();
        });
        await frame.getByLabel('開始（秒）').fill('0.8');
        await frame.getByLabel('終了（秒）').fill('3.9');
        await frame.getByLabel('終了（秒）').blur();
      }],
    ['phone', report, async frame => {
      await button(frame, '用紙表示').waitFor();
      await frame.getByText('観測データの整理', {exact: true}).first().waitFor();
    }, true],
  ];
  const failures = [];
  for (const [name, fixture, action, phone] of shots) {
    try {
      await capture(context, origin, name, fixture, action, phone);
    } catch (error) {
      failures.push(new Error(`preview-${name}.png: ${error.message}`, {cause: error}));
    }
  }
  if (failures.length) throw new AggregateError(failures, failures.map(error => error.message).join('\n'));
} finally {
  await browser?.close();
  server.close();
}
