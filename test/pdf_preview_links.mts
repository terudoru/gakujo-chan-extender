import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import vm from 'node:vm';

const require = createRequire(new URL('../web_scripts/package.json', import.meta.url));
const { PNG } = require('pngjs') as {
  PNG: { sync: { read(bytes: Buffer): { width: number; data: Buffer } } };
};
const decodeQr = require('jsqr') as (
  data: Uint8ClampedArray, width: number, height: number,
) => { data: string } | null;
const assets = new URL('../assets/pdf_preview/web/assets/packages/pdfrx/assets/', import.meta.url);
const fixture = PNG.sync.read(readFileSync(new URL('./fixtures/auto_links/url.png', import.meta.url)));

// Draw the QR modules as vectors on a tiny one-page PDF with two kinds of link.
const contents = ['BT /F1 12 Tf 24 220 Td (https://example.org/plain) Tj ET'];
for (let y = 0; y < fixture.width; y += 4) {
  for (let x = 0; x < fixture.width; x += 4) {
    if (fixture.data[(y * fixture.width + x) * 4] === 0) {
      contents.push(`${48 + x} ${172 - y} 4 4 re f`);
    }
  }
}
const stream = contents.join('\n');
const objects = [
  '<< /Type /Catalog /Pages 2 0 R >>',
  '<< /Type /Pages /Count 1 /Kids [3 0 R] >>',
  '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 256 256] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R /Annots [6 0 R] >>',
  '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  `<< /Length ${stream.length} >>\nstream\n${stream}\nendstream`,
  '<< /Type /Annot /Subtype /Link /Rect [16 186 210 203] /A << /S /URI /URI (https://example.org/annotation) >> >>',
];
let pdf = '%PDF-1.4\n';
const offsets = objects.map((object, i) => {
  const offset = pdf.length;
  pdf += `${i + 1} 0 obj\n${object}\nendobj\n`;
  return offset.toString().padStart(10, '0');
});
const xref = pdf.length;
pdf += `xref\n0 7\n0000000000 65535 f \n${offsets.map(offset => offset + ' 00000 n \n').join('')}`;
pdf += `trailer\n<< /Size 7 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;

const wasm = readFileSync(new URL('pdfium.wasm', assets));
const context = vm.createContext({
  console,
  TextEncoder,
  TextDecoder,
  self: { location: { href: 'fixture:worker' } },
  pdfiumWasmUrl: 'fixture:pdfium.wasm',
  fetch: async () => new Response(wasm, { headers: { 'Content-Type': 'application/wasm' } }),
  postMessage(message: { id?: number; status?: string; result?: unknown; error?: unknown }) {
    if (message.id == null) return;
    const waiter = pending.get(message.id)!;
    pending.delete(message.id);
    if (message.status === 'success') waiter.resolve(message.result);
    else waiter.reject(new Error(JSON.stringify(message.error)));
  },
});
const pending = new Map<number, { resolve(value: unknown): void; reject(error: Error): void }>();
let sequence = 0;
function run<T>(command: string, parameters = {}) {
  const id = ++sequence;
  return new Promise<unknown>((resolve, reject) => {
    pending.set(id, { resolve, reject });
    context.onmessage({ data: { id, command, parameters } });
  }) as Promise<T>;
}

vm.runInContext(readFileSync(new URL('pdfium_worker.js', assets), 'utf8'), context);
await run('init');
const { docHandle } = await run<{ docHandle: number }>('loadDocumentFromData', {
  data: new TextEncoder().encode(pdf).buffer,
});
try {
  const page = { docHandle, pageIndex: 0 };
  const { links } = await run<{ links: { url: string; rects: number[][] }[] }>('loadLinks', {
    ...page, enableAutoLinkDetection: true,
  });
  assert.deepEqual(Array.from(links, link => link.url).sort(), [
    'https://example.org/annotation', 'https://example.org/plain',
  ]);
  assert(links.every(link => link.rects.length > 0));

  const { imageData } = await run<{ imageData: ArrayBuffer }>('renderPage', {
    ...page, width: 512, height: 512, rotation: 0, backgroundColor: 0xffffffff,
  });
  assert.equal(decodeQr(new Uint8ClampedArray(imageData), 512, 512)?.data, 'https://example.com/qr');
} finally {
  await run('closeDocument', { docHandle });
}
console.log('Bundled PDFium detected annotation and text links and rendered the QR fixture.');
