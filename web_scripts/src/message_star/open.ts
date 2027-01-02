import { messageTarget } from '../shared/message_list.js';
import { messageListFlowKey, nextMessageListPage } from '../shared/message_list_paging.js';
import { messageOnclickUrl } from '../shared/smartphone_message_rows.js';

declare const __mbgConfig: { message: { keijitype: string; genrecd: string; seqNo: string; title?: string; [key: string]: string | undefined } };

const batchSize = 500;
const maxPages = 20;
type Identity = [string | null, string | null, string | null];

// Sequence numbers need not be consecutive or sorted by publication time.
// Use their average spacing for one probe only, never to rule out a page.
function predictedPage(rows: Identity[], target: typeof __mbgConfig.message) {
  const size = rows.length;
  if (size < 2 || size > batchSize || !Number.isSafeInteger(Number(target.seqNo))) return 0;
  const first = Number(rows[0][2]);
  const span = Number(rows[size - 1][2]) - first;
  if (!span) return 0;
  for (let i = 0; i < size; i++) {
    const [type, genre, seq] = rows[i];
    if (type !== target.keijitype || genre !== target.genrecd || !seq ||
        !/^\d+$/.test(seq) || !Number.isSafeInteger(Number(seq)) ||
        (i && Math.sign(Number(seq) - Number(rows[i - 1][2])) !== Math.sign(span))) return 0;
  }
  const rank = Math.round((Number(target.seqNo) - first) / span * (size - 1));
  return rank >= size && rank < maxPages * batchSize ? Math.floor(rank / size) + 1 : 0;
}

// Only follow a paging action actually offered by this list. Some layouts use
// one-based page numbers, others use a zero-based row offset.
function advertisedPage(doc: Document, base: string, page: number, size: number) {
  const key = messageListFlowKey(doc, base);
  if (!key) return null;
  const endpoint = base + 'campussquare.do';
  const controls = doc.querySelectorAll<HTMLInputElement>(
    '[href*="_displayOffset="],[onclick*="_displayOffset="],[href*="_pageCount="],[onclick*="_pageCount="]');
  for (const control of Array.from(controls)) {
    if (control.disabled || control.getAttribute('aria-disabled') === 'true') continue;
    const raw = messageOnclickUrl(control) || control.getAttribute('href');
    if (!raw) continue;
    let url: URL;
    try { url = new URL(raw, endpoint); } catch { continue; }
    const p = url.searchParams;
    const numbered = p.has('_eventId_paging');
    const allowed = ['_flowExecutionKey', '_displayCount', ...(numbered
      ? ['_eventId_paging', '_pageCount'] : ['_eventId', '_displayOffset'])];
    if (url.href.split('?')[0] !== endpoint || url.hash ||
        [...p.keys()].some(k => !allowed.includes(k) || p.getAll(k).length !== 1) ||
        (p.has('_flowExecutionKey') && p.get('_flowExecutionKey') !== key) ||
        (p.has('_displayCount') && p.get('_displayCount') !== String(size))) continue;
    if (numbered) {
      if (p.get('_pageCount') !== String(page) || !p.has('_displayCount') ||
          !p.has('_flowExecutionKey') || p.get('_eventId_paging')!.length > 64) continue;
    } else {
      if (p.get('_displayOffset') !== String((page - 1) * size) ||
          (p.has('_eventId') && p.get('_eventId') !== 'paging')) continue;
      p.set('_eventId', 'paging');
      p.set('_flowExecutionKey', key);
    }
    return url.href;
  }
  return null;
}

