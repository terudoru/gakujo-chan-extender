import { collectPageDocuments, watchPage } from '../shared/page_watch.js';

// Covers personal details on screen only. The page text stays as it is, so
// scripts that read the page and the forms it submits are unaffected.
// With early set, this runs in every frame as its document is created and only
// masks when the session flag says so. That way a new page is covered before
// its first paint.
declare const __mbgConfig: { enabled: boolean; words: string[]; early?: boolean };

interface MaskHighlight { add(range: Range): unknown }
type MaskWindow = Window & {
  CSS?: { highlights?: Map<string, MaskHighlight> };
  Highlight?: new () => MaskHighlight;
};

declare global {
  interface Window {
    __MBG_PRIVACY_MASK_DISPOSE?: () => void;
    __MBG_PRIVACY_MASK_RUN?: () => void;
  }
}

const NAME = 'mbg-privacy';
const ATTRIBUTE = 'data-mbg-privacy';
const STYLE_ID = 'mbg-privacy-style';
const OWN_KEY = '__mbgPrivacyOwn';
const ON_KEY = '__mbgPrivacyOn';
const COVER = '#8a9099';
const WHO = '(?:学生|本人|保護者|保証人|緊急連絡先|帰省先|父|母)?';
const NAMES = '(?:' + WHO + '(?:漢字|カナ|英字|ローマ字)?(?:氏名|姓名|名前)(?:[(]?(?:漢字|カナ|かな|フリガナ|英字|英語|ローマ字)[)]?)?|フリガナ|ふりがな)';
const LABEL = '(?:' + NAMES + '|(?:学籍|在籍|学生証?)番号|ログインID|ユーザー?ID|生年月日|' + WHO + '(?:現?住所|郵便番号|(?:携帯|自宅)?電話(?:番号)?|携帯番号|(?:E-?mail|メール)(?:アドレス)?))';
// Values worth covering next to their label, but too common to look for in
// running text or on other pages.
const DETAIL = '(?:性別|続柄|国籍|都道府県|市区町村|町名(?:・?番地)?(?:など|等)?|番地|(?:アパート|建物|マンション)名?(?:など|等)?|住居区分)';
const nameLabel = new RegExp('^' + NAMES + ':?$', 'i');
const learnable = new RegExp('^' + LABEL + ':?$', 'i');
const labelOnly = new RegExp('^(?:' + LABEL + '|' + DETAIL + '):?$', 'i');
const PUBLIC = '(?:科目名?|授業科目名?|開講番号|(?:学生)?所属|学年|成績|評価|評点|単位数?|年度|学期|提出期限|日付|GPA)';
const publicLabel = new RegExp('^' + PUBLIC + ':?$', 'i');
const publicField = new RegExp('^' + PUBLIC, 'i');
const studentId = '[A-Za-z]?\\d{2}[A-Za-z]\\d{3,4}[A-Za-z]';
const leadingId = new RegExp('^(?:' + studentId + '|\\d{6,12})\\s+');
// Gakujo serves the portrait through its servlet, unlike the theme's icons.
const PHOTO = 'img[src*="campussquare.do"],img[alt*="写真"],img[title*="写真"]';
const FIELDS = 'input:not([type=hidden]):not([type=button]):not([type=submit]):not([type=reset]),select,textarea';
const titles = new WeakMap<Element, string>();
const patterns = [
  // Keep the next field visible even when several fields share a line.
  new RegExp(LABEL + '(?:\\s*:\\s*|\\s+)([^\\s、,。|:]+(?:[ \\t]+(?!' + LABEL + '|' + PUBLIC + '|\\d{4}[年/-])[^\\s、,。|:]+){0,5})', 'gi'),
  // A bare 様 also ends 仕様, 同様 or 学生様, so only take what looks like a name.
  /(?:^|[\s、,。!:]|ようこそ)((?![一-龠々\s]*(?:[仕同模多一異有各]様|(?:[皆客者員方社]|学生|入生|生徒)\s*(?:さん|様)))(?:[一-龠々]{1,6}(?:\s+[一-龠々ぁ-んァ-ヶー]{1,8})?|[ァ-ヶー・]{2,16}(?:\s+[ァ-ヶー・]{1,16})?|[A-Za-z]{2,16}(?:\s+[A-Za-z]{1,16})?))(?=\s*(?:さん|様))/g,
  /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/g,
  new RegExp('(?:^|[^A-Za-z0-9])(' + studentId + ')(?=$|[^A-Za-z0-9])', 'g'),
  /\b0(?:\d{1,4}[-(]\d{1,4}[-)]\d{3,4}|\d{9,10})\b/g,
];

