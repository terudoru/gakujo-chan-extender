import { assignmentCode } from '../shared/assignment_rows.js';

export const portal = 'https://gakujo.iess.niigata-u.ac.jp';
const excluded = 'input,textarea,select,button,form[hidden],script,style,template,noscript,iframe,object,' +
  '[hidden],[aria-hidden="true"],[contenteditable],.answer,.response,.comment,.grade,.feedback,#mbg-report-draft-status';

function hiddenStyle(el: Element) {
  const style = el.ownerDocument.defaultView?.getComputedStyle?.(el) ?? (el as HTMLElement).style;
  return style && (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0');
}

export function visible(el: Element) {
  for (let parent: Element | null = el; parent; parent = parent.parentElement) {
    if (parent.matches(excluded) || hiddenStyle(parent)) return false;
  }
  return true;
}

export function isReportDocument(doc: Document) {
  if (!doc.URL?.startsWith(portal + '/campusweb/') || doc.querySelector('#enqListForm')) return false;
  const frame = doc.defaultView?.frameElement;
  return !frame || (!frame.matches('[hidden],[aria-hidden="true"]') &&
    frame.ownerDocument.defaultView?.getComputedStyle(frame).display !== 'none' &&
    (!frame.parentElement || visible(frame.parentElement)));
}

export function fieldText(el: Element) {
  if (!visible(el)) return '';
  let result = '';
  function read(node: Node) {
    if (node.nodeType === 3) result += node.textContent;
    if (node.nodeType !== 1) return;
    const child = node as Element;
    if (child !== el && !visible(child)) return;
    if (/^(BR|P|DIV|LI)$/.test(child.tagName) && result && !result.endsWith('\n')) result += '\n';
    for (const sub of Array.from(child.childNodes)) read(sub);
    if (/^(P|DIV|LI)$/.test(child.tagName)) result += '\n';
  }
  read(el);
  return result.trim();
}

export const contentLabel = /^(課題内容|課題の内容|課題文|課題の説明|出題内容|レポート課題|問題文|設問文)$/;

export function contentText(value: Element, heading = false) {
  if (value.querySelector('table,form,dl,textarea,select,[contenteditable],input:not([type="hidden"])')) return '';
  const text = fieldText(value);
  if (!text || text.length > 10000 || (!heading && /解答/.test(text)) ||
      /回答内容|提出済み|採点結果|教員コメント|学生コメント|_flowExecutionKey|https?:\/\//i.test(text)) return '';
  return text;
}

// A detached list has no computed CSS. Require a plain, explicitly labelled
// value in this row; unknown styling could hide text from the student.
export function inlineInstructions(row: Element) {
  if (!row || !visible(row) || row.querySelectorAll('span.h3').length > 1) return '';
  const values = new Set<Element>();
  function add(label: Element, value: Element | null) {
    if (!value || !visible(label) || !visible(value) ||
        !isInstructionLabel(label)) return;
    values.add(value);
  }
  const table = row.closest('table');
  if (row.matches('tr') && table) {
    const headers = (table as HTMLTableElement).rows[0]?.cells;
    const cells = (row as HTMLTableRowElement).cells;
    if (headers && cells && headers.length === cells.length &&
        !row.querySelector('[colspan],[rowspan]')) {
      for (let i = 0; i < cells.length; i++) add(headers[i], cells[i]);
    }
  }
  for (const label of Array.from(row.querySelectorAll('dt,h3,h4,th:first-child'))) {
    const value = label.nextElementSibling;
    if (label.matches('dt') && value?.matches('dd') ||
        label.matches('th') && value?.matches('td') ||
        label.matches('h3,h4') && value?.matches('p,div,section')) add(label, value);
  }
  if (values.size !== 1) return '';
  const [value] = Array.from(values);
  if (value.matches('[class],[style],[hidden],[aria-hidden]') ||
      value.querySelector('[class],[style],[hidden],[aria-hidden],input,button,a,script,template,object,iframe') ||
      value.closest('[hidden],[aria-hidden="true"],.hidden,.d-none,.invisible,[style*="display: none"]')) return '';
  return contentText(value, true);
}

function isInstructionLabel(label: Element) {
  const name = fieldText(label).replace(/[\s：:]/g, '');
  return name === '見出し' || contentLabel.test(name);
}

export function visibleReferenceButton(button: HTMLInputElement) {
  return !button.disabled && !button.closest('[hidden],[aria-hidden="true"],[aria-disabled="true"],.hidden,.d-none,.invisible') &&
    !hiddenStyle(button) && !!button.parentElement && visible(button.parentElement);
}

// A read-only InputForm can have a name without the editor's shared ID.
export function hasSubmissionForm(doc: Document) {
  return !!doc.querySelector('form#enqueteAnsewerInputForm,#gakuComment,' +
    'form[name="InputForm"] input[type="hidden"][name="questionSort"]');
}

export function hasResponseControls(doc: Document) {
  return !!doc.querySelector('#gakuComment,textarea,select,button,[contenteditable],' +
    'input:not([type="hidden"]):not([type="button"][value="戻る"])');
}

export const periodLabel = /^(提出期間|実施期間|受付期間)$/;

// Locate the separate metadata table without reading any student fields.
type ReportView = 'displayed' | 'reference' | 'pending';
export function submissionFields(doc: Document, view: ReportView = 'displayed') {
  const heading = doc.getElementById('main-portlet-title');
  if (!heading || heading.closest('form') || !/レポート\s*提出$/.test(fieldText(heading))) return null;
  const submission = doc.querySelector('form#enqueteAnsewerInputForm');
  const reference = view === 'reference' || !submission?.querySelector('textarea#gakuComment');
  if (view === 'pending' && (reference || doc.querySelectorAll('form#enqueteAnsewerInputForm').length !== 1)) return null;
  if (reference) {
    const inputs = doc.querySelectorAll('form[name="InputForm"]');
    if (inputs.length !== 1 || (submission && inputs[0] !== submission) ||
        !inputs[0].querySelector('input[type="hidden"][name="questionSort"]') ||
        doc.querySelectorAll('form[name="commandForm"]').length !== 1 ||
        hasResponseControls(doc)) return null;
  }
  const labels = Array.from(doc.querySelectorAll('table tr > th:first-child'))
    .filter(th => !th.closest('form') && fieldText(th) === '見出し');
  if (labels.length !== 1) return null;
  const table = labels[0].closest('table')!;
  const fields = new Map<string, Element>();
  for (const th of Array.from(table.querySelectorAll('tr > th:first-child'))) {
    if (th.closest('form') || th.closest('table') !== table) continue;
    const name = fieldText(th);
    const label = periodLabel.test(name.replace(/[\s：:]/g, '')) ? '提出期間' : name;
    if (!['科目名', 'タイトル', '見出し', '提出期間'].includes(label)) continue;
    const td = th.nextElementSibling;
    if (fields.has(label) || !td?.matches('td') || td.nextElementSibling || !visible(td) ||
        td.querySelector('input,textarea,select,form,button,[contenteditable],table,iframe,object')) return null;
    fields.set(label, td);
  }
  if (!fields.has('科目名') || !fields.has('タイトル') || !fields.has('見出し')) return null;
  const value = fields.get('見出し')!;
  if ((reference || view === 'pending') && (value.matches('[class],[style]') || value.querySelector(':not(br)'))) return null;
  return { course: fields.get('科目名')!, title: fields.get('タイトル')!, heading: value, period: fields.get('提出期間') };
}

export function submissionHeading(doc: Document, view: ReportView = 'displayed') {
  const fields = submissionFields(doc, view);
  if (!fields) return null;
  const code = fieldText(fields.course).split(/\s/, 1)[0];
  const title = fieldText(fields.title).replace(/\s+/g, ' ');
  const period = fields.period && fieldText(fields.period).replace(/\s+/g, ' ');
  if (fields.period && !period) return null;
  // Teacher instructions can themselves contain the word 解答.
  const content = contentText(fields.heading, true);
  return assignmentCode.test(code) && title && content
    ? { kind: 'レポート', code, title, content, source: 'heading', period } : null;
}
