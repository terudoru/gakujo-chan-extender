import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';

function documentWithDeferredNavigation(bookmarks = 1) {
  const padding = Buffer.alloc(256 * 1024);
  for (let offset = 0; offset < padding.length; offset += 32) {
    createHash('sha256').update(String(offset)).digest().copy(padding, offset);
  }
  const stream = Buffer.concat([
    Buffer.from(`<< /Type /EmbeddedFile /Length ${padding.length} >>\nstream\n`),
    padding,
    Buffer.from('\nendstream'),
  ]);
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R /Names << /Dests 8 0 R /EmbeddedFiles << /Names [(padding.bin) 7 0 R] >> >> >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 840] /Annots [10 0 R] >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 840] >>',
    stream,
    `<< /Type /Outlines /First 11 0 R /Last ${10 + bookmarks} 0 R /Count ${bookmarks} >>`,
    '<< /Type /Filespec /F (padding.bin) /EF << /F 5 0 R /UF 9 0 R >> >>',
    '<< /Names [(second-page) [4 0 R /Fit]] >>',
    stream,
    '<< /Type /Annot /Subtype /Link /Rect [36 690 466 790] /A << /S /GoTo /D (second-page) >> >>',
  ];
  for (let index = 0; index < bookmarks; index++) {
    const title = bookmarks === 1 ? 'Second page' : Array.from({length: 16},
      (_, chunk) => createHash('sha256').update(`${index}/${chunk}`).digest('hex')).join('');
    const next = index + 1 === bookmarks ? '' : ` /Next ${12 + index} 0 R`;
    objects.push(`<< /Title (${title}) /Parent 6 0 R /Dest (second-page)${next} >>`);
  }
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
let activeUrl = '';
let transferred = 0;
const awaiting = new Map<number, (data: any) => void>();
const context: any = {
  console, onmessage: null, TextEncoder, TextDecoder,
  pdfiumWasmUrl: 'fixture:pdfium.wasm',
  async fetch(resource: string, options: RequestInit) {
    if (resource === 'fixture:pdfium.wasm') {
      return new Response(wasm, {headers: {'Content-Type': 'application/wasm'}});
    }
    assert.equal(resource, activeUrl);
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

async function assertNavigation(pdf: Uint8Array<ArrayBuffer>, bookmarkCount: number) {
  transferred = 0;
  activeUrl = URL.createObjectURL(new Blob([pdf]));
  try {
    const full = await call('loadDocumentFromData', {data: pdf.buffer, useProgressiveLoading: true});
    const range = await call('loadDocumentFromUrl', {
      url: activeUrl, preferRangeAccess: true, useProgressiveLoading: true,
    });
    for (const command of ['loadOutline', 'loadLinks']) {
      const expected = await call(command, {docHandle: full.docHandle, pageIndex: 0});
      const actual = await call(command, {docHandle: range.docHandle, pageIndex: 0});
      if (command === 'loadOutline') assert.equal(expected.outline.length, bookmarkCount);
      assert.match(JSON.stringify(expected), /"pageIndex":1/, command);
      assert.equal(JSON.stringify(actual), JSON.stringify(expected), command);
    }
    assert.ok(transferred > 0 && transferred < pdf.length, `transferred ${transferred}/${pdf.length}`);
    await call('closeDocument', full);
    await call('closeDocument', range);
  } finally {
    URL.revokeObjectURL(activeUrl);
  }
}

async function compressObjects(pdf: Uint8Array<ArrayBuffer>) {
  const qpdfUrl = new URL('../assets/js/upload_compression/qpdf.js', import.meta.url);
  const binary = new URL('qpdf.wasm', qpdfUrl);
  const compiled = await WebAssembly.compile(new Uint8Array(await readFile(binary)));
  const {default: createModule} = await import(qpdfUrl.href);
  const qpdf = await createModule({
    thisProgram: 'qpdf',
    instantiateWasm(imports: WebAssembly.Imports, ready: (instance: WebAssembly.Instance, module: WebAssembly.Module) => void) {
      WebAssembly.instantiate(compiled, imports).then(instance => ready(instance, compiled));
      return {};
    },
  });
  qpdf.FS.writeFile('/input.pdf', pdf);
  assert.equal(qpdf.callMain(['/input.pdf', '--object-streams=generate', '/mostly-compressed.pdf']), 0);
  const output = new Uint8Array(qpdf.FS.readFile('/mostly-compressed.pdf'));
  const description = Buffer.from(output).toString('latin1');
  const streams = description.match(/\/Type\s*\/ObjStm/g);
  assert.ok((streams?.length ?? 0) >= 3);
  assert.match(description, /\/Type \/ObjStm[^>]*\/Filter \/FlateDecode|\/Filter \/FlateDecode[^>]*\/Type \/ObjStm/);
  return output;
}

await call('init');
await assertNavigation(documentWithDeferredNavigation(), 1);
const bookmarkCount = 300;
await assertNavigation(await compressObjects(documentWithDeferredNavigation(bookmarkCount)), bookmarkCount);
