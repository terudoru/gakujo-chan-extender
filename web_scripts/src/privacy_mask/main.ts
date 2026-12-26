import { collectPageDocuments, watchPage } from '../shared/page_watch.js';

// Covers personal details on screen only. The page text stays as it is, so
// scripts that read the page and the forms it submits are unaffected.
declare const __mbgConfig: { enabled: boolean; words: string[] };

interface MaskHighlight { add(range: Range): unknown }
type MaskWindow = Window & {
  CSS?: { highlights?: Map<string, MaskHighlight> };
  Highlight?: new () => MaskHighlight;
};

declare global {
  interface Window { __MBG_PRIVACY_MASK_DISPOSE?: () => void }
}

const NAME = 'mbg-privacy';
const ATTRIBUTE = 'data-mbg-privacy';
const STYLE_ID = 'mbg-privacy-style';
const OWN_KEY = '__mbgPrivacyOwn';
const COVER = '#8a9099';
const LABEL = '(?:(?:学生|本人|保護者|保証人|漢字|カナ|英字|ローマ字)?(?:氏名|姓名|名前)(?:[（(]?(?:漢字|カナ|フリガナ|英字|ローマ字)[）)]?)?|フリガナ|ふりがな|(?:学籍|在籍|学生証?)番号|ログインID|ユーザー?ID|生年月日|(?:現|本人|帰省先|保護者)?住所|郵便番号|(?:携帯|自宅)?電話(?:番号)?|携帯番号|(?:E-?mail|メール)(?:アドレス)?)';
const labelOnly = new RegExp('^' + LABEL + '[:：]?$', 'i');
const labelled = new RegExp(LABEL + '\\s*[:：]\\s*([^\\s、,，。|｜]+(?:[ \\u3000][^\\s\\d、,，。|｜:：]{1,10}(?![^\\s]*[:：]))?)', 'gi');
const patterns = [
  /[\w.+-]+@[\w-]+(?:\.[\w-]+)+/g,
  /\b[A-Za-z]?\d{2}[A-Za-z]\d{3,4}[A-Za-z]\b/g,
  /\b0\d{1,4}[-(]\d{1,4}[-)]\d{3,4}\b/g,
];
const greeting = /^\s*(?!皆|みな|学生の|保護者|各位)[^\s\d、。]{1,12}(?:[ \u3000][^\s\d、。]{1,12})?\s*(?:さん|様)\s*$/;

function compact(text: string) {
  return text.replace(/[\s\u3000]+/g, '');
}

function wordPattern(words: string[]) {
  const parts = words.map(compact).filter(word => word.length >= 2)
    .sort((a, b) => b.length - a.length)
    .map(word => Array.from(word).map(ch => ch.replace(/[\\^$.*+?()[\]{}|/-]/g, '\\$&')).join('[\\s\\u3000]*'));
  return parts.length ? new RegExp(parts.join('|'), 'gi') : null;
}

function eachMatch(pattern: RegExp, text: string, visit: (start: number, end: number) => void) {
  pattern.lastIndex = 0;
  let match: RegExpExecArray | null;
  while ((match = pattern.exec(text))) {
    if (!match[0]) { pattern.lastIndex += 1; continue; }
    const value = match[1] === undefined ? match[0] : match[1];
    const end = match.index + match[0].length;
    visit(end - value.length, end);
  }
}

// The cells next to, or below, a label such as 氏名.
function labelledCells(doc: Document): Element[] {
  const found: Element[] = [];
  const add = (cell: Element | null | undefined) => {
    if (cell && !labelOnly.test(compact(cell.textContent || ''))) found.push(cell);
  };
  doc.querySelectorAll('th,td,dt,label').forEach(cell => {
    const text = cell.textContent || '';
    if (text.length > 60 || !labelOnly.test(compact(text))) return;
    if (cell.localName === 'label') {
      const control = (cell as HTMLLabelElement).control;
      if (control) add(control);
      return;
    }
    const next = cell.nextElementSibling;
    if (cell.localName === 'dt') return add(next);
    const row = cell.parentElement as HTMLTableRowElement;
    const heading = !next || next.localName === 'th' && Array.from(row.children).every(item => item.localName === 'th') ||
      labelOnly.test(compact(next.textContent || ''));
    if (!heading) return add(next);
    const column = (cell as HTMLTableCellElement).cellIndex;
    const table = row.closest('table');
    if (!table) return;
    Array.from(table.rows).forEach(other => {
      if (other.rowIndex > row.rowIndex) add(other.cells[column]);
    });
  });
  return found;
}

