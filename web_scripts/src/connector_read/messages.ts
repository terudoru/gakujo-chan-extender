import { fieldText, portal, visible } from '../report_instructions/fields.js';
import { directFrameDocuments } from '../shared/direct_frame_documents.js';
import {
  emptyReadList, matchesUnreadTotal, messageControls, messageDay, messageIdentity,
  messageListText, messageTable, messageTarget, mobileMessage, unreadMessageTotal,
} from '../shared/message_list.js';
import { nextNoticePage } from './paging.js';
import { messageOnclickUrl } from '../shared/smartphone_message_rows.js';
import { noticeFiles } from './files.js';

type Source = 'displayJugyo' | 'displayOshirase' | 'unread';
export type Notice = { source: Source; id: string; title: string; postedAt: string };
export type MessageConfig = {
  attempt: string; listAttachments?: boolean; attachment?: string;
  readMessages?: boolean; unreadMessages?: boolean; messageDetails?: boolean;
  messageSender?: boolean; messageContent?: boolean; notice?: Notice; openUnread?: boolean;
};
type Row = Notice & { genre: string; sender?: string; course?: string; period?: string };
type Request = (signal: AbortSignal, params: URLSearchParams) => Promise<Document>;
type Entry = { row: Row; params: URLSearchParams; read: boolean };
export const sessionLost = Symbol();
const endpoint = portal + '/campusweb/campussquare.do';
const text = (el?: Element | null) => (el?.textContent || '').replace(/\s+/g, ' ').trim();
const shown = (el: Element) => visible(el) && !el.closest('.hidden,.d-none,.invisible');
const labelText = (el?: Element) => el && shown(el) ? fieldText(el).replace(/\s+/g, ' ').trim() : '';
const internal = /_flowExecutionKey|_eventId|jsessionid|gakujo\.iess\.niigata-u\.ac\.jp\/campusweb|\/campusweb\//i;
const normalize = (s: string) => s.replace(/\s*\[新着\]\s*$/, '').replace(/\s+/g, ' ').trim();
const editing = () => directFrameDocuments().some(doc =>
  doc.querySelector('form#enqueteAnsewerInputForm,#gakuComment'));

function entry(source: Source, raw: string, title: string, flag: string, postedAt: string,
               genre: string, course: string, period: string, sender: string): Entry | null {
  const target = messageTarget(raw, endpoint, source === 'unread' ? 'displayMidoku' : 'confirm');
  if (!target || !title || (flag !== '-' && flag !== '○')) return null;
  return { row: { source, id: target.id, title, postedAt: messageDay(postedAt) ? postedAt : '', genre, course, period, sender },
    read: flag === '-', params: target.url.searchParams };
}

async function list(source: Source, request: Request, signal: AbortSignal,
                    resume: () => Promise<void>, target?: string) {
  const root = await request(signal, new URLSearchParams({ _flowId: 'KJW0001100-flow' }));
  let doc = root;
  if (source !== 'unread') {
    const keys = new Set<string>();
    for (const link of Array.from(root.querySelectorAll('a[href], [onclick]'))) {
      const raw = link.getAttribute('href') || link.getAttribute('onclick')?.match(/['"]([^'"]+)['"]/)?.[1];
      if (!raw || !raw.includes('_eventId=' + source)) continue;
      const url = new URL(raw, endpoint);
      const key = url.searchParams.get('_flowExecutionKey');
      if (url.href.split('?')[0] === endpoint && url.searchParams.get('_eventId') === source &&
          key && !url.searchParams.has('seqNo')) keys.add(key);
    }
    if (keys.size !== 1) throw Error();
    doc = await request(signal, new URLSearchParams({ _eventId: source, _flowExecutionKey: [...keys][0] }));
  }
  const entries: Entry[] = [];
  const seen = new Set<string>();
  const ambiguous = new Set<string>();
  let total: number | undefined;
  let complete = true;
  let offset = 0;
  for (let page = 1; ; page++) {
    try {
      const part = parsePage(doc, source);
      if (page > 1 && !part.entries.length) { complete = false; break; }
      const before = seen.size;
      for (const entry of part.entries) {
        if (seen.has(entry.row.id)) complete = false;
        seen.add(entry.row.id);
        // A detail lookup only needs earlier IDs for paging progress.
        if (!target || entry.row.id === target) entries.push(entry);
      }
      for (const id of part.ambiguous) ambiguous.add(id);
      if (!part.complete) complete = false;
      if (part.total !== undefined) {
        if (total !== undefined && total !== part.total) complete = false;
        total = part.total;
      }
      // A detail must use the live key on the page that contains its row.
      if (target && (seen.has(target) || ambiguous.has(target))) break;
      const next = nextNoticePage(doc, page, offset);
      if (next === undefined) break;
      if (!next || seen.size === before) { complete = false; break; }
      offset = Number(next.get('_displayOffset') ?? offset);
      await resume();
      if (signal.aborted || (target && editing())) throw Error();
      doc = await request(signal, next);
    } catch (error) {
      // A broken next page can leave a partial list. A lost session must
      // discard it and stop before starting another tab.
      if (error === sessionLost || signal.aborted || !entries.length) throw error;
      complete = false;
      break;
    }
  }
  if (source === 'unread' && !matchesUnreadTotal(total, seen.size)) complete = false;
  if (!entries.length && !complete) throw Error();
  return { entries, complete, ambiguous };
}

