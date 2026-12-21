import {linuxAction} from './linux_action.js';

// esbuild injects these bindings into the isolated bundle only. Never modify
// the host page's globals or give the sandbox clipboard / popup permissions.
export function httpLink(value: string): string | null {
  const authority = /^https?:\/\/([^/?#]+)/i.exec(value);
  if (!authority || authority[1].includes('@') || value.length > 8192 ||
      /[\x00-\x20\x7f\\]/.test(value)) return null;
  try {
    return new URL(value).hostname ? value : null;
  } catch {
    return null;
  }
}

async function post(action: 'clipboard' | 'open-link', text: string) {
  const abort = new AbortController();
  const timer = setTimeout(() => abort.abort(), 10000);
  try {
    if (location.protocol === 'mbg-preview:') {
      await linuxAction(action, '', text, abort.signal);
      return;
    }
    const response = await fetch(new URL(action, document.baseURI), {
      method: 'POST', credentials: 'omit', cache: 'no-store', signal: abort.signal,
      headers: {'Content-Type': 'text/plain; charset=utf-8'}, body: text,
    });
    if (!response.ok) throw new Error('Preview action failed');
  } catch (error) {
    const status = document.querySelector('[role=status]');
    if (status) {
      status.textContent = action === 'clipboard' ? 'コピーできません' : 'ブラウザーでリンクを開けません';
      setTimeout(() => { status.textContent = ''; }, 4000);
    }
    throw error;
  } finally {
    clearTimeout(timer);
  }
}

export function openLink(url: string) {
  if (httpLink(url)) void post('open-link', url).catch(() => {});
}

export function copy(text: string) {
  if (!text || text.length > 4000000) return Promise.reject(new RangeError('Clipboard limit'));
  return post('clipboard', text);
}

export {openLink as 'window.open', copy as 'navigator.clipboard.writeText'};
