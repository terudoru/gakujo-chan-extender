import { isExportForm, isScheduleExportAction } from '../shared/calendar_export_form.js';
import {
  actionableFor, isGoogleScheduleExportControl,
  textOf, type CalendarNode,
} from '../shared/calendar_google_controls.js';
import { collectPageDocuments, watchPage } from '../shared/page_watch.js';

const gakujoOrigin = 'https://gakujo.iess.niigata-u.ac.jp';
const installed = Symbol.for('mbg.calendar-settings-entry');

type CalendarSettingsWindow = Window & {
  MbgCalendarSettings?: { postMessage(message: string): void };
  [installed]?: () => void;
};

function isScheduleTab(location: Location) {
  return new URL(location.href).searchParams.get('tabId') === 'sch';
}

function isOfficialClick(target: CalendarNode, doc: Document, win: Window) {
  const control = actionableFor(target);
  if (!control) return false;
  const form = control.closest('form');
  if (form !== null && isExportForm(form)) return isScheduleExportAction(control);
  const label = control.innerText?.trim() || control.textContent?.trim() || control.value ||
    control.getAttribute('aria-label') || control.alt || control.title || '';
  const exportControl = isGoogleScheduleExportControl(control) ||
    /^(エクスポート(?:実行)?|executeexport)$/i.test(
      (control.value || control.textContent || '').replace(/\s+/g, ''),
    );

  // The portal can render the schedule in a child document without tabId.
  const schedule = isScheduleTab(doc.location) || isScheduleTab(win.location) ||
    doc.querySelector('[onclick*="changeCalUnit" i], [onclick*="loadNextMonth" i], [onclick*="loadBeforeMonth" i]') !== null;
  if (!schedule) return false;
  if (/^google(?:スケジュール|カレンダー)連携$/i.test(label.replace(/\s+/g, ''))) return true;
  const group = control.closest<CalendarNode>('form,table,div');
  return exportControl && group !== null &&
    /google(?:スケジュール|カレンダー)連携/i.test(textOf(group).replace(/\s+/g, ''));
}

export function installCalendarSettingsEntry(win: CalendarSettingsWindow) {
  const channel = win.MbgCalendarSettings;
  if (win[installed] || win !== win.top || win.location.origin !== gakujoOrigin || !channel) return;
  const documents = new Map<Document, (event: MouseEvent) => void>();

  function update() {
    const current = collectPageDocuments(win).filter(doc => doc.location?.origin === gakujoOrigin);
    for (const [doc, click] of documents) {
      if (current.includes(doc)) continue;
      doc.removeEventListener('click', click, true);
      documents.delete(doc);
    }
    for (const doc of current) {
      if (documents.has(doc)) continue;
      const click = (event: MouseEvent) => {
        // Calendar import uses element.click() to drive the official export.
        if (!event.isTrusted || !event.cancelable) return;
        const target = event.target as CalendarNode | null;
        if (!target?.closest || !isOfficialClick(target, doc, win)) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        channel!.postMessage('open');
      };
      documents.set(doc, click);
      doc.addEventListener('click', click, true);
    }
  }

  const disposeWatch = watchPage(win, update, { fallbackMs: 3000, legacyIntervalMs: 3000 });
  const dispose = () => {
    disposeWatch();
    for (const [doc, click] of documents) doc.removeEventListener('click', click, true);
    documents.clear();
    delete win[installed];
  };
  win[installed] = dispose;
  win.addEventListener('pagehide', event => {
    if (!event.persisted) dispose();
  });
  update();
}

if (typeof window !== 'undefined') installCalendarSettingsEntry(window);