function compact(text: string) {
  return text.normalize('NFKC').replace(/\s+/g, '');
}

function wordPattern(words: string[]) {
  const parts = words.map(compact).filter(word => word.length >= 2)
    .sort((a, b) => b.length - a.length)
    .map(word => Array.from(word).map(ch => ch.replace(/[\\^$.*+?()[\]{}|/-]/g, '\\$&')).join('[\\s\\u3000]*') +
      // A two-character name is easily the start of an ordinary word.
      (/^[一-龠々]{2}$/.test(word) ? '(?![一-龠々])' : ''));
  return parts.length ? new RegExp(parts.join('|'), 'gi') : null;
}

// Match a line of inline text as a unit, mapping offsets back to the original
// UTF-16 text. In particular, half-width ｶﾞ becomes a single ガ.
function matches(raw: string, matchers: RegExp[], visit?: (start: number, end: number) => void) {
  const contractions: number[] = [];
  const text = raw.replace(/[ｦ-ﾝ][ﾞﾟ]|[！-～｡-ﾟ　]/g, (part, index) => {
    const folded = part.normalize('NFKC');
    if (folded.length < part.length) contractions.push(index);
    return folded;
  });
  const original = (offset: number) => {
    for (const index of contractions) if (offset > index) offset++;
    return offset;
  };
  for (const pattern of matchers) {
    pattern.lastIndex = 0;
    if (!visit) {
      if (pattern.test(text)) return true;
      continue;
    }
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(text))) {
      const value = match[1] || match[0];
      const end = match.index + match[0].length;
      visit(original(end - value.length), original(end));
    }
  }
  return false;
}

// cellIndex counts DOM siblings, not the displayed columns under a heading.
function columnValues(heading: HTMLTableCellElement, add: (cell: Element) => void) {
  const table = heading.closest('table');
  if (!table) return;
  // A lone name column lists senders or teachers, often just an office. A
  // roster has another personal column beside it.
  if (nameLabel.test(compact(heading.textContent || '')) &&
    !Array.from(table.querySelectorAll('th,td')).some(cell => cell !== heading && cell.closest('table') === table &&
      labelOnly.test(compact(cell.textContent || '')))) return;
  const occupied: number[] = [];
  let start = -1;
  Array.from(table.rows).forEach((row, index) => {
    if (!row.sectionRowIndex) occupied.length = 0;
    let column = 0;
    for (const cell of Array.from(row.cells)) {
      while (occupied[column] > index) column++;
      const end = column + cell.colSpan;
      if (cell === heading) start = column;
      else if (start >= 0 && column >= start && end <= start + heading.colSpan &&
        cell.localName === 'td' && row.parentElement?.localName === 'tbody') add(cell);
      if (cell.rowSpan !== 1) {
        for (let i = column; i < end; i++) occupied[i] = cell.rowSpan ? index + cell.rowSpan : Infinity;
      }
      column = end;
    }
  });
}