function parsePage(doc: Document, source: Source) {
  let complete = true;
  const unread = source === 'unread';
  const body = messageListText(doc);
  const total = unread ? unreadMessageTotal(body) : undefined;
  const unparsed = messageControls(doc);
  const entries: Entry[] = [];
  function add(control: Element, item: Entry | null) {
    if (!item) { complete = false; return; }
    if (!item.row.postedAt) complete = false;
    unparsed.delete(control);
    entries.push(item);
  }
  const mobile = doc.querySelectorAll('div.button[onclick*="seqNo="]');
  const desktop = messageTable(doc, unread ? '表題' : '未読');
  if (unread && !desktop && mobile.length && body.includes('未読一覧')) {
    for (const button of Array.from(mobile)) {
      const heading = button.querySelector('p');
      const row = heading && shown(heading) ? mobileMessage(button, endpoint) : null;
      add(button, row ? entry(source, row.url, row.title, '○', row.postedAt, row.genre, '', row.period, row.sender) : null);
    }
  } else if (desktop) {
    const { table, labels, subjectIndex } = desktop;
    const status = labels.indexOf('未読');
    if (status !== labels.lastIndexOf('未読')) throw Error();
    for (const row of Array.from(table.rows)) {
      if (row.querySelector('th')) continue;
      const links = row.querySelectorAll('a[href*="seqNo="]');
      if (links.length !== 1 || row.cells.length !== labels.length || row.querySelector('tr') ||
          links[0].closest('td') !== row.cells[subjectIndex]) {
        if (text(row)) complete = false;
        continue;
      }
      const field = (label: string) => labelText(row.cells[labels.indexOf(label)]);
      // The unread tab normally omits the flag. If present it must agree
      // with displayMidoku, including when rechecking a later page.
      const flag = status < 0 && unread ? '○' : field('未読');
      if ((status >= 0 && flag !== text(row.cells[status])) || (unread && flag !== '○')) continue;
      add(links[0], entry(source, links[0].getAttribute('href')!, labelText(links[0]),
        flag, field('掲載日時'), field('ジャンル'),
        field('科目名'), field('連絡通知期間'), [field('所属'), field('氏名') || field('担当者')].filter(Boolean).join(' ／ ')));
    }
  } else if (!body.includes(unread ? '未読一覧' : '連絡通知') ||
      doc.querySelector('[href*="seqNo="],[onclick*="seqNo="]')) {
    throw Error();
  }
  // A skipped control for the same ID can contradict a parsed row's read
  // flag. Do not let that row become the sole match on a fresh detail read.
  const ambiguous = new Set<string>();
  for (const control of unparsed) {
    // A placeholder href="#" must not hide an ID in location.href.
    for (const raw of [control.getAttribute('href'), messageOnclickUrl(control)]) {
      if (!raw) continue;
      try {
        const params = new URL(raw, endpoint).searchParams;
        ambiguous.add(messageIdentity.map(k => params.get(k)).join('/'));
      } catch { /* malformed links still leave the list incomplete */ }
    }
  }
  if (!entries.length && (unread ? total !== 0 : !emptyReadList(body))) throw Error();
  return { entries, complete: complete && !unparsed.size, ambiguous, total };
}

