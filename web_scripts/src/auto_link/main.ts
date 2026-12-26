import { find } from 'linkifyjs';
import { QrCode } from 'lucide';
import { injectedButton } from '../shared/design.js';
import { mainFrameFirstDocuments } from '../shared/main_frame_document.js';
import { watchPage } from '../shared/page_watch.js';
import { imageQrLink, webUrl } from './qr.js';

const installed = Symbol.for('mbg.auto-link');
const ignored = 'a, script, style, input, textarea, select, button, [contenteditable]';
// Notices run straight on after an address, as in "(https://…/)は".
const punctuation = /[、。，．！？；：（）「」『』【】〈〉《》〔〕［］｛｝…\u3000ぁ-ん]/;
const scanned = new WeakMap<Text, string>();
const generated = new WeakSet<Element>();

// Brackets inside an address come in pairs, so a lone closing one ends it.
function trimUrl(text: string) {
  const value = text.split(punctuation, 1)[0];
  const open: string[] = [];
  for (let i = 0; i < value.length; i++) {
    if (value[i] === '(') open.push(')');
    else if (value[i] === '[') open.push(']');
    else if ((value[i] === ')' || value[i] === ']') && open.pop() !== value[i]) return value.slice(0, i);
  }
  return value;
}

export function linkifyDocument(doc: Document) {
  if (doc.designMode === 'on') return;
  const walker = doc.createTreeWalker(doc.body, 4 /* SHOW_TEXT */);
  const pending: Text[] = [];
  for (let node = walker.nextNode(); node; node = walker.nextNode()) {
    if (/https?:\/\//i.test(node.nodeValue ?? '')) pending.push(node as Text);
  }
  for (const node of pending) {
    if (node.parentElement?.closest(ignored) || scanned.get(node) === node.data) continue;
    scanned.set(node, node.data);
    const fragment = doc.createDocumentFragment();
    let offset = 0;
    // Search again after each address: one match can swallow the next.
    for (let from = 0; ;) {
      const match = find(node.data.slice(from), 'url')[0];
      if (!match) break;
      const value = trimUrl(match.value);
      const start = from + match.start;
      from = start + (value.length || match.value.length);
      const url = webUrl(value);
      if (!url) continue;
      const anchor = doc.createElement('a');
      anchor.href = url.href;
      anchor.title = url.href;
      anchor.textContent = value;
      generated.add(anchor);
      fragment.append(node.data.slice(offset, start), anchor);
      offset = from;
    }
    if (offset) {
      fragment.append(node.data.slice(offset));
      node.replaceWith(fragment);
    }
  }
}

export function installAutoLinks(win: Window) {
  const channel = (win as Window & {
    MbgExternalPageLink?: { postMessage(url: string): void };
    [installed]?: true;
  });
  if (channel[installed] || !channel.MbgExternalPageLink) return;
  channel[installed] = true;
  const open = (url: URL) => channel.MbgExternalPageLink!.postMessage(url.href);
  const documents = new Map<Document, (dispose?: boolean) => void>();
  const qrCache = new Map<string, URL | null>();

  function watchDocument(doc: Document) {
    const view = doc.defaultView;
    if (!view) return () => {};
    const click = (event: MouseEvent) => {
      if (!event.isTrusted || event.defaultPrevented || event.button > 1) return;
      const anchor = (event.target as Element | null)?.closest?.('a[href]');
      if (!anchor || anchor.hasAttribute('download')) return;
      const href = (anchor as HTMLAnchorElement).href;
      const url = webUrl(href);
      const target = anchor.getAttribute('target') ?? doc.querySelector('base[target]')?.getAttribute('target');
      if (!url || (!generated.has(anchor) &&
          (!target || /^_(self|parent|top)$/i.test(target) || url.origin === win.location.origin))) return;
      event.preventDefault();
      event.stopImmediatePropagation();
      open(url);
    };
    doc.addEventListener('click', click, true);
    doc.addEventListener('auxclick', click, true);
    const originalOpen = view.open;
    const externalOpen: typeof view.open = function (this: Window, value, target, features) {
      const url = webUrl(String(value));
      if (url && url.origin !== win.location.origin &&
          url.href !== win.__MBG_PDF_PREVIEW_URL &&
          !/^_(self|parent|top)$/i.test(target ?? '') && view.navigator.userActivation?.isActive) {
        open(url);
        return null;
      }
      return originalOpen.call(this, value, target, features);
    };
    view.open = externalOpen;

    const scans = new Map<HTMLImageElement, { src: string; button?: HTMLButtonElement }>();
    const Observer = view.IntersectionObserver;
    const observer = typeof Observer === 'function' ? new Observer(entries => {
      if (doc.designMode === 'on') return;
      for (const { target, isIntersecting } of entries) {
        if (!isIntersecting) continue;
        const image = target as HTMLImageElement;
        observer?.unobserve(image);
        const scan = scans.get(image);
        if (!scan || !image.isConnected || scan.src !== image.currentSrc) continue;
        if (!qrCache.has(scan.src)) {
          // Bound the cache across long browsing sessions.
          if (qrCache.size >= 256) qrCache.delete(qrCache.keys().next().value!);
          qrCache.set(scan.src, imageQrLink(image));
        }
        const url = qrCache.get(scan.src);
        if (!url) continue;
        const button = injectedButton(doc, url.href, { icon: QrCode });
        button.style.cssText = 'width:26px;height:26px;margin-inline:4px';
        button.addEventListener('click', event => {
          if (event.isTrusted) open(url);
        });
        // Avoid placing a button inside an existing link.
        (image.closest('a') ?? image).after(button);
        scan.button = button;
      }
    }) : null;

    return (dispose = false) => {
      if (dispose) {
        doc.removeEventListener('click', click, true);
        doc.removeEventListener('auxclick', click, true);
        if (view.open === externalOpen) view.open = originalOpen;
        observer?.disconnect();
        return;
      }
      if (doc.designMode === 'on') return;
      linkifyDocument(doc);
      if (!observer) return;
      for (const [image, scan] of scans) {
        if (image.isConnected && scan.src === image.currentSrc) continue;
        observer.unobserve(image);
        scan.button?.remove();
        scans.delete(image);
      }
      for (const image of Array.from(doc.images)) {
        if (scans.has(image) || image.closest('[contenteditable]') ||
            !image.complete || !image.currentSrc ||
            Math.min(image.naturalWidth, image.naturalHeight, image.width, image.height) < 64) continue;
        scans.set(image, { src: image.currentSrc });
        observer.observe(image);
      }
    };
  }

  function update() {
    const docs = mainFrameFirstDocuments().filter(doc => doc.body);
    for (const [doc, scan] of documents) {
      if (docs.includes(doc)) continue;
      scan(true);
      documents.delete(doc);
    }
    for (const doc of docs) {
      if (!documents.has(doc)) documents.set(doc, watchDocument(doc));
      documents.get(doc)!();
    }
  }
  watchPage(win, update, { fallbackMs: 3000, legacyIntervalMs: 3000 });
  update();
}

if (typeof window !== 'undefined') installAutoLinks(window);
