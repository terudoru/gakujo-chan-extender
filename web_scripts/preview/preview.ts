import '../src/pdf_preview_orientation/main.js';

// Shared by the sandboxed iframe and the Apple popup (via popup_relay.js).
// Consume one file and load only its viewer. Never take a URL from a message.
export const MAX_PAGES = 2000;
const lifetime = new AbortController();
export const {signal} = lifetime;
export const preview: {zoom?: (factor: number) => void; destination?: 'local' | 'remote'} = {};
const limit = 64 * 1024 * 1024;
let discard: HTMLButtonElement | undefined;
let failedEdit: (() => void) | undefined;
let name = '';
let replacing = false;
let endpoint = '';

export function notify(message: string | {type: 'mbg-preview-page'; page: number}) {
  if (message === 'mbg-preview-close' && discard) {
    discard.focus();
    if (discard.disabled || discard.textContent === '編集を破棄') {
      discard.textContent = '破棄して閉じる';
      setTimeout(() => { if (discard) discard.textContent = '編集を破棄'; }, 4000);
      return;
    }
  }
  window.parent.postMessage(message, '*');
}

export function button(label: string, run: () => void) {
  const element = document.createElement('button');
  element.type = 'button';
  element.textContent = label;
  element.onclick = event => { if (event.isTrusted) run(); };
  return element;
}

export function beginEdit(save: () => Promise<Blob>, hint = '') {
  if (discard || !preview.destination) return;
  notify('mbg-preview-editing');
  const remote = preview.destination === 'remote';
  const bar = document.createElement('div');
  bar.className = 'edit-bar';
  const status = document.createElement('span');
  status.setAttribute('role', 'status');
  status.textContent = hint;
  discard = button('編集を破棄', () => notify('mbg-preview-close'));
  const cancel = discard;
  const apply = button(remote ? '再提出用に保持' : '添付欄に反映', async () => {
    if (remote && replacing) {
      replacing = false;
      status.textContent = '保持できるのは1件です。前のコピーを破棄して30分間保持します。';
      apply.textContent = '前のコピーと入れ替える';
      return;
    }
    apply.disabled = true;
    status.textContent = '保存中…';
    function error(message: string) {
      status.textContent = message;
      apply.disabled = cancel.disabled = false;
    }
    try {
      const blob = await save();
      signal.throwIfAborted();
      if (!blob.size || blob.size > limit) return error('1バイト〜64 MiBのファイルを保存できます');
      cancel.disabled = true;
      if (remote) {
        const response = await fetch(new URL(endpoint, document.baseURI), {
          method: 'POST', credentials: 'omit', cache: 'no-store', signal,
          body: new Blob([name, '\n', blob], {type: 'text/plain'}),
        });
        if (!response.ok) return error('保持できません。ログインと元の画面を確認してください');
        window.parent.postMessage('mbg-preview-close', '*');
      } else {
        failedEdit = () => error('元の添付欄を確認してください');
        window.parent.postMessage({type: 'mbg-preview-edited', data: blob}, '*');
      }
    } catch {
      error('この内容を保存できません');
    }
  });
  bar.append(cancel, apply, status);
  document.body.prepend(bar);
  document.body.classList.add('editing');
  const observer = new ResizeObserver(() => {
    document.body.style.setProperty('--bar', bar.offsetHeight + 'px');
  });
  observer.observe(bar);
  signal.addEventListener('abort', () => observer.disconnect(), {once: true});
}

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
  if (msg === 'mbg-edit-failed') return failedEdit?.();
  if (msg === 'mbg-request-discard' && discard) {
    // Repeated Back or opening another file must not silently discard edits.
    discard.textContent = '編集を破棄';
    return notify('mbg-preview-close');
  }
  if (msg?.type === 'mbg-preview-zoom') {
    if (Number.isFinite(msg.factor) && msg.factor > 0) preview.zoom?.(Math.max(.75, Math.min(1.33, msg.factor)));
    return;
  }
  if (received) return;
  if (msg?.type === 'mbg-preview-title' && typeof msg.name === 'string') {
    name = msg.name.trim();
    replacing = msg.replacing === true;
    endpoint = typeof msg.endpoint === 'string' && /^edited-[\w-]{43}$/.test(msg.endpoint) ? msg.endpoint : '';
    document.title = name.slice(0, 250) || 'ファイルプレビュー';
    if ((msg.destination === 'local' || (msg.destination === 'remote' && endpoint)) &&
        name.length <= 250 && !/[\x00-\x1f\x7f/\\:\u202a-\u202e\u2066-\u2069]/.test(name) &&
        /^.+\.(?:docx|xlsx|pptx|pdf|jpe?g|png|webp|txt|csv|tsv|md|log|json|xml|ya?ml|mp[34]|m4[av]|wav|ogg|opus|webm)$/i.test(name)) {
      preview.destination = msg.destination;
    }
    return;
  }
  if (msg?.type === 'mbg-preview-office') {
    received = true;
    const {format, data} = msg;
    if (!(data instanceof ArrayBuffer) || !data.byteLength || data.byteLength > 32 * 1024 * 1024 ||
        !['docx', 'xlsx', 'pptx'].includes(format)) return fail();
    void import('./office.js').then(module => module.show(data, format)).catch(fail);
  } else if (msg?.type === 'mbg-preview-media') {
    received = true;
    if (!preview.destination || !(msg.file instanceof File) || !msg.file.size || msg.file.size > limit) return fail();
    void import('./media.js').then(module => module.show(msg.file)).catch(fail);
  } else if (msg?.type === 'mbg-preview-text') {
    received = true;
    const {text, note = ''} = msg;
    if (typeof text !== 'string' || text.length > 4000000 ||
        typeof note !== 'string' || note.length > 4000000) return fail();
    void import('./text.js').then(module => module.show(text, note, msg.bom === true)).catch(fail);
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
    if (length > limit) delete preview.destination;
    if (!length || length > 512 * 1024 * 1024) return fail();
    const page = msg.initialPage;
    const initial = Number.isInteger(page) && page >= 1 && page <= MAX_PAGES ? page : undefined;
    void import('./embedpdf.js').then(module => module.show(data, initial)).catch(fail);
  }
}, {signal});
notify('mbg-preview-ready');
