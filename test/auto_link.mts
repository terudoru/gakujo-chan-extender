import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { build } from '../web_scripts/node_modules/esbuild/lib/main.js';

const require = createRequire(new URL('../web_scripts/package.json', import.meta.url));
const { parseHTML, Event: DomEvent } = require('linkedom') as {
  parseHTML(html: string): { document: Document };
  Event: typeof Event;
};
const { PNG } = require('pngjs') as {
  PNG: { sync: { read(bytes: Buffer): { width: number; height: number; data: Buffer } } };
};
const { outputFiles } = await build({
  stdin: {
    contents: `export { linkifyDocument, installAutoLinks } from './web_scripts/src/auto_link/main.ts';
      export { imageQrLink } from './web_scripts/src/auto_link/qr.ts';`,
    resolveDir: fileURLToPath(new URL('../', import.meta.url)),
  },
  bundle: true,
  format: 'esm',
  write: false,
});
const { linkifyDocument, installAutoLinks, imageQrLink } = await import(
  'data:text/javascript;base64,' + Buffer.from(outputFiles[0].contents).toString('base64')
) as {
  linkifyDocument(doc: Document): void;
  installAutoLinks(window: Window): void;
  imageQrLink(image: HTMLImageElement): URL | null;
};

const { document } = parseHTML(`<html><body>
  <p>参照（https://example.org/wiki/Item_(A)）。「http://example.net/path」</p>
  <a href="/internal">https://example.test</a>
  <textarea>https://example.test</textarea>
  <div contenteditable>https://example.test</div>
  <p>ftp://example.org javascript:alert(1) example.org</p>
</body></html>`);
const original = document.body.textContent;
linkifyDocument(document);
linkifyDocument(document);
assert.equal(document.body.textContent, original);
assert.deepEqual(Array.from(document.querySelectorAll('a'), anchor => anchor.getAttribute('href')), [
  'https://example.org/wiki/Item_(A)', 'http://example.net/path', '/internal',
]);
document.querySelector('p')!.append('追記 https://example.com/new。');
linkifyDocument(document);
assert.equal(document.querySelectorAll('a').length, 4);

// Text that runs straight on after an address stays out of the link.
const { document: notice } = parseHTML(`<html><body>
  <p>リポジトリ(https://example.ac.jp/)は利用できます。</p>
  <p>検索(https://example.com/c/u7aokr)から検索・閲覧できます。</p>
  <p>各サイト(https://example.ac.jp/tool/?type=book#top)にて</p>
  <p>A(https://a.example.com/x)とB(https://b.example.com/y[1])まで</p>
  <p>https://example.org/wiki/Item_(B)を参照 [https://example.org/z] https://example.org/資料/1.pdf</p>
</body></html>`);
const noticeText = notice.body.textContent;
linkifyDocument(notice);
assert.equal(notice.body.textContent, noticeText);
assert.deepEqual(Array.from(notice.querySelectorAll('a'), anchor => anchor.textContent), [
  'https://example.ac.jp/', 'https://example.com/c/u7aokr', 'https://example.ac.jp/tool/?type=book#top',
  'https://a.example.com/x', 'https://b.example.com/y[1]',
  'https://example.org/wiki/Item_(B)', 'https://example.org/z', 'https://example.org/資料/1.pdf',
]);

// The app's macOS PDF preview and same-origin dialogs use window.open too.
const opened: string[] = [];
const nativePopups: string[] = [];
const previewUrl = 'http://127.0.0.1:8080/fixture/index.html';
const view = {
  document,
  frames: [],
  location: { origin: 'https://gakujo.example' },
  __MBG_PDF_PREVIEW_URL: previewUrl,
  MbgExternalPageLink: { postMessage: (url: string) => opened.push(url) },
  navigator: { userActivation: { isActive: true } },
  open: (url: string) => nativePopups.push(url),
  setInterval: () => 1,
} as unknown as Window;
Object.defineProperty(document, 'defaultView', { value: view });
const { document: editor } = parseHTML(`<html><body><p>https://example.com/typed</p><img>
  <a target="_blank" href="https://example.org/editor-link">Editor link</a>
</body></html>`);
const frame = document.createElement('iframe');
frame.id = 'main-frame-if';
Object.defineProperty(frame, 'contentWindow', { value: { document: editor } });
document.body.append(frame);
editor.designMode = 'on';
const observed: Element[] = [];
Object.defineProperty(editor, 'defaultView', {
  value: {
    navigator: view.navigator,
    open: view.open,
    IntersectionObserver: class {
      observe(target: Element) { observed.push(target); }
    },
  },
});
const editorImage = editor.querySelector('img')!;
for (const [key, value] of Object.entries({
  complete: true, currentSrc: 'https://gakujo.example/qr.png',
  width: 128, height: 128, naturalWidth: 128, naturalHeight: 128,
})) {
  Object.defineProperty(editorImage, key, { value });
}
Object.defineProperty(editor, 'images', { value: [editorImage] });
Object.defineProperty(globalThis, 'document', { value: document });
installAutoLinks(view);
assert.deepEqual(
  { typed: editor.querySelector('p')!.innerHTML, observed: observed.length },
  { typed: 'https://example.com/typed', observed: 0 },
);
view.open('https://example.org/lesson', '_blank');
view.open(previewUrl, '_blank');
view.open('https://gakujo.example/dialog', '_blank');
assert.deepEqual(opened, ['https://example.org/lesson']);
assert.deepEqual(nativePopups, [previewUrl, 'https://gakujo.example/dialog']);

const editorClick = new DomEvent('click', { bubbles: true, cancelable: true });
Object.defineProperty(editorClick, 'isTrusted', { value: true });
editor.querySelector('a')!.dispatchEvent(editorClick);
editor.defaultView!.open('https://example.org/editor-popup', '_blank');
assert.equal(editorClick.defaultPrevented, true);
assert.deepEqual(opened.slice(1), ['https://example.org/editor-link', 'https://example.org/editor-popup']);
assert.deepEqual(nativePopups, [previewUrl, 'https://gakujo.example/dialog']);

const fixture = PNG.sync.read(readFileSync(new URL('./fixtures/auto_links/url.png', import.meta.url)));
const image = (tainted: boolean) => ({
  naturalWidth: fixture.width,
  naturalHeight: fixture.height,
  ownerDocument: {
    createElement: () => ({
      getContext: () => ({
        drawImage() {},
        fillRect() {},
        getImageData() {
          if (tainted) throw new Error('Tainted canvas');
          return { data: new Uint8ClampedArray(fixture.data) };
        },
      }),
    }),
  },
}) as unknown as HTMLImageElement;
assert.equal(imageQrLink(image(false))?.href, 'https://example.com/qr');
assert.equal(imageQrLink(image(true)), null);
console.log('Auto-link DOM and QR fixture passed');
