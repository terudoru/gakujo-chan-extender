import '../src/pdf_preview_orientation/main.js';

// Shared by the sandboxed iframe and the Apple popup (via popup_relay.js).
// Consume one file and load only its viewer. Never take a URL from a message.
export const MAX_PAGES = 2000;
const lifetime = new AbortController();
export const {signal} = lifetime;
export const preview: {zoom?: (factor: number) => void} = {};
export const notify = (message: string | {type: 'mbg-preview-page'; page: number}) =>
  window.parent.postMessage(message, '*');

export function fail() {
  if (signal.aborted) return;
  lifetime.abort();
  notify('mbg-preview-failed');
}

let received = false;
window.addEventListener('pagehide', () => lifetime.abort(), {once: true});
window.addEventListener('keydown', event => {
  if (event.key === 'Escape' && !event.defaultPrevented && !event.isComposing) notify('mbg-preview-close');
}, {signal});
window.addEventListener('message', event => {
  if (!event.source || (event.source !== window.parent && event.source !== window.parent.top)) return;
  const msg = event.data;
  if (msg?.type === 'mbg-preview-zoom') {
    if (Number.isFinite(msg.factor) && msg.factor > 0) preview.zoom?.(Math.max(.75, Math.min(1.33, msg.factor)));
    return;
  }
  if (received) return;
  if (msg?.type === 'mbg-preview-title' && typeof msg.name === 'string') {
    document.title = msg.name.trim().slice(0, 200) || 'ファイルプレビュー';
    return;
  }
  if (msg?.type === 'mbg-preview-text') {
    received = true;
    const {text, note = ''} = msg;
    if (typeof text !== 'string' || text.length > 4000000 ||
        typeof note !== 'string' || note.length > 4000000) return fail();
    void import('./text.js').then(module => module.show(text, note)).catch(fail);
  } else if (msg?.type === 'mbg-preview-image') {
    received = true;
    const {data, mime} = msg;
    if (!(data instanceof ArrayBuffer) || !data.byteLength || data.byteLength > 64 * 1024 * 1024 ||
        !['image/png', 'image/jpeg', 'image/webp'].includes(mime)) return fail();
    void import('./image.js').then(module => module.show(new Blob([data], {type: mime}))).catch(fail);
  } else {
    const data = msg?.type === 'mbg-preview-pdf' ? msg.data : msg;
    if (!(data instanceof ArrayBuffer || data instanceof Blob)) return;
    received = true;
    const length = data instanceof Blob ? data.size : data.byteLength;
    if (!length || length > 512 * 1024 * 1024) return fail();
    const page = msg.initialPage;
    const initial = Number.isInteger(page) && page >= 1 && page <= MAX_PAGES ? page : undefined;
    void import('./embedpdf.js').then(module => module.show(data, initial)).catch(fail);
  }
}, {signal});
notify('mbg-preview-ready');
