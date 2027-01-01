import { readSmartphoneMessageRow } from './smartphone_message_rows.js';

export const messageIdentity = ['keijitype', 'genrecd', 'seqNo'];
const allowed = new Set(['_flowExecutionKey', '_eventId', ...messageIdentity]);

export function messageTarget(raw: string, endpoint: string, event: 'displayMidoku' | 'confirm') {
  let url: URL;
  try { url = new URL(raw, endpoint); } catch { return null; }
  const params = url.searchParams;
  const id = messageIdentity.map(k => params.get(k));
  if (url.href.split('?')[0] !== endpoint || url.hash ||
      [...params.keys()].some(k => !allowed.has(k) || params.getAll(k).length !== 1) ||
      params.get('_eventId') !== event ||
      id.some(value => !value || !/^\d{1,24}$/.test(value))) return null;
  return { url, id: id.join('/') };
}

// Only inspect list labels in the detached response. Retain the original
// controls for detecting skipped rows, including hidden duplicates.
export function messageListText(doc: Document) {
  const skip = 'script,style,noscript,template,[hidden],[aria-hidden="true"],.hidden,.d-none,.invisible';
  let body = doc.body;
  if (body.querySelector(skip)) {
    body = body.cloneNode(true) as HTMLElement;
    for (const el of Array.from(body.querySelectorAll(skip))) el.remove();
  }
  return (body.textContent || '').replace(/\s+/g, ' ').trim();
}

// The read and unread totals may both be present on the same page.
const unreadCounts = /未読(?:一覧|(?:の連絡通知)?[がは])\s*[（(:：]?\s*(?:全\s*)?\d+\s*件/g;
export function unreadMessageTotal(body: string): number | undefined {
  const counts = (body.replace(/返信\s*未読/g, '返信').match(unreadCounts) || [])
    .map(label => Number(label.match(/\d+/)![0]));
  // Conflicting totals must never match, even when the first one is zero.
  return counts.some(n => n !== counts[0]) ? NaN : counts[0];
}

export function emptyReadList(body: string) {
  const rest = body.replace(unreadCounts, '').replace(/未読\s*[：:]?\s*\d+\s*件/g, '');
  return /(?:^|\D)0\s*件/.test(rest) && !/[1-9]\d*\s*件/.test(rest);
}

export function matchesUnreadTotal(total: number | undefined, count: number) {
  return total === undefined ? count > 0 : count === total;
}

export function messageControls(doc: Document) {
  return new Set(Array.from(doc.querySelectorAll(
    '[href*="seqNo="],[onclick*="seqNo="],table.bgnone div.button'
  )));
}

export function messageDay(value: string) {
  const match = /^(\d{4})\/(\d{1,2})\/(\d{1,2})(?!\d)/.exec(value);
  if (!match) return '';
  const [, year, month, day] = match.map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.getUTCMonth() === month - 1 && date.getUTCDate() === day ? [year, month, day].join('/') : '';
}

export function mobileMessage(button: Element, base: string) {
  // One malformed location.href must not discard the rest of the page.
  try { return readSmartphoneMessageRow(button, base); } catch { return null; }
}

export function messageTable(doc: Document, header: '表題' | '未読') {
  const text = (el: Element) => (el.textContent || '').replace(/\s+/g, ' ').trim();
  const headers = Array.from(doc.querySelectorAll('th')).filter(th => text(th) === header);
  // A genuinely empty list can omit its table. An ambiguous or changed
  // table must never be mistaken for that empty state.
  if (!headers.length) return null;
  const table = headers[0].closest('table');
  const row = headers[0].closest('tr');
  if (headers.length !== 1 || !table || !row) throw Error();
  const labels = Array.from(row.cells, text);
  const subjects = labels.filter(label => label === '表題' || (header === '未読' && label === '件名'));
  if (subjects.length !== 1 || ['掲載日時', 'ジャンル'].some(name =>
      labels.filter(label => label === name).length !== 1)) throw Error();
  return { table, labels, subjectIndex: labels.indexOf(subjects[0]) };
}