export async function messageList(config: MessageConfig, request: Request, signal: AbortSignal,
                                  resume: () => Promise<void>) {
  const read = !!config.readMessages;
  const sources: Source[] = read ? ['displayJugyo', 'displayOshirase'] : ['unread'];
  const rows = new Map<string, Row>();
  const blocked = new Set<string>();
  let complete = true;
  for (const source of sources) {
    const page = await list(source, request, signal, resume);
    if (!page.complete) complete = false;
    for (const id of page.ambiguous) {
      rows.delete(id);
      blocked.add(id);
    }
    for (const item of page.entries) {
      const { row } = item;
      const old = rows.get(row.id);
      if (old?.source === source || (item.read === read && blocked.has(row.id))) complete = false;
      // Tabs may omit different columns. Never overwrite contradictory values.
      const conflict = old && (old.title !== row.title || old.postedAt !== row.postedAt ||
        (['genre', 'course', 'sender', 'period'] as const).some(k => old[k] && row[k] && old[k] !== row[k]));
      if (item.read !== read || conflict) {
        if (old) complete = false;
        rows.delete(row.id);
        blocked.add(row.id);
      } else if (!blocked.has(row.id)) rows.set(row.id, row);
    }
    if (!read && rows.size !== page.entries.length) complete = false;
  }
  const items = [...rows.values()];
  if (read) items.sort((a, b) => b.postedAt.localeCompare(a.postedAt));
  return { status: 'ok', complete,
    items: items.map(({ id, source, title, postedAt, genre, course, period, sender }) => ({
      title, postedAt, ...(read || config.messageDetails ? { genre } : {}),
      ...(config.messageDetails && { course, period }), ...(config.messageSender && { sender }),
      ...((config.messageContent || config.listAttachments) && { id, source }),
    })) };
}

