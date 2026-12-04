import type {} from 'node:vm';
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { parseHTML } = require('../../web_scripts/node_modules/linkedom');
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
const messages: string[] = [];
const frameListeners = new Map<Document, (event: object) => void>();

function page(path: string, html: string) {
  const { document } = parseHTML(html) as { document: Document };
  const location = new URL(origin + path);
  Object.defineProperties(document, {
    location: { value: location },
    addEventListener: { value(type: string, listener: (event: object) => void, capture: boolean) {
      assert.equal(type, 'click');
      assert.equal(capture, true);
      assert.equal(frameListeners.has(document), false);
      frameListeners.set(document, listener);
    }},
    removeEventListener: { value(type: string, listener: (event: object) => void, capture: boolean) {
      assert.equal(type, 'click');
      assert.equal(capture, true);
      assert.equal(frameListeners.get(document), listener);
      frameListeners.delete(document);
    }},
  });
  return { document, location, frames: [] as object[] };
}

const portal = page('/campusweb/campusportal.do?tabId=sch', '<button id="other">その他</button>');
const frame = page('/campusweb/frame', `
  <button value="integration"><span id="google">Googleスケジュール連携</span></button>
  <form><h2>Googleカレンダー連携</h2><input id="export" type="submit" value="エクスポート"></form>
  <a id="help" href="/help/googleCalendar">Google カレンダー ヘルプ</a>
  <form id="scheduleExportForm">
    <button id="execute">エクスポート実行</button>
    <button id="back" onclick="submitBack(scheduleExportForm)">戻る</button>
    <button id="clear" onclick="resetDates(scheduleExportForm)">クリア</button>
    <button id="dates" onclick="setDates(scheduleExportForm)">対象期間</button>
  </form>
`);
let refresh: () => void;
let pageHide: (event: { persisted: boolean }) => void;
const root = {
  ...portal,
  frames: [{ ...page('/campusweb/container', ''), frames: [frame] }] as object[],
  get top() { return this; },
  setInterval(callback: () => void) { refresh = callback; return 1; },
  clearInterval() {},
  addEventListener(type: string, callback: typeof pageHide) {
    assert.equal(type, 'pagehide');
    pageHide = callback;
  },
  MbgCalendarSettings: { postMessage(message: string) { messages.push(message); } },
};
const script = process.argv[2];
vm.runInNewContext(script, { window: root, URL });
vm.runInNewContext(script, { window: root, URL });

function click(doc: Document, id: string, isTrusted: boolean, intercepted: boolean) {
  let prevented = false;
  let stopped = false;
  const previous = messages.length;
  frameListeners.get(doc)!({
    isTrusted,
    cancelable: true,
    target: doc.getElementById(id),
    preventDefault() { prevented = true; },
    stopImmediatePropagation() { stopped = true; },
  });
  assert.equal(prevented, intercepted, id);
  assert.equal(stopped, intercepted);
  assert.deepEqual(messages.slice(previous), intercepted ? ['open'] : []);
}

click(frame.document, 'google', true, true);
click(frame.document, 'export', true, true);
click(frame.document, 'execute', true, true);
if (process.argv[3] === 'help') click(frame.document, 'help', true, false);
if (process.argv[3] === 'export-form') {
  for (const id of ['back', 'clear', 'dates']) click(frame.document, id, true, false);
}
click(frame.document, 'google', false, false);
click(frame.document, 'export', false, false);
click(frame.document, 'execute', false, false);
click(portal.document, 'other', true, false);
root.location.search = '?tabId=home';
click(frame.document, 'google', true, false);
click(frame.document, 'export', true, false);

const replacement = page('/campusweb/frame?tabId=sch', '<a id="google" href="#">Googleカレンダー連携</a>');
root.frames = [replacement];
refresh!();
assert.equal(frameListeners.has(frame.document), false);
click(replacement.document, 'google', true, true);
pageHide!({ persisted: false });
assert.equal(frameListeners.size, 0);
