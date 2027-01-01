import {
  hasResponseControls, hasSubmissionForm, portal, submissionHeading, visibleReferenceButton,
} from '../report_instructions/fields.js';
import { directFrameDocuments } from '../shared/direct_frame_documents.js';
import { messageIdentity } from '../shared/message_list.js';
import { assignmentCode, readAssignmentRows } from '../shared/assignment_rows.js';
import { pendingReportAction } from '../shared/pending_report.js';
import { messageList, openNotice, sessionLost, type MessageConfig } from './messages.js';
import { getFile } from './files.js';

declare const __mbgConfig: MessageConfig & {
  attempt: string; code?: string; title?: string; period?: string; pendingReport?: string;
};
declare global {
  interface Window {
    __mbgConnectorRead?: { take(id: string): string | null; cancel(id?: string): void };
  }
}

const endpoint = portal + '/campusweb/campussquare.do';
const login = (doc: Document) => !!doc.querySelector('input[type=password],input[name=ninshoCode],input#ninshoCode');

// The portal can replace the content frame without a top-level pagehide.
// Check document identity without keeping a navigated frame alive.
function pageContext() {
  const original = directFrameDocuments();
  const documents = new WeakSet(original);
  const count = original.length;
  const href = location.href;
  return () => {
    const docs = directFrameDocuments();
    return location.origin === portal && location.href === href && docs.length === count &&
      docs.every(doc => documents.has(doc) && !login(doc));
  };
}

async function page(signal: AbortSignal, params: URLSearchParams, post = false) {
  const response = await fetch(post ? endpoint : endpoint + '?' + params, {
    method: post ? 'POST' : 'GET', body: post ? params : undefined,
    // CampusSquare redirects a flow to its display URL on the same endpoint.
    credentials: 'same-origin', mode: 'same-origin', redirect: 'follow', cache: 'no-store', signal,
  });
  if (response.status === 401 || response.status === 403 || response.url.split('?')[0] !== endpoint) throw sessionLost;
  if (!response.ok) throw Error();
  if (__mbgConfig.notice && params.has('seqNo')) {
    // A flow redirect can omit the identity, but cannot change it.
    const final = new URL(response.url).searchParams;
    for (const name of messageIdentity) {
      if (final.has(name) && (final.getAll(name).length !== 1 || final.get(name) !== params.get(name))) throw Error();
    }
  }
  const html = await response.text();
  if (html.length > 4 * 1024 * 1024) throw Error();
  // A document without a browsing context prevents fetching embedded media.
  const notices = __mbgConfig.notice || __mbgConfig.unreadMessages || __mbgConfig.readMessages;
  const detached = notices || (post && __mbgConfig.pendingReport !== undefined);
  const doc = detached ? document.implementation.createHTMLDocument('') :
    new DOMParser().parseFromString(html, 'text/html');
  if (detached) {
    doc.documentElement.innerHTML = html;
    // Detached pages have no computed CSS. Let fieldText skip nested
    // hidden labels, but keep their controls for duplicate-ID checks.
    for (const el of Array.from(doc.querySelectorAll('.hidden,.d-none,.invisible'))) {
      el.setAttribute('hidden', '');
    }
  }
  if (signal.aborted || login(doc)) throw sessionLost;
  // An ordinary subject or body may quote the expiry message.
  if (notices && !doc.querySelector('.keiji-title,.keiji-naiyo,ul.campussmart-list,[href*="seqNo="],[onclick*="seqNo="]') &&
      (/ページの有効期限(ぎれ|切れ)/.test(doc.title) ||
       /^\s*ページの有効期限が過ぎています/.test(doc.body.textContent || ''))) throw sessionLost;
  return doc;
}