// The PC portal names the user beside its logout control.
function userArea(doc: Document): Element[] {
  const logout = doc.getElementById('logout');
  let area = logout && logout.parentElement;
  while (area && area !== doc.body) {
    const rest = compact(area.textContent || '').replace(compact(logout!.textContent || ''), '');
    if (rest.length > 60) return [];
    if (rest) {
      return Array.from(area.children).filter(child => !child.contains(logout) && !!(child.textContent || '').trim());
    }
    area = area.parentElement;
  }
  return [];
}

// Names from a table that also has a student number belong to the user, so
// remember them until the web view closes and cover them on other pages.
function ownWords(cells: Element[], values: string[]): string[] {
  let own: string[] = [];
  try {
    own = JSON.parse(sessionStorage.getItem(OWN_KEY) || '[]');
    const personal = cells.some(cell => {
      const table = cell.closest('table');
      return !!table && /(?:学籍|在籍|学生証?)番号/.test(table.textContent || '') && table.rows.length < 40;
    });
    if (personal) {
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
  } catch (_) {}
}

function maskDocument(doc: Document, words: RegExp | null, cells: Element[]) {
  const view = doc.defaultView as MaskWindow | null;
  if (!view || !doc.body) return;
  if (!doc.getElementById(STYLE_ID)) {
    const style = doc.createElement('style');
    style.id = STYLE_ID;
    // Older web views drop an unknown selector's whole rule, so keep them apart.
    style.textContent =
      '[' + ATTRIBUTE + '],[' + ATTRIBUTE + '] *{color:transparent!important;-webkit-text-fill-color:transparent!important;background:' + COVER + '!important;text-shadow:none!important}' +
      'img[' + ATTRIBUTE + ']{filter:brightness(0) opacity(.5)!important}' +
      '::highlight(' + NAME + '){color:transparent;-webkit-text-fill-color:transparent;background-color:' + COVER + ';text-shadow:none}';
    (doc.head || doc.documentElement).appendChild(style);
  }

  const covered = new Set<Element>();
  const ranges: Range[] = [];
  const registry = view.CSS && view.CSS.highlights;
  const Highlight = view.Highlight;
  const matchers = words ? [words, labelled].concat(patterns) : [labelled as RegExp].concat(patterns);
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

  const walker = doc.createTreeWalker(doc.body, 4 /* text */);
  let node: Text | null;
  while ((node = walker.nextNode() as Text | null)) {
    const text = node.data;
    const parent = node.parentElement;
    if (!text.trim() || !parent || /^(?:script|style|noscript|textarea|option)$/.test(parent.localName)) continue;
    if (greeting.test(text) || cells.some(cell => cell.contains(node))) {
      cover(node, 0, text.length);
      continue;
    }
    matchers.forEach(pattern => eachMatch(pattern, text, (start, end) => cover(node!, start, end)));
  }

  doc.querySelectorAll<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>('input,textarea,select').forEach(control => {
    if (/^(?:hidden|password|checkbox|radio|file|image)$/.test(control.type)) return;
    const value = control.localName === 'select'
      ? (control as HTMLSelectElement).selectedOptions[0]?.text || ''
      : control.value;
    let hit = !!value.trim() && cells.some(cell => cell.contains(control));
    matchers.forEach(pattern => eachMatch(pattern, value, () => { hit = true; }));
    if (hit) covered.add(control);
  });
  cells.forEach(cell => cell.querySelectorAll('img').forEach(image => covered.add(image)));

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
  if (!__mbgConfig.enabled) return;

  const run = () => {
    const pages: { doc: Document; cells: Element[] }[] = [];
    const words = __mbgConfig.words.slice();
    collectPageDocuments(window).forEach(doc => {
      try {
        const cells = labelledCells(doc);
        // A name in a table also covers the same name in the page header.
        const values = cells.map(cell => compact(cell.textContent || ''))
          .filter(value => value.length >= 3 && value.length <= 30 && !/^\d{1,4}$/.test(value));
        words.push(...values, ...ownWords(cells, values));
        pages.push({ doc, cells: cells.concat(userArea(doc)) });
      } catch (_) {}
    });
    const pattern = wordPattern(Array.from(new Set(words)));
    pages.forEach(page => {
      try { maskDocument(page.doc, pattern, page.cells); } catch (_) {}
    });
  };
  run();
  const stop = watchPage(window, run, { fallbackMs: 2000, legacyIntervalMs: 1000 });
  window.__MBG_PRIVACY_MASK_DISPOSE = () => {
    stop();
    collectPageDocuments(window).forEach(clearDocument);
  };
}

install();
