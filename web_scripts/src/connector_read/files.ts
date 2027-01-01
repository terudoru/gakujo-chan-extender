import { fieldText, portal, visible } from '../report_instructions/fields.js';
import { directFrameDocuments } from '../shared/direct_frame_documents.js';
import { messageIdentity as identity } from '../shared/message_list.js';

const endpoint = portal + '/campusweb/campussquare.do';
const keys = new Set(['_flowExecutionKey', '_eventId', ...identity, 'index']);
const maxBytes = 5 * 1024 * 1024;
type Link = { handle: string; name: string; format: string };
type Target = { href: string; id: string };
type Targets = { add(handle: string, target: Target): boolean; take(handle: string): Target | undefined; clear(): void };
declare global {
  interface Window { __mbgConnectorFiles?: Targets }
}

// No file bytes or URLs in local/session storage. Keep the short-lived portal
// URL on its original page. The app only receives the handle and display name.
function targets() {
  if (window.__mbgConnectorFiles) return window.__mbgConnectorFiles;
  const links = new Map<string, Target>();
  const clear = () => {
    links.clear();
    window.clearTimeout(expiry);
    window.removeEventListener('pagehide', clear);
    delete window.__mbgConnectorFiles;
  };
  const expiry = window.setTimeout(clear, 10 * 60 * 1000);
  window.addEventListener('pagehide', clear, { once: true });
  return window.__mbgConnectorFiles = {
    add(handle: string, target: Target) {
      if (links.size >= 400 || links.has(handle)) return false;
      links.set(handle, target);
      return true;
    },
    take(handle: string) {
      const href = links.get(handle);
      links.delete(handle);
      if (!links.size) clear();
      return href;
    },
    clear,
  };
}

function valid(url: URL, id: string) {
  const p = url.searchParams;
  return url.href.split('?')[0] === endpoint && !url.hash &&
    p.get('_eventId') === 'download' &&
    [...p.keys()].every(k => keys.has(k) && p.getAll(k).length === 1) &&
    identity.every(k => /^\d{1,24}$/.test(p.get(k) || '')) &&
    identity.map(k => p.get(k)).join('/') === id &&
    /^[\w-]{1,256}$/.test(p.get('_flowExecutionKey') || '') &&
    /^\d{1,8}$/.test(p.get('index') || '');
}

export function noticeFiles(field: Element | undefined, body: Element, id: string, attempt?: string) {
  const files: Link[] = [];
  const indexed = new Map<string, { el: Element; url: URL } | null>();
  let unindexed = 0;
  // Layouts without a file field only support counting. A visible attachment
  // for another notice contradicts the selected identity.
  for (const el of Array.from((field || body.ownerDocument).querySelectorAll('a[href*="_eventId=download"]'))) {
    if (body.contains(el) || !visible(el) || el.closest('.hidden,.d-none,.invisible')) continue;
    let url: URL;
    try { url = new URL(el.getAttribute('href')!, endpoint); } catch { continue; }
    const p = url.searchParams;
    if (url.href.split('?')[0] !== endpoint || p.get('_eventId') !== 'download') continue;
    if (identity.every(k => p.has(k)) && identity.map(k => p.get(k)).join('/') !== id) return null;
    const index = p.get('index');
    if (!index || !/^\d{1,8}$/.test(index)) { unindexed++; continue; }
    // Repeated indexes cannot identify which displayed name belongs to the file.
    indexed.set(index, indexed.has(index) ? null : { el, url });
  }
  const attachmentCount = indexed.size + unindexed;
  if (!attempt || !field || field.contains(body) || body.contains(field) || field.closest('form')) {
    return { attachmentCount, files };
  }
  for (const candidate of indexed.values()) {
    if (files.length >= 20) break;
    if (!candidate) continue;
    const { el, url } = candidate;
    if (el.closest('form,[onclick]') || !valid(url, id)) continue;
    const name = fieldText(el).replace(/\s+/g, ' ').trim();
    const match = /^(.+\.(pdf|docx|xlsx|pptx|txt|csv|md))(?:\s*[（(][\d.,\s]+[kmgt]?b[）)])?$/i.exec(name);
    if (!match || name.length > 300 || /[\\/]|_flowExecutionKey|_eventId/i.test(name)) continue;
    const handle = attempt + '-' + files.length;
    if (!targets().add(handle, { href: url.href, id })) continue;
    files.push({ handle, name: match[1], format: match[2].toLowerCase() });
  }
  return { attachmentCount, files };
}

export async function getFile(handle: string, signal: AbortSignal, resume: () => Promise<void>) {
  const target = window.__mbgConnectorFiles?.take(handle);
  if (!target) return null;
  await resume();
  if (signal.aborted || location.origin !== portal || directFrameDocuments().some(d =>
      d.querySelector('form#enqueteAnsewerInputForm,#gakuComment,input[type=password]'))) return null;
  const { href, id } = target;
  if (!valid(new URL(href), id)) return null;
  const response = await fetch(href, { method: 'GET', mode: 'same-origin', credentials: 'same-origin',
    cache: 'no-store', redirect: 'error', signal });
  if (response.status !== 200 || response.redirected || response.url !== href || !response.body ||
      /html|xml(?!formats)|json/i.test((response.headers.get('content-type') || '').split(';')[0])) return null;
  if (Number(response.headers.get('content-length')) > maxBytes) return { tooLarge: true };
  const reader = response.body.getReader();
  const bytes = new Uint8Array(maxBytes);
  let used = 0;
  try {
    while (!signal.aborted) {
      const { done, value } = await reader.read();
      if (done) break;
      if (used + value.length > maxBytes) return { tooLarge: true };
      bytes.set(value, used);
      used += value.length;
    }
  } finally {
    await reader.cancel();
  }
  if (signal.aborted || !used ||
      /<(?:!doctype\s+html|html|head|body|form|script|input)\b/i.test(
        new TextDecoder().decode(bytes.subarray(0, Math.min(2048, used))))) return null;
  // Transfer in bounded chunks through the existing WebView polling channel.
  const chunks: string[] = [];
  for (let i = 0; i < used; i += 98304) {
    let binary = '';
    const end = Math.min(used, i + 98304);
    for (let j = i; j < end; j += 8192) {
      binary += String.fromCharCode(...bytes.subarray(j, Math.min(end, j + 8192)));
    }
    chunks.push(btoa(binary));
  }
  return { chunks };
}