// The automatic reader can only use 確認. A separate user selection pins an
// unsubmitted report to its original list ID. No page script or button runs.
async function readReference(signal: AbortSignal, waitForHost: () => Promise<void>, current: () => boolean) {
  const { code, title, period, pendingReport } = __mbgConfig;
  const pending = pendingReport !== undefined;
  // Neither the editor nor an already open confirmation may start a new flow.
  const reportOpen = () => directFrameDocuments().some(hasSubmissionForm);
  if (!current() || reportOpen() || !code || !title || !period || !assignmentCode.test(code)) return null;
  const doc = await page(signal, new URLSearchParams({ _flowId: 'ENW3411100-flow' }));
  const sources: Element[] = [];
  let skippedRow = false;
  const rows = readAssignmentRows(doc, sources, () => { skippedRow = true; });
  const matches = rows.filter(row => row.kind === 'レポート' && row.code === code && row.title === title);
  if (skippedRow || matches.length !== 1) return null;
  // A reused title or a deadline change invalidates the original preview.
  const windowText = matches[0].period.replace(/\s/g, '');
  if (!windowText || period.replace(/\s/g, '') !== windowText) return null;
  const source = sources[rows.indexOf(matches[0])];
  if (!source.matches('tr')) return null;
  let args: RegExpMatchArray | null;
  if (pending) {
    const action = pendingReportAction(matches[0], source);
    if (!action || action.id !== pendingReport) return null;
    args = action.args;
  } else {
    const buttons = source.querySelectorAll<HTMLInputElement>('input[type=button][value="確認"]');
    if (buttons.length !== 1 || !visibleReferenceButton(buttons[0])) return null;
    args = (buttons[0].getAttribute('onclick') || '').trim().match(
      /^return\s+callEnqInfoSearch\('refer',\s*'(\d{2})',\s*'(\d{1,12})',\s*'(\d{4})',\s*'(\d{1,8})',\s*'([A-Z0-9]+)'\);$/);
  }
  if (!args || args[5] !== code) return null;
  const forms = doc.querySelectorAll<HTMLFormElement>('form[name="EnqKeyForm"]');
  const form = forms[0];
  if (forms.length !== 1 || form.method !== 'post' || !form.getAttribute('action') ||
      new URL(form.getAttribute('action')!, endpoint).href !== endpoint) return null;
  const names = ['enqType', 'seqNo', 'jikanwariNendo', 'jikanwariShozokucd', 'jikanwaricd'];
  const fields = ['_flowExecutionKey', '_eventId', ...names];
  if (form.elements.length !== fields.length || fields.some(name =>
    form.querySelectorAll('input[type=hidden][name="' + name + '"]').length !== 1)) return null;
  const value = (name: string) => form.querySelector<HTMLInputElement>('input[name="' + name + '"]')!.value;
  const key = value('_flowExecutionKey');
  if (!/^[\w-]{1,256}$/.test(key) || fields.slice(1).some(name => value(name)) || reportOpen()) return null;
  const data = new URLSearchParams({ _flowExecutionKey: key, _eventId: pending ? 'answer' : 'refer' });
  for (const [i, name] of names.entries()) data.set(name, args[i + 1]);
  if (pending) {
    await waitForHost();
    if (!current() || reportOpen()) throw sessionLost;
  }
  const detail = await page(signal, data, true);
  if (!current() || reportOpen()) throw sessionLost;
  // The read-only page reuses the same form id as the submission page.
  if (pending) {
    if (detail.querySelectorAll('form#enqueteAnsewerInputForm textarea#gakuComment').length !== 1) return { stop: true };
  } else if (hasResponseControls(detail)) return { stop: true };
  const result = submissionHeading(detail, pending ? 'pending' : 'reference');
  if (result?.code !== code || result.title !== title) return null;
  if (result.period && result.period.replace(/\s/g, '') !== windowText) return null;
  return result;
}

function start() {
  if (location.origin !== portal || window !== window.top) return null;
  window.__mbgConnectorRead?.cancel();
  const { attempt } = __mbgConfig;
  const controller = new AbortController();
  const listing = __mbgConfig.readMessages || __mbgConfig.unreadMessages;
  // A missing body only affects one item. Losing the session must also stop
  // the host from starting a new flow for every remaining item in the batch.
  const stopBatch = listing || __mbgConfig.attachment ? 'null' : '{"stop":true}';
  const samePage = listing || __mbgConfig.notice || __mbgConfig.pendingReport !== undefined ? pageContext() : null;
  const current = () => !controller.signal.aborted && (!samePage || samePage());
  const noticePage = async (signal: AbortSignal, params: URLSearchParams) => {
    if (!current()) throw sessionLost;
    const doc = await page(signal, params);
    if (!current()) throw sessionLost;
    return doc;
  };
  let result = 'pending';
  let sent = 0;
  let chunks: string[] = [];
  let resume: (() => void) | undefined;
  const waitForHost = () => new Promise<void>(resolve => { resume = resolve; });
  const leave = () => cancel();
  const cancel = (id?: string) => {
    if (controller.signal.aborted || (id !== undefined && id !== attempt)) return;
    window.clearTimeout(timer);
    controller.abort();
    resume?.();
    window.removeEventListener('pagehide', leave);
    delete window.__mbgConnectorRead;
  };
  const timer = window.setTimeout(leave, listing ? 120000 :
    __mbgConfig.attachment || __mbgConfig.notice ? 45000 : 15000);
  window.addEventListener('pagehide', leave, { once: true });
  window.__mbgConnectorRead = {
    take(id) {
      if (id !== attempt) return null;
      if (!current()) { cancel(); return stopBatch; }
      resume?.();
      resume = undefined;
      if (chunks.length) return JSON.stringify({ chunk: chunks.shift() });
      // Keep a long list off the WebView bridge's single-message limit.
      if (listing && result.length - sent > 65536) {
        const start = sent;
        sent += 65536;
        if (/[\uD800-\uDBFF]/.test(result[sent - 1])) sent--;
        return JSON.stringify({ messageChunk: result.slice(start, sent) });
      }
      if (result !== 'pending') cancel(id);
      return sent ? JSON.stringify({ messageEnd: result.slice(sent) }) : result;
    }, cancel,
  };
  const operation = __mbgConfig.attachment
    ? getFile(__mbgConfig.attachment, controller.signal, waitForHost)
    : __mbgConfig.notice
    ? openNotice(__mbgConfig, noticePage, controller.signal, waitForHost)
    : listing
      ? messageList(__mbgConfig, noticePage, controller.signal, waitForHost)
      : readReference(controller.signal, waitForHost, current);
  void operation.then(value => {
    if (value && 'chunks' in value && value.chunks) {
      chunks = value.chunks;
      result = JSON.stringify({ complete: true });
    } else result = JSON.stringify(value);
  }, error => { result = error === sessionLost ? stopBatch : 'null'; });
  return result;
}
__mbgEntryResult = start();