// Extract visible text only from the notice field. Never use a page-wide
// fallback, include link targets, or request embedded content or files.
function bodyText(root: Element) {
  const parts: string[] = [];
  function walk(node: Node) {
    if (node.nodeType === 3) { parts.push(node.textContent || ''); return; }
    if (node.nodeType !== 1) return;
    const el = node as HTMLElement;
    if (el.matches('script,style,form,input,textarea,select,button,template,noscript,iframe,object,svg,' +
        '[contenteditable],[hidden],[aria-hidden=true],.hidden,.d-none,.invisible') ||
        el.style.display === 'none' || el.style.visibility === 'hidden' || el.style.opacity === '0') return;
    if (/^(BR|DIV|P|LI|TR)$/.test(el.tagName)) parts.push('\n');
    if (/^(TD|TH)$/.test(el.tagName) && el.previousElementSibling) parts.push(' ');
    for (const child of Array.from(el.childNodes)) walk(child);
    if (/^(DIV|P|LI|TR)$/.test(el.tagName)) parts.push('\n');
  }
  walk(root);
  const body = parts.join('').replace(/\r\n?/g, '\n').replace(/[\x00-\x09\x0b-\x1f\x7f]/g, ' ')
    .replace(/[ \u00a0]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
  return body.split('\n').map(line => internal.test(line) ? '［学情の内部リンクを省略］' : line).join('\n');
}

function detail(doc: Document, target: Notice, config: MessageConfig) {
  const fields = new Map<string, Element>();
  let attachmentHeaders = 0;
  const mobile = doc.querySelectorAll('#main-portlet-body ul.campussmart-list li.header');
  for (const th of Array.from(doc.querySelectorAll('table.keiji-normal th')).concat(Array.from(mobile))) {
    const name = text(th);
    // Ambiguous attachment fields disable downloads, not the message body.
    if (name === '添付ファイル' && ++attachmentHeaders > 1) {
      fields.delete(name);
      continue;
    }
    if (!['表題','内容','掲載日時','科目名','開講番号','連絡通知期間','連絡通知元','所属','氏名','添付ファイル'].includes(name)) continue;
    // The course and code share a header row, sometimes in a separate thead.
    let value = th.nextElementSibling;
    if (th.matches('th')) {
      const table = th.closest('table')!;
      const row = th.closest('tr')!;
      const next = table.rows[Array.from(table.rows).indexOf(row) + 1];
      if (!next || next.cells.length !== row.cells.length) continue;
      value = next.cells[Array.from(row.cells).indexOf(th as HTMLTableCellElement)];
      if (!value?.matches('td')) continue;
    } else if (!value?.matches('li:not(.header)')) continue;
    if (!shown(value)) continue;
    if (fields.has(name)) return null;
    fields.set(name, value);
  }
  const titles = doc.querySelectorAll('span.keiji-title');
  const bodies = doc.querySelectorAll('div.keiji-naiyo');
  const title = titles.length ? titles[0] : fields.get('表題');
  const body = bodies.length ? bodies[0] : fields.get('内容');
  if (!body || !title || titles.length > 1 || bodies.length > 1 || !normalize(target.title) ||
      !shown(body) || !shown(title)) return null;
  // A PC field can be nested in its labelled cell, but cannot supply text
  // for a different notice elsewhere on a smartphone page.
  if ((fields.has('表題') && !fields.get('表題')!.contains(title)) ||
      (fields.has('内容') && !fields.get('内容')!.contains(body))) return null;
  const field = (label: string) => labelText(fields.get(label));
  const postedAt = field('掲載日時');
  if (postedAt) {
    if (messageDay(postedAt) !== messageDay(target.postedAt)) return null;
    // A list may show only the day, or omit seconds shown in the detail.
    const time = /\s(\d{1,2}):(\d{2})(?::(\d{2}))?/;
    const a = time.exec(postedAt), b = time.exec(target.postedAt);
    if (a && b && (+a[1] !== +b[1] || a[2] !== b[2] || (a[3] && b[3] && a[3] !== b[3]))) return null;
  }
  // A notice can put a badge in its own span before the actual subject.
  // Still compare the entire subject, never a substring of the list title.
  if (normalize(text(title)) !== normalize(target.title)) {
    if (!titles.length || title.children.length !== 1 || !title.children[0].matches('span') ||
        Array.from(title.childNodes).find(n => n.nodeType === 1 || n.textContent?.trim()) !== title.children[0]) return null;
    const subject = Array.from(title.childNodes).filter(n => n.nodeType === 3).map(n => n.textContent).join('');
    if (normalize(subject) !== normalize(target.title)) return null;
  }
  const content = config.messageContent ? bodyText(body) : '';
  const includeText = content.length > 0 && content.length <= 10000;
  if (!includeText && !config.listAttachments) return null;
  const attachments = fields.get('添付ファイル');
  const listed = attachmentHeaders && !attachments ? { files: [] } :
    noticeFiles(attachments, body, target.id, config.listAttachments ? config.attempt : undefined);
  if (!listed) return null;
  const code = field('開講番号');
  return { ...(includeText && { content }),
    ...('attachmentCount' in listed && { attachmentCount: listed.attachmentCount }),
    ...(config.listAttachments && { files: listed.files }),
    ...(config.messageDetails && { course: field('科目名'), period: field('連絡通知期間'),
      ...(/^\d{3}[A-Z][A-Z0-9]{4,5}$/.test(code) && { courseCode: code }) }),
    ...(config.messageSender && { sender: field('連絡通知元') || [field('所属'), field('氏名')].filter(Boolean).join(' ／ ') }),
  };
}

export async function openNotice(config: MessageConfig, request: Request, signal: AbortSignal,
                                 resume: () => Promise<void>) {
  const target = config.notice!;
  const unread = target.source === 'unread';
  if ((!config.messageContent && !config.listAttachments) || !['displayJugyo', 'displayOshirase', 'unread'].includes(target.source) ||
      unread !== (config.openUnread === true) || editing()) return null;
  const fresh = await list(target.source, request, signal, resume, target.id);
  const matches = fresh.entries.filter(e => e.row.id === target.id);
  if (matches.length !== 1 || fresh.ambiguous.has(target.id)) return null;
  const { row, params, read } = matches[0];
  const key = params.get('_flowExecutionKey');
  if (read === unread || row.title !== target.title || !row.postedAt || row.postedAt !== target.postedAt ||
      !key || !/^[\w-]{1,256}$/.test(key)) return null;
  // Let the host recheck the account and page before making a detail request.
  await resume();
  if (signal.aborted || editing()) return null;
  const doc = await request(signal, params);
  return detail(doc, target, config);
}