function labelledCells(doc: Document, words: string[], own: string[]) {
  const found = new Set<Element>();
  const add = (cell: Element | null, label?: Element) => {
    if (!cell || cell.querySelector('table')) return;
    const value = compact(cell.textContent || '');
    if (labelOnly.test(value) || publicLabel.test(value)) return;
    // Leave the hints beside a form field readable.
    const fields = cell.querySelectorAll(FIELDS);
    if (fields.length) {
      fields.forEach(field => found.add(field));
      return;
    }
    found.add(cell);
    // A roster column isn't an identity source. Never learn other rows, a
    // select's concatenated options, or a birthday as a name on another page.
    const name = compact(label?.textContent || '');
    if (!label || !learnable.test(name) || name.startsWith('生年月日') || cell.matches('input,select,textarea') ||
      value.length < 2 || value.length > 30 || /^\d{1,4}$/.test(value)) return;
    words.push(value);
    const table = label.closest('table');
    if (table && table.rows.length < 40 && /(?:学籍|在籍|学生証?)番号/.test(compact(table.textContent || ''))) own.push(value);
  };
  doc.querySelectorAll('th,td,dt,label,div,span').forEach(cell => {
    let text = cell.textContent || '';
    // Real cells carry long runs of indentation, so measure without spaces.
    if (text.length > 2000) return;
    const control = cell.localName === 'label' ? (cell as HTMLLabelElement).control : null;
    if (control && cell.contains(control)) text = text.replace(control.textContent || '', '');
    if (!labelOnly.test(compact(text))) return;
    const next = cell.nextElementSibling;
    if (cell.localName === 'label') return add(control || next, cell);
    const field = cell.querySelector(FIELDS);
    if (field) return add(field);
    if (cell.querySelector('table')) return;
    if (!cell.matches('th,td')) {
      const second = next?.nextElementSibling;
      const given = compact(second?.textContent || '');
      if (next?.localName === 'span' && second?.localName === 'span' && /氏名|名前|姓名/.test(text) &&
        /^[一-龠々ぁ-んァ-ヶーA-Za-z]{1,12}$/.test(given) && !publicField.test(given) && !labelOnly.test(given)) {
        add(next);
        add(second);
        const name = compact(next.textContent || '') + given;
        if (name.length <= 30) words.push(name);
      } else add(next, cell);
      return;
    }
    const neighbour = next && compact(next.textContent || '');
    const row = cell.parentElement;
    if (!next || row?.parentElement?.localName === 'thead' || (next.localName === 'th' && !row?.querySelector(':scope > td')) ||
      (neighbour && (labelOnly.test(neighbour) || publicLabel.test(neighbour)))) {
      columnValues(cell as HTMLTableCellElement, add);
    } else {
      add(next, cell);
    }
  });
  doc.querySelectorAll('th,td,dt,label').forEach(cell => {
    if (/^(?:顔?写真|画像|プロフィール画像):?$/.test(compact(cell.textContent || ''))) {
      cell.nextElementSibling?.querySelectorAll('img').forEach(image => found.add(image));
    }
  });
  // Every value in the student record is personal, whatever its label.
  doc.querySelectorAll('td.gakuseki').forEach(cell => {
    if (!cell.querySelector('.gakuseki-head') && cell.closest('table')?.querySelector('.gakuseki-head')) add(cell);
  });
  return found;
}

// The phone header may contain just a profile link and no #logout.
function userArea(doc: Document, cells: Set<Element>, words: string[], own: string[]) {
  // The portal shows 氏名 さん here, then the last login time.
  const portal = compact(doc.querySelector('#portaluser span')?.textContent || '').replace(/(?:さん|様)$/, '');
  if (portal.length >= 2 && portal.length <= 30 && !/\d/.test(portal)) {
    words.push(portal);
    own.push(portal);
  }
  const nameText = (el: Element) => (el.textContent || '').trim().normalize('NFKC').replace(leadingId, '');
  const addName = (el: Element) => {
    const value = compact(nameText(el)).replace(/(?:さん|様)$/, '');
    if (value.length < 2 || value.length > 30 || publicField.test(value) || labelOnly.test(value)) return;
    cells.add(el);
    words.push(value);
  };
  doc.querySelectorAll('#userName,.userName,#user-name,.user-name,.username,.login-user,.student-name').forEach(addName);
  doc.querySelectorAll('header,#header,[role=banner]').forEach(header => {
    header.querySelectorAll('a,span,p,div').forEach(el => {
      if (/^[一-龠々ァ-ヶー]{1,8}\s+[一-龠々ぁ-んァ-ヶー]{1,8}$/.test(nameText(el))) addName(el);
    });
  });
  const logout = doc.getElementById('logout');
  let area = logout && logout.parentElement;
  while (area && area !== doc.body) {
    const rest = compact(area.textContent || '').replace(compact(logout!.textContent || ''), '');
    if (rest.length > 60) return;
    if (rest) {
      for (const child of Array.from(area.children)) {
        const value = compact(nameText(child));
        if (!child.contains(logout) && !child.matches('nav,ul,table,button') &&
          /^(?:[一-龠々ぁ-んァ-ヶーA-Za-z・]{2,24}|\d{6,12})$/.test(value)) addName(child);
      }
      return;
    }
    area = area.parentElement;
  }
}

