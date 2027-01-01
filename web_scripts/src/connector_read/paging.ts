import { messageListFlowKey } from '../shared/message_list_paging.js';
import { messageOnclickUrl } from '../shared/smartphone_message_rows.js';
import { portal } from '../report_instructions/fields.js';

const base = portal + '/campusweb/';
const endpoint = base + 'campussquare.do';
const positive = (value: string | null) =>
  !!value && /^[1-9]\d*$/.test(value) && Number.isSafeInteger(Number(value));

// Only follow the list's own next control. In particular, do not rewrite a
// detail event into a paging event or evaluate the portal's JavaScript.
export function nextNoticePage(doc: Document, page: number, offset: number) {
  let next: URLSearchParams | undefined;
  let key: string | undefined;
  for (const control of Array.from(doc.querySelectorAll<HTMLInputElement>(
    'a,button,input[type="button"],input[type="submit"]'))) {
    if (control.disabled || control.getAttribute('aria-disabled') === 'true' ||
        (control.closest('tr') && control.matches('[href*="seqNo="],[onclick*="seqNo="]'))) continue;
    const label = control.textContent || control.value || '';
    if (control.getAttribute('rel') !== 'next' &&
        ![label, control.title, control.getAttribute('aria-label')].some(s =>
          s && /次へ|次のページ|次ページ|\bnext\b/i.test(s))) continue;
    let href = control.getAttribute('href');
    if (!href || /^(?:javascript:|#)/i.test(href)) href = messageOnclickUrl(control);
    if (!href) return null;
    const url = new URL(href, endpoint);
    const p = url.searchParams;
    key ??= messageListFlowKey(doc, base);
    if (url.href.split('?')[0] !== endpoint || url.hash || !/^[\w-]{1,256}$/.test(key) ||
        (p.has('_flowExecutionKey') && p.get('_flowExecutionKey') !== key)) return null;
    const numbered = p.has('_eventId_paging');
    const allowed = ['_flowExecutionKey', '_displayCount', ...(numbered
      ? ['_eventId_paging', '_pageCount'] : ['_eventId', '_displayOffset'])];
    if ([...p.keys()].some(k => !allowed.includes(k) || p.getAll(k).length !== 1) ||
        (p.has('_displayCount') && !positive(p.get('_displayCount')))) return null;
    if (numbered) {
      if (!p.has('_displayCount') || p.get('_pageCount') !== String(page + 1) ||
          !p.has('_flowExecutionKey') || p.get('_eventId_paging')!.length > 64) return null;
    } else {
      const start = p.get('_displayOffset');
      if (!positive(start) || Number(start) <= offset ||
          (p.has('_eventId') && p.get('_eventId') !== 'paging')) return null;
      p.set('_flowExecutionKey', key);
      p.set('_eventId', 'paging');
    }
    // Duplicate pagers must agree on every value, regardless of field order.
    // Keep the first control's parameters intact for CampusSquare.
    if (next) {
      for (const name of allowed) if (next.get(name) !== p.get(name)) return null;
    } else next = p;
  }
  // undefined = last page, null = an unusable or ambiguous next control.
  return next;
}
