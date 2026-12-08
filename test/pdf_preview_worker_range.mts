import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';

function documentWithDeferredNavigation() {
  const padding = Buffer.alloc(256 * 1024);
  const stream = Buffer.concat([
    Buffer.from(`<< /Length ${padding.length} >>\nstream\n`),
    padding,
    Buffer.from('\nendstream'),
  ]);
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R /Names << /Dests 8 0 R >> >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 840] /Annots [10 0 R] >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 840] >>',
    stream,
    '<< /Type /Outlines /First 7 0 R /Last 7 0 R /Count 1 >>',
    '<< /Title (Second page) /Parent 6 0 R /Dest (second-page) >>',
    '<< /Names [(second-page) [4 0 R /Fit]] >>',
    stream,
    '<< /Type /Annot /Subtype /Link /Rect [36 690 466 790] /A << /S /GoTo /D (second-page) >> >>',
  ];
  const parts = [Buffer.from('%PDF-1.7\n')];
  let offset = parts[0].length;
  const xref = ['0000000000 65535 f \n'];
  for (const [index, object] of objects.entries()) {
    xref.push(`${String(offset).padStart(10, '0')} 00000 n \n`);
    const entry = Buffer.concat([
      Buffer.from(`${index + 1} 0 obj\n`),
      typeof object === 'string' ? Buffer.from(object) : object,
      Buffer.from('\nendobj\n'),
    ]);
    parts.push(entry);
    offset += entry.length;
  }
  parts.push(Buffer.from(
    `xref\n0 ${xref.length}\n${xref.join('')}trailer\n` +
    `<< /Size ${xref.length} /Root 1 0 R >>\nstartxref\n${offset}\n%%EOF\n`,
  ));
  return new Uint8Array(Buffer.concat(parts));
}

const [workerPath, wasmPath] = process.argv.slice(2);
const source = await readFile(workerPath, 'utf8');
const wasm = new Uint8Array(await readFile(wasmPath));
const pdf = documentWithDeferredNavigation();
const url = URL.createObjectURL(new Blob([pdf]));
let transferred = 0;
const awaiting = new Map<number, (data: any) => void>();
const context: any = {
  console, onmessage: null, TextEncoder, TextDecoder,
  pdfiumWasmUrl: 'fixture:pdfium.wasm',
  async fetch(resource: string, options: RequestInit) {
    if (resource === 'fixture:pdfium.wasm') {
      return new Response(wasm, {headers: {'Content-Type': 'application/wasm'}});
    }
    assert.equal(resource, url);
    const response = await fetch(resource, options);
    assert.equal(response.status, 206);
    transferred += Number(response.headers.get('Content-Length'));
    return response;
  },
  postMessage(message: any) {
    const resolve = awaiting.get(message.id);
    if (resolve) {
      awaiting.delete(message.id);
      resolve(message);
    }
  },
};
context.self = context;
context.location = {href: 'blob:fixture-worker'};
vm.runInNewContext(source, context);
let lastId = 0;
async function call(command: string, parameters: object = {}) {
  const id = ++lastId;
  const reply = await new Promise<any>(resolve => {
    awaiting.set(id, resolve);
    context.onmessage({data: {id, command, parameters}});
  });
  assert.equal(reply.status, 'success', reply.error);
  return reply.result;
}

try {
  await call('init');
  const full = await call('loadDocumentFromData', {data: pdf.buffer, useProgressiveLoading: true});
  const range = await call('loadDocumentFromUrl', {url, preferRangeAccess: true, useProgressiveLoading: true});
  for (const command of ['loadOutline', 'loadLinks']) {
    const expected = JSON.stringify(await call(command, {docHandle: full.docHandle, pageIndex: 0}));
    const actual = JSON.stringify(await call(command, {docHandle: range.docHandle, pageIndex: 0}));
    assert.match(expected, /"pageIndex":1/, command);
    assert.equal(actual, expected, command);
  }
  assert.ok(transferred > 0 && transferred < pdf.length, `transferred ${transferred}/${pdf.length}`);
  await call('closeDocument', full);
  await call('closeDocument', range);
} finally {
  URL.revokeObjectURL(url);
}