// Names from a table that also has a student number belong to the user, so
// remember them until the web view closes and cover them on other pages.
function ownWords(values: string[]): string[] {
  let own: string[] = [];
  try {
    own = JSON.parse(sessionStorage.getItem(OWN_KEY) || '[]');
    if (values.length) {
      own = Array.from(new Set(own.concat(values))).slice(-20);
      sessionStorage.setItem(OWN_KEY, JSON.stringify(own));
    }
  } catch (_) {}
  return own;
}

function clearDocument(doc: Document) {
  try {
    (doc.defaultView as MaskWindow | null)?.CSS?.highlights?.delete(NAME);
    doc.getElementById(STYLE_ID)?.remove();
    doc.querySelectorAll('[' + ATTRIBUTE + ']').forEach(element => element.removeAttribute(ATTRIBUTE));
    doc.querySelectorAll('[title=""]').forEach(element => {
      const title = titles.get(element);
      if (title) element.setAttribute('title', title);
    });
  } catch (_) {}
}

function maskDocument(doc: Document, words: RegExp | null, cells: Set<Element>) {
  const view = doc.defaultView as MaskWindow | null;
  if (!view || !doc.body) return;
  if (!doc.getElementById(STYLE_ID)) {
    const style = doc.createElement('style');
    style.id = STYLE_ID;
    // Older web views drop an unknown selector's whole rule, so keep them apart.
    style.textContent =
      '[' + ATTRIBUTE + '],[' + ATTRIBUTE + '] *{color:transparent!important;-webkit-text-fill-color:transparent!important;background:' + COVER + '!important;text-shadow:none!important}' +
      '[' + ATTRIBUTE + ']::placeholder{color:transparent!important;-webkit-text-fill-color:transparent!important;text-shadow:none!important}' +
      'img[' + ATTRIBUTE + '],' + PHOTO + '{filter:brightness(0) opacity(.5)!important}' +
      '::highlight(' + NAME + '){color:transparent;-webkit-text-fill-color:transparent;background-color:' + COVER + ';text-shadow:none}';
    (doc.head || doc.documentElement).appendChild(style);
  }

  const covered = new Set<Element>();
  const ranges: Range[] = [];
  const registry = view.CSS && view.CSS.highlights;
  const Highlight = view.Highlight;
  const matchers = words ? [words, ...patterns] : patterns;
  const inCell = (element: Element | null) => {
    for (let el = element; el; el = el.parentElement) if (cells.has(el)) return true;
    return false;
  };
  const cover = (node: Text, start: number, end: number) => {
    if (registry && Highlight) {
      const range = doc.createRange();
      range.setStart(node, start);
      range.setEnd(node, end);
      ranges.push(range);
    } else if (node.parentElement) {
      covered.add(node.parentElement);
    }
  };

  // Join sibling spans and links, never the contents of adjacent table cells.
  const line: Text[] = [];
  const flush = () => {
    if (!line.length) return;
    const raw = line.map(node => node.data).join('');
    const hidden = new Uint8Array(raw.length);
    matches(raw, matchers, (start, end) => hidden.fill(1, start, end));
    let offset = 0;
    for (const node of line) {
      for (let i = 0; i < node.length;) {
        if (!hidden[offset + i]) { i++; continue; }
        const start = i++;
        while (i < node.length && hidden[offset + i]) i++;
        if (node.data.slice(start, i).trim()) cover(node, start, i);
      }
      offset += node.length;
    }
    line.length = 0;
  };
  let block: Element | null = null;
  const walker = doc.createTreeWalker(doc.body, 4 /* text */);
  let node: Text | null;
  while ((node = walker.nextNode() as Text | null)) {
    const text = node.data;
    const parent = node.parentElement;
    if (!parent || /^(?:script|style|noscript|textarea|option)$/.test(parent.localName)) continue;
    const container = parent.closest('td,th,div,p,li,dt,dd,header,section,button,label,body');
    if (container !== block) flush();
    block = container;
    if (inCell(parent)) {
      flush();
      if (text.trim()) cover(node, 0, text.length);
      continue;
    }
    line.push(node);
  }
  flush();

  doc.querySelectorAll<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>('input,textarea,select').forEach(control => {
    if (/^(?:hidden|password|checkbox|radio|file|image)$/.test(control.type)) return;
    const select = control as HTMLSelectElement;
    const values = control.localName === 'select'
      ? Array.from(select.multiple || select.size > 1 ? select.options : select.selectedOptions, option => option.label)
      : [control.value || control.getAttribute('placeholder') || ''];
    if (inCell(control) || labelOnly.test(compact(control.getAttribute('aria-label') || '')) ||
      labelOnly.test(compact(control.getAttribute('placeholder') || '')) ||
      values.some(value => matches(value, matchers))) covered.add(control);
  });
  // Native title tooltips can't be styled. Restore them on disposal unless
  // the page has since supplied a different title.
  doc.querySelectorAll('[title]').forEach(element => {
    const title = element.getAttribute('title');
    if (title && (inCell(element) || matches(title, matchers))) {
      titles.set(element, title);
      element.setAttribute('title', '');
    }
  });
  cells.forEach(cell => {
    // A link paints its underline across the spans inside it.
    if (!(registry && Highlight) && cell.localName === 'a') covered.add(cell);
    if (cell.localName === 'img') covered.add(cell);
    cell.querySelectorAll('img').forEach(image => covered.add(image));
  });

  doc.querySelectorAll('[' + ATTRIBUTE + ']').forEach(element => {
    if (!covered.has(element)) element.removeAttribute(ATTRIBUTE);
  });
  covered.forEach(element => {
    if (!element.hasAttribute(ATTRIBUTE)) element.setAttribute(ATTRIBUTE, '');
  });
  if (registry && Highlight) {
    const highlight = new Highlight();
    ranges.forEach(range => highlight.add(range));
    registry.set(NAME, highlight);
  }
}