// Only explicit student actions run this script. The final GET is left to
// WebView navigation because opening a detail marks that message as read.
function messageStarOpen() {

  var message = __mbgConfig.message;
  var base = location.origin + '/campusweb/';
  function result(status: string, url?: string) { return JSON.stringify({status: status, url: url}); }
  function get(url: string) {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', url, false);
    xhr.send(null);
    if (xhr.status < 200 || xhr.status >= 400) throw new Error('http');
    var doc = new DOMParser().parseFromString(xhr.responseText, 'text/html');
    var body = String(doc.body && (doc.body.innerText || doc.body.textContent) || '');
    if (/実行権限エラー|SYSTEM ERROR/.test(String(doc.title)) ||
        /^\s*(実行権限エラー|SYSTEM ERROR)/.test(body)) throw new Error('system');
    if (String(doc.title || '').indexOf('連絡通知') < 0 && body.indexOf('連絡通知') < 0) throw new Error('missing');
    return doc;
  }
  function url(flowKey: string, event: string) {
    if (!flowKey) throw new Error('key');
    return base + 'campussquare.do?_flowExecutionKey=' + encodeURIComponent(flowKey) +
      '&_eventId=' + event;
  }
  function findMessage(doc: Document, unread = false) {
    var links = Array.from(doc.querySelectorAll('a[href*="seqNo="]')).concat(
      Array.from(doc.querySelectorAll('[onclick*="seqNo="]')));
    var identities: Identity[] = [];
    for (var i = 0; i < links.length; i += 1) {
      var href = links[i].getAttribute('href') || messageOnclickUrl(links[i]);
      if (!href) continue;
      var action = unread ? messageTarget(href, base + 'campussquare.do', 'displayMidoku') : null;
      if (unread && !action?.url.searchParams.get('_flowExecutionKey')) continue;
      var params: URLSearchParams;
      try { params = (action?.url || new URL(href, base)).searchParams; } catch { continue; }
      identities.push([params.get('keijitype'), params.get('genrecd'), params.get('seqNo')]);
      if (params.get('seqNo') === message.seqNo &&
          params.get('keijitype') === message.keijitype &&
          params.get('genrecd') === message.genrecd) return {found: links[i], identities, unreadUrl: action?.url.href};
    }
    return {found: undefined, identities};
  }
  function open(found: Element, targetUrl: string) {
    if (found.getAttribute('onclick') && found.querySelector) found = found.querySelector('p') || found;
    message.title = String((found as HTMLElement).innerText || found.textContent || '')
      .replace(/\s+/g, ' ').trim().replace(/\s*\[新着\]\s*$/, '');
    try {
      window.top!.sessionStorage.setItem('__MBG_MESSAGE_STARS_OPEN_MESSAGE', JSON.stringify(message));
    } catch (e) {}
    return result('ok', targetUrl);
  }
  try {
    if (location.origin !== 'https://gakujo.iess.niigata-u.ac.jp') return result('missing');
    for (var name of ['keijitype', 'genrecd', 'seqNo']) {
      if (!/^[0-9]+$/.test(message[name]!)) return result('error');
    }
    var genre = '&keijitype=' + encodeURIComponent(message.keijitype) +
                '&genrecd=' + encodeURIComponent(message.genrecd);
    const confirm = (doc: Document, found: Element) => open(found,
      url(messageListFlowKey(doc, base), 'confirm') + genre + '&seqNo=' + encodeURIComponent(message.seqNo));
    var doc = get(base + 'campussquare.do?_flowId=KJW0001100-flow');
    var unread = findMessage(doc, true);
    if (unread.found && unread.unreadUrl) return open(unread.found, unread.unreadUrl);

    doc = get(url(messageListFlowKey(doc, base), 'dispKeijiListGenre') + genre);
    let match = findMessage(doc);
    if (match.found) return confirm(doc, match.found);

    const size = match.identities.length;
    const prediction = predictedPage(match.identities, message);
    const probe = prediction && advertisedPage(doc, base, prediction, size);
    if (probe) {
      doc = get(probe);
      match = findMessage(doc);
      if (match.found) return confirm(doc, match.found);
    }
    // A miss may have skipped the target. Rewind with the latest flow key.
    if (probe || size !== batchSize) {
      doc = get(url(messageListFlowKey(doc, base), 'paging') +
        '&_displayCount=' + batchSize + (probe ? '&_displayOffset=0' : ''));
      match = findMessage(doc);
    }
    const seenPages = new Set<string>();
    for (let page = 1; page <= maxPages; page++) {
      if (match.found) return confirm(doc, match.found);
      var next = nextMessageListPage(doc, base);
      if (next === '') return result('gone');
      if (next === null) next = advertisedPage(doc, base, page + 1, match.identities.length);
      if (!next) return result('error');
      var signature = JSON.stringify(match.identities);
      if (seenPages.has(signature) || page === maxPages) return result('error');
      seenPages.add(signature);
      doc = get(next);
      match = findMessage(doc);
    }
    return result('error');
  } catch (e) { return result((e as Error).message === 'missing' ? 'missing' : 'error'); }
}
__mbgEntryResult = messageStarOpen();
