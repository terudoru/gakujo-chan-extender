import '../src/pdf_preview_orientation/main.js';
import {canShareFile, shareFile as shareHttpFile} from '../src/shared/preview_share.js';
import {linuxAction} from './linux_action.js';

const linux = location.protocol === 'mbg-preview:';
function shareFile(base: string, name: string, data: Blob, signal: AbortSignal) {
  if (!canShareFile(name, data.size, linux)) return Promise.reject();
  return linux ? linuxAction('share-file', name, data, signal) : shareHttpFile(base, name, data, signal);
}

// Shared by the sandboxed iframe and the Apple popup (via popup_relay.js).
// Consume one file and load only its viewer. Never take a URL from a message.
export const MAX_PAGES = 2000;
const lifetime = new AbortController();
export const {signal} = lifetime;
export const preview: {zoom?: (factor: number) => void; destination?: 'local' | 'remote'} = {};
const limit = 64 * 1024 * 1024;
let discard: HTMLButtonElement | undefined;
let discardTimer: number | undefined;
let failedEdit: (() => void) | undefined;
let name = '';
let replacing = false;
let endpoint = '';
let original: File | undefined;
let originalType = '';
let sharing = false;
let shareEdit: (() => void) | undefined;

export function canShareOriginal() {
  return !!original && !discard;
}

export async function shareOriginal() {
  // A toolbar command (notably EmbedPDF's) may outlive read-only mode.
  if (discard) return shareEdit?.();
  if (!original || sharing) return;
  sharing = true;
  const notice = document.createElement('div');
  notice.setAttribute('role', 'status');
  notice.style.cssText = 'position:fixed;z-index:2147483647;bottom:20px;left:50%;transform:translateX(-50%);padding:8px 14px;border-radius:8px;background:#252525;color:white;pointer-events:none';
  notice.textContent = '共有の準備中…';
  document.body.append(notice);
  try {
    await shareFile(document.baseURI, name, original, signal);
    notice.remove();
  } catch {
    notice.textContent = '共有画面を開けませんでした';
    setTimeout(() => notice.remove(), 4000);
  } finally {
    sharing = false;
  }
}

export function notify(message: string | {type: 'mbg-preview-page'; page: number}) {
  if (message === 'mbg-preview-close' && discard) {
    // Escape, the PDF toolbar and native Back can all repeat. Only an
    // explicit click on the confirmation button may discard the edit.
    if (discard.disabled) return;
    discard.focus();
    discard.textContent = '破棄して閉じる';
    clearTimeout(discardTimer);
    discardTimer = window.setTimeout(() => {
      discardTimer = undefined;
      if (discard) discard.textContent = '編集を破棄';
    }, 4000);
    return;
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
  discard = button('編集を破棄', () => {
    if (discardTimer === undefined) return notify('mbg-preview-close');
    clearTimeout(discardTimer);
    lifetime.abort();
    window.parent.postMessage('mbg-preview-close', '*');
  });
  const cancel = discard;
  const apply = button(remote ? '再提出用に保持' : '添付欄に反映', () => void exportCopy(false));
  const share = button('共有', () => void exportCopy(true));
  share.title = '編集中の内容を共有';
  shareEdit = () => void exportCopy(true);
  async function exportCopy(forShare: boolean) {
    if (apply.disabled || signal.aborted) return;
    if (!forShare && remote && replacing) {
      replacing = false;
      status.textContent = '保持できるのは1件です。前のコピーを破棄して30分間保持します。';
      apply.textContent = '前のコピーと入れ替える';
      return;
    }
    apply.disabled = share.disabled = true;
    status.textContent = forShare ? '共有の準備中…' : '保存中…';
    function reset(message: string) {
      status.textContent = message;
      apply.disabled = share.disabled = cancel.disabled = false;
    }
    let prepared = false;
    try {
      const blob = await save();
      signal.throwIfAborted();
      if (!blob.size || blob.size > limit) return reset('1バイト〜64 MiBのファイルを保存できます');
      if (forShare) {
        prepared = true;
        await shareFile(document.baseURI, name, blob, signal);
        return reset(hint);
      }
      cancel.disabled = true;
      if (remote) {
        const response = linux ? await linuxAction(endpoint, name, blob, signal).then(
          () => ({ok: true}), () => ({ok: false}),
        ) : await fetch(new URL(endpoint, document.baseURI), {
          method: 'POST', credentials: 'omit', cache: 'no-store', signal,
          body: new Blob([name, '\n', blob], {type: 'text/plain'}),
        });
        if (!response.ok) return reset('保持できません。ログインと元の画面を確認してください');
        window.parent.postMessage('mbg-preview-close', '*');
      } else {
        failedEdit = () => reset('元の添付欄を確認してください');
        window.parent.postMessage({type: 'mbg-preview-edited', data: blob}, '*');
      }
    } catch {
      reset(prepared ? '共有画面を開けませんでした' : 'この内容を保存できません');
    }
  }
  bar.append(cancel, apply);
  if (canShareFile(name, 1)) bar.append(share);
  bar.append(status);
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
    return notify('mbg-preview-close');
  }
  if (msg?.type === 'mbg-preview-zoom') {
    if (Number.isFinite(msg.factor) && msg.factor > 0) preview.zoom?.(Math.max(.75, Math.min(1.33, msg.factor)));
    return;
  }
  if (received) return;
  if (msg?.type === 'mbg-preview-title' && typeof msg.name === 'string') {
    name = msg.name.trim();
    if (linux) (window as Window & {mbgActions?: MessagePort}).mbgActions = event.ports[0];
    originalType = msg.original instanceof File ? msg.original.type : '';
    original = msg.original instanceof File && canShareFile(name, msg.original.size, linux) ? msg.original : undefined;
    replacing = msg.replacing === true;
    endpoint = typeof msg.endpoint === 'string' && /^edited-[\w-]{43}$/.test(msg.endpoint) ? msg.endpoint : '';
    document.title = name.slice(0, 250) || 'ファイルプレビュー';
    if ((msg.destination === 'local' || (msg.destination === 'remote' && endpoint)) &&
        name.length <= 250 && !/[\x00-\x1f\x7f/\\:\u202a-\u202e\u2066-\u2069]/.test(name) &&
        /^.+\.(?:docx|xlsx|pptx|pdf|jpe?g|png|webp|txt|csv|tsv|md|markdown|log|json|xml|ya?ml|mp[34]|m4[av]|wav|ogg|opus|webm)$/i.test(name)) {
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
    void import('./media.js').then(module => module.show(msg.file, linux)).catch(fail);
  } else if (msg?.type === 'mbg-preview-text') {
    received = true;
    const {text, note = ''} = msg;
    if (typeof text !== 'string' || text.length > 4000000 ||
        typeof note !== 'string' || note.length > 4000000) return fail();
    void import('./text.js').then(module => module.show(text, note, msg.bom === true, originalType)).catch(fail);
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