function install() {
  if (window.__MBG_PRIVACY_MASK_DISPOSE) window.__MBG_PRIVACY_MASK_DISPOSE();
  delete window.__MBG_PRIVACY_MASK_DISPOSE;
  delete window.__MBG_PRIVACY_MASK_RUN;
  if (!__mbgConfig.enabled) return;

  // Cover new content before it is painted: the shared watcher waits a moment,
  // which would show the names while a page or a frame loads.
  const followed = new Map<Document, MutationObserver>();
  const follow = (doc: Document) => {
    if (followed.has(doc) || typeof MutationObserver !== 'function') return;
    const observer = new MutationObserver(run);
    observer.observe(doc, { childList: true, characterData: true, subtree: true });
    followed.set(doc, observer);
  };
  const run = () => {
    const pages: { doc: Document; cells: Set<Element> }[] = [];
    const words = __mbgConfig.words.slice();
    const own: string[] = [];
    const docs = collectPageDocuments(window);
    followed.forEach((observer, doc) => {
      if (docs.indexOf(doc) >= 0) return;
      observer.disconnect();
      followed.delete(doc);
    });
    docs.forEach(doc => {
      try {
        follow(doc);
        // Half-parsed text would be remembered as a wrong name.
        const learned = doc.readyState === 'loading' ? [] : own;
        const cells = labelledCells(doc, words, learned);
        userArea(doc, cells, words, learned);
        pages.push({ doc, cells });
      } catch (_) {}
    });
    const pattern = wordPattern(Array.from(new Set(words.concat(ownWords(own)))));
    pages.forEach(page => {
      try { maskDocument(page.doc, pattern, page.cells); } catch (_) {}
    });
    followed.forEach(observer => observer.takeRecords());
  };
  window.__MBG_PRIVACY_MASK_RUN = run;
  run();
  const stop = watchPage(window, run, { fallbackMs: 2000, legacyIntervalMs: 1000 });
  window.__MBG_PRIVACY_MASK_DISPOSE = () => {
    stop();
    followed.forEach(observer => observer.disconnect());
    followed.clear();
    collectPageDocuments(window).forEach(clearDocument);
  };
}

function start() {
  if (!__mbgConfig.early) {
    try {
      if (__mbgConfig.enabled) sessionStorage.setItem(ON_KEY, '1');
      else sessionStorage.removeItem(ON_KEY);
    } catch (_) {}
    install();
    return;
  }
  try {
    if (sessionStorage.getItem(ON_KEY) !== '1') return;
    if (window === window.top) install();
    else window.top!.__MBG_PRIVACY_MASK_RUN?.();
  } catch (_) {}
}

start();
