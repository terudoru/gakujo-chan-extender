import type {} from 'node:vm';
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { parseHTML, HTMLElement } = require('../../web_scripts/node_modules/linkedom');
const script = require('node:fs').readFileSync(0, 'utf8');
const owner = JSON.parse(script.slice(script.lastIndexOf('})(') + 3, script.trimEnd().length - 1)).attempt;
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
const portal = origin + '/campusweb/campusportal.do';
const root = origin + '/campusweb/campussquare.do?_flowId=RSW0001000-flow';
const pdf = origin + '/campusweb/reports/confirmation.pdf?v=1';
const heading = '<h1>履修登録・登録状況照会</h1>';
const link = (url: string, name = '履修科目確認表') => '<a href="' + url + '"><img alt="' + name + '"></a>';
const table = (body: string, titles = ['科目区分', '既修得単位数', '備考']) =>
  '<table><tr><th>' + titles.join('</th><th>') + '</th></tr>' + body + '</table>';
const row = (...cells: string[]) => '<tr><td>' + cells.join('</td><td>') + '</td></tr>';
const zero = table(row('教養', '０', 'PRIVATE'));
const expected = { rows: [{ category: '教養', earned: '0' }], complete: true };
const login = '<input type="password">';
const grade = '<h1>単位修得状況照会</h1>' +
  table(row('専門', '2', 'PRIVATE', '優'), ['科目区分', '修得単位数', '授業科目名', '評価']) +
  table(row('教養', '20', 'PRIVATE'), ['区分', '修得単位数', '開講番号']) +
  '<table>' + row('学生氏名', 'PRIVATE', '学籍番号', '23x1234y') + '</table>';

Object.defineProperties(HTMLElement.prototype, {
  rows: {get() { return [...this.querySelectorAll('tr')].filter(row => row.closest('table') === this); }},
  cells: {get() { return [...this.children].filter(el => el.matches('td,th')); }},
  colSpan: {get() { return Number(this.getAttribute('colspan') || 1); }},
  rowSpan: {get() { return Number(this.getAttribute('rowspan') || 1); }},
  getClientRects: {value() { return this.closest('[hidden]') ? [] : [{}]; }},
});
function documentAt(url: string, body: string) {
  const { document } = parseHTML('<html><body>' + body + '</body></html>');
  Object.defineProperty(document, 'URL', {value: url});
  document.defaultView.getComputedStyle = el => ({
    visibility: 'visible', display: el.style.display, opacity: '1',
  });
  document.implementation = { createHTMLDocument: () => parseHTML('<html></html>').document };
  return document;
}
type Page = string | {body?: string; url?: string; status?: number; type?: string; length?: number; redirected?: boolean};
class LegacyURL extends URL {
  constructor(input: string | URL, base?: string | URL) {
    super(input, base);
    Object.defineProperty(this.searchParams, 'size', {value: undefined});
  }
}
let webViewURL: typeof URL = URL;
function start(body: string, pages: Page[], url = portal, child?: any) {
  const requests: string[] = [];
  const posts: string[] = [];
  const window: any = new EventTarget();
  window.top = window;
  const document = documentAt(url, body);
  if (child) Object.defineProperty(document.querySelector('iframe'), 'contentDocument', {value: child});
  let aborted = false;
  const timers = new Map<number, () => void>();
  const result = vm.runInNewContext(script, {
    window, document, location: new webViewURL(url), URL: webViewURL, AbortController, TextDecoder, btoa,
    setTimeout(fn, ms) { timers.set(ms, fn); return ms; },
    clearTimeout(ms) { timers.delete(ms); },
    fetch(target, options) {
      const page = pages[requests.length];
      requests.push(target);
      if (options.method === 'POST') posts.push(String(options.body));
      assert.equal(options.mode, 'same-origin');
      assert.equal(options.credentials, 'same-origin');
      assert.equal(options.redirect, target === root || target === root + '&locale=ja' ? 'follow' : 'error');
      assert.equal(options.cache, 'no-store');
      if (options.method === 'POST') {
        assert.equal(target, root.split('?')[0]);
        assert.equal(options.headers['Content-Type'], 'application/x-www-form-urlencoded');
      } else {
        assert.equal(options.method, 'GET');
        assert.equal(options.body, undefined);
      }
      if (page === 'blocked') return new Promise((_, reject) =>
        options.signal.addEventListener('abort', () => { aborted = true; reject(new Error()); }));
      const item = typeof page === 'string' ? {body: page} : page;
      const response = new Response(item.body || '', {
        status: item.status || 200,
        headers: {'Content-Type': item.type || 'text/html; charset=utf-8', 'Content-Length': String(item.length || 0)},
      });
      return Object.defineProperties(response, {
        url: {value: item.url ?? target},
        redirected: {value: item.redirected ?? (item.url !== undefined && item.url !== target)},
      });
    },
  });
  return {result, requests, posts, document, window, aborted: () => aborted, timeout: () => timers.get(8000)!()};
}

const tick = () => new Promise(resolve => setImmediate(resolve));
async function read(body: string, pages: Page[] = [], expectedUrls = pages.length ? [root] : [],
                    url = portal, child?: any, expectedPosts: string[] = []) {
  const {window, requests, posts, result} = start(body, pages, url, child);
  let data = result;
  if (data === 'pending') {
    const bridge = window.__mbgConnectorBalances;
    await tick();
    assert.equal(bridge.take('stale'), null);
    bridge.cancel('stale');
    assert.deepEqual(requests, expectedUrls.slice(0, 1));
    data = bridge.take(owner);
    if (data === 'pending') {
      await tick();
      data = bridge.take(owner);
    }
  }
  assert.deepEqual(requests, expectedUrls);
  assert.deepEqual(posts, expectedPosts);
  assert.equal(window.__mbgConnectorBalances, undefined);
  assert.doesNotMatch(String(data), /PRIVATE|氏名|優|学籍|23x1234y|山田|campusweb|http|評価|_\w+Id/);
  return JSON.parse(data);
}

async function checkBalanceTables() {
  const split = (day: string, night: string, label = '既修得単位') =>
    table(row('専門', night, day), ['区分', label + '（夜間）', label + '(昼間)']);
  const blank = table(row('専門', '', ''));
  const empty = table('<tr><td colspan="3">０件</td></tr>');
  const partial = {...expected, complete: false};
  for (const unusable of [blank, split('', '-'), split('＊1', '不明'), split('', '').replace('専門', '山田')]) {
    assert.deepEqual(await read('', [zero + unusable]), partial);
    assert.deepEqual(await read('', [unusable + zero]), partial);
    assert.equal(await read('', [empty + unusable]), null);
  }
  for (const label of ['既修得単位数', '修得済み単位数', '修得済単位数', '修得単位数']) {
    const body = split('１.５', '０', label);
    const divided = {complete: true, rows: [
      {category: '専門（昼間）', earned: '1.5'}, {category: '専門（夜間）', earned: '0'},
    ]};
    assert.deepEqual(await read('', [body]), divided);
    assert.deepEqual(await read('', [zero + body]), {...divided, complete: false});
    assert.deepEqual(await read('', [body + zero]), {...divided, complete: false});
    assert.deepEqual(await read('', [zero + body.replace(label + '(昼間)', '修得単位数')]), partial);
  }
  for (const label of ['成績評語', '成績評価', '授業科目コード', '評価点', '科目名称']) {
    const individual = table(row('専門', '3', 'PRIVATE'), ['区分', '修得単位数', label]);
    assert.deepEqual(await read(grade + individual + zero), expected);
    assert.deepEqual(await read('', [individual + zero]), expected);
  }
  assert.equal(await read('', [split('1', '2').replace('専門', '専門（昼間）')]), null);
  assert.equal(await read('', [empty.replace('</table>', row('専門', '', '') + '</table>')]), null);
  assert.deepEqual(await read('', [zero.replace('</table>', row('専門', '', '') + '</table>')]), partial);
  const block = '<table><tr><th rowspan="2">区分</th><th colspan="2">履修単位</th>' +
    '<th colspan="2">既修得単位</th></tr>' + row('昼間', '夜間', '夜間', '昼間') +
    row('専門', '99', '90', '2', '0') + '</table>';
  assert.deepEqual(await read('', [block]), {complete: true, rows: [
    {category: '専門（昼間）', earned: '0'}, {category: '専門（夜間）', earned: '2'},
  ]});
  assert.equal(await read('', [block.replace('夜間</td><td>昼間', '夜間</td><td>夜間')]), null);
  const continuation = zero.slice(0, -8) + zero.slice(7).replace('教養', '専門');
  assert.deepEqual(await read('', [continuation]), {complete: true, rows: [
    ...expected.rows, {category: '専門', earned: '0'},
  ]});
  assert.deepEqual(await read('', [zero.slice(0, -8) + row('科目区分', '履修単位', '修得単位数') +
    row('専門', '99', '1') + '</table>']), partial);
}

async function main() {
  await checkBalanceTables();
  assert.deepEqual(await read(grade + zero + link(pdf)), expected);
  assert.deepEqual(await read('<iframe></iframe>', [], [], portal, documentAt(root, zero)), expected);
  assert.equal(await read('<iframe></iframe>', [{status: 403}], [root], portal,
    documentAt('https://example.org/campusweb/campussquare.do', heading + zero)), null);
  assert.equal(await read(heading + zero, [], [], origin + '/campusweb/attachment.html'), null);
  assert.equal(await read(heading + zero, [], [], 'https://example.org/campusweb/campusportal.do'), null);
  assert.equal(await read(heading + login + zero), null);
  const menu = '<a href="' + root + '&amp;locale=ja">履修登録・登録状況照会</a>';
  assert.deepEqual(await read(menu, [zero], [root + '&locale=ja']), expected);
  const servlet = root.split('?')[0];
  const execution = servlet + ';jsessionid=fixture?_flowExecutionKey=e12s3';
  const redirected = (url: string, body = heading + zero) => read('', [{url, body}]);
  assert.deepEqual(await redirected(execution), expected);
  const mark = '<div class="tblDivNml"><a onclick="CallDetail(1)">科目</a></div>';
  assert.deepEqual(await redirected(root + '&_flowExecutionKey=e12s3&locale=ja_JP', mark + zero), expected);
  for (const url of [
    '', servlet, servlet + '?locale=ja', execution.replace(origin, 'https://example.org'),
    execution.replace('https://', 'https://user@'), execution.replace('campussquare', 'campusportal'),
    execution.replace('campussquare.do', 'campussquare.do/attachment'), execution + '#fragment',
    root.replace('RSW0001000', 'SIW0001300'), execution + '&_flowId=student-profile-flow',
    root + '&_flowId=RSW0001000-flow', execution + '&_flowExecutionKey=e12s4',
    execution.replace('e12s3', 'invalid'), root + '&_flowExecutionKey=',
    execution + '&locale=private', execution + '&locale=ja&locale=en', execution + '&extra=1',
    execution + '&_eventId=search', execution + '&_eventId=delete', execution + '&_eventId_submit=1',
  ]) assert.equal(await redirected(url, heading + zero + link(pdf)), null);
  for (const body of [zero, login + heading + zero, grade + zero, grade + heading + zero,
    mark.replace('CallDetail', 'OtherCallDetail') + zero, mark.replace('<div ', '<div hidden ') + zero,
    '<form id="taniReferListForm"></form>' + heading + zero,
    '<h1>履修科目確認表</h1>' + zero, '<nav>' + heading + '</nav>' + zero,
    '<h1 hidden>履修登録・登録状況照会</h1>' + zero]) {
    assert.equal(await redirected(execution, body), null);
    assert.equal(await redirected(root + '&_flowExecutionKey=e12s3', body), null);
  }
  assert.equal(await read('', [{body: zero, redirected: true}]), null);
  const unsafe = [root + '&_eventId=delete', root.replace('RSW0001000', 'SIW0001300'),
    origin + '/campusweb/do?profile=1', pdf + '&_eventId=apply', pdf + '&delete=1', pdf.replace(origin, 'https://evil.example'),
    pdf.replace('campusweb', 'external'), pdf.replace('https://', 'https://user@'), 'javascript:alert(1)']
    .map(url => link(url) + '<a href="' + url + '">履修登録・登録状況照会</a>').join('');
  assert.deepEqual(await read(unsafe, [unsafe + zero + link(pdf, '成績照会')]), expected);

  const grouped = '<table><tr><th rowspan="2">区分</th><th colspan="2">履修単位</th>' +
    '<th colspan="2">既修得単位</th></tr>' + row('昼間', '夜間', '昼間', '夜間') +
    row('教養教育に関する科目', '90', '99', '２．５０単位', '０') +
    row('小計', '90', '99', '', '0.5') + row('合計', '90', '99', '2.5', '-') + '</table>';
  assert.deepEqual(await read('', [grouped]), {complete: true, rows: [
    {category: '教養教育に関する科目（昼間）', earned: '2.50'},
    {category: '教養教育に関する科目（夜間）', earned: '0'},
    {category: '小計（夜間）', earned: '0.5'}, {category: '合計（昼間）', earned: '2.5'},
  ]});
  for (const separator of ['/', ' / ', ' /', '/ ', '／']) {
    const name = '教養' + separator + '外国語';
    assert.deepEqual(await read('', [table(row(name, '1', ''))]), {
      complete: true, rows: [{category: name.normalize('NFKC'), earned: '1'}],
    });
  }
  const paths = ['/教養', '教養/', '教養 /（夜間）', '教養 / / 外国語', '教養／／外国語', '/campusweb/教養', '山田 / 教養'];
  assert.deepEqual(await read('', [zero + table(paths.map(p => row(p, '2', '')).join(''))]),
    {...expected, complete: false});
  assert.deepEqual(await read('', [table(row('専門', '＊2', '1.25'),
    ['単位区分', '既修得単位（夜間）', '既修得単位数(昼間)'])]), {
    complete: false, rows: [{category: '専門（昼間）', earned: '1.25'}],
  });
  const earnedOnly = '<table><tr><th rowspan="2">区分</th><th colspan="2">既修得単位</th></tr>' +
    row('昼間', '夜間') + row('専門必修科目', '0', '2') + '</table>';
  assert.deepEqual(await read('', [earnedOnly]), {complete: true, rows: [
    {category: '専門必修科目（昼間）', earned: '0'}, {category: '専門必修科目（夜間）', earned: '2'},
  ]});
  const unsplit = table(row('専門必修科目', '2', ''));
  assert.deepEqual(await read('', [unsplit + earnedOnly]), {complete: false, rows: [
    {category: '専門必修科目（昼間）', earned: '0'}, {category: '専門必修科目（夜間）', earned: '2'},
  ]});
  assert.deepEqual(await read('', [zero + table(row('教養', '99', 'B'), ['区分', '修得単位数', '成績評価'])]), expected);
  const unrelatedKey = '<a type="application/pdf" href="?_flowExecutionKey=e2s1">履修科目確認表</a>';
  assert.deepEqual(await read('', [zero + unrelatedKey]), expected);
  const bad = ['＊2.0', '1/2', '1.001', '1000', '単位', '<input value="2">', '<span hidden>2</span>']
    .map(value => row('英語', value, 'PRIVATE')).join('');
  const privateRows = ['山田太郎', '氏名 PRIVATE', '教養23x1234y', '学籍番号', '専門']
    .map(name => row(name, '99', 'PRIVATE')).join('');
  assert.deepEqual(await read('', [zero + table(bad + privateRows)]), {...expected, complete: false});
  assert.deepEqual(await read('', [table('<tr><td colspan="3">０件</td></tr>')]),
    {rows: [], complete: true, empty: true});
  for (const page of [login + zero, grade, table(''), table(row('専門', '', '')), table(bad),
    table(row('教養', '1', '2'), ['区分', '既修得単位', '既修得単位数']),
    table(row('専門', '1', 'PRIVATE').repeat(201)), zero.repeat(201), '<p>0件</p>',
    {status: 401}, {body: zero, url: pdf}, {body: zero, length: 4194305}, zero + 'a'.repeat(4194304)]) {
    assert.equal(await read('', [page]), null);
  }
  const report = {type: 'application/pdf', body: '%PDF-fixture'};
  const key = '_cFixture-X_kPrivate-1';
  const keyed = servlet + '?_flowExecutionKey=' + key;
  const form = '<form id="rishuReferForm" name="OutputPdfForm" action="/campusweb/campussquare.do" method="post">' +
    '<input type="hidden" name="_eventId" value="outputPdf">' +
    '<input type="hidden" name="_flowExecutionKey" value="' + key + '">' +
    '<input type="submit" value="履修科目確認表"></form>';
  // CampusSquare reuses the registration form id for unrelated controls.
  const otherForm = '<form id="rishuReferForm" name="SearchForm"><input type="submit" value="検索"></form>';
  const entry = (html = form, url = keyed) => ({url, body: heading + otherForm + html});
  const post = ['_flowExecutionKey=' + key + '&_eventId=outputPdf'];
  const completeReport = {html: null, balancePdf: btoa(report.body)};
  assert.deepEqual(await read('', [entry(), report], [root, servlet], portal, undefined, post), completeReport);
  assert.deepEqual(await read('', [entry(zero)], [root]), expected);
  assert.equal(await read(heading + form, [''], [root], keyed), null);
  for (const unsafeForm of [form + form, form.replace('post', 'get'), form.replace('OutputPdfForm', 'Other'),
    form.replace('name="_flowExecutionKey"', 'name="other"'),
    form.replace('</form>', '<input type="hidden" name="_flowExecutionKey" value="' + key + '"></form>'),
    form.replace(key, 'e2s3'), form.replace('rishuReferForm', 'editForm'), form.replace('submit', 'image'),
    form.replace('/campusweb/', 'https://example.org/campusweb/'), form.replace('.do"', '.do?_eventId=apply"'),
    form.replace('<form', '<form onsubmit="return false"'),
    form.replace('<form', '<form hidden'), form.replace('type="submit"', 'disabled type="submit"'),
    form.replace('type="submit"', 'formaction="/apply" type="submit"'), form.replace('履修科目確認表', '登録'),
    form.replace('</form>', '<input type="hidden" name="student" value="PRIVATE"></form>'),
    form.replace('</form>', '<input type="hidden" name="_eventId" value="confirm"></form>'),
    form.replace('</form>', '<input type="submit" value="履修科目確認表"></form>'), form + link(pdf),
    ...['register', 'confirm', 'apply', 'delete', 'outputPdfX'].map(event => form.replace('outputPdf', event))]) {
    assert.equal(await read('', [entry(unsafeForm)]), null);
  }
  for (const finalUrl of [root, keyed + '&_flowExecutionKey=' + key, keyed + '&extra=1']) {
    assert.equal(await read('', [entry(form, finalUrl)]), null);
  }
  for (const wrong of [{...report, redirected: true}, {...report, type: 'text/html'}, {...report, length: 2097153},
    {...report, body: 'html'}, {...report, url: pdf}, {...report, status: 500}]) {
    assert.equal(await read('', [entry(), wrong], [root, servlet], portal, undefined, post), null);
  }
  const edit = '<form id="rishuEntryForm"><input></form>';
  for (const markup of [edit, '<iframe></iframe>', '<textarea></textarea>']) {
    assert.equal(await read(markup, [entry()]), null);
  }
  assert.equal(await read('<iframe></iframe>', [entry()], [root], portal, documentAt(portal, edit)), null);
  for (const change of ['edit', 'leave', 'cancel', 'lateFrame']) {
    const task = start('', [entry()]);
    await tick();
    const bridge = task.window.__mbgConnectorBalances;
    if (change === 'leave') task.window.dispatchEvent(new Event('pagehide'));
    if (change === 'cancel') bridge.cancel(owner);
    if (change === 'edit' || change === 'lateFrame') task.document.body.innerHTML = change === 'edit' ? edit : '<iframe></iframe>';
    assert.equal(bridge.take(owner), null);
    assert.deepEqual(task.requests, [root]);
    assert.deepEqual(task.posts, []);
  }
  for (const stop of ['timeout', 'cancel']) {
    const task = start('', [entry(), 'blocked']);
    const bridge = task.window.__mbgConnectorBalances;
    await tick();
    assert.deepEqual(task.requests, [root]);
    assert.equal(bridge.take(owner), 'pending');
    assert.equal(bridge.take(owner), 'pending');
    if (stop === 'timeout') task.timeout();
    else bridge.cancel(owner);
    await tick();
    assert.equal(bridge.take(owner), null);
    assert.equal(task.aborted(), true);
    assert.deepEqual(task.requests, [root, servlet]);
    assert.deepEqual(task.posts, post);
  }
  // The relative servlet link resolves against the redirected session and key.
  const keyedReport = '<a type="application/pdf" href="?_flowExecutionKey=e12s3">履修科目確認表</a>';
  try {
    for (webViewURL of [URL, LegacyURL]) {
      assert.deepEqual(await read('', [{url: execution, body: heading + keyedReport + zero}, report], [root, execution]),
        {html: expected, balancePdf: btoa(report.body)});
      for (const query of ['', 'v=1', '_flowExecutionKey=e12s4', '_flowExecutionKey=e12s3&v=1',
        '_flowExecutionKey=e12s3&_flowExecutionKey=e12s3', '_flowExecutionKey=e12s3&_eventId=apply']) {
        const body = heading + keyedReport.replace('_flowExecutionKey=e12s3', query) + zero;
        assert.deepEqual(await read('', [{url: execution, body}], [root]), expected);
      }
    }
  } finally {
    webViewURL = URL;
  }
  assert.equal(await read('', [heading + link(pdf) + zero, {...report, url: pdf + '&v=2'}], [root, pdf]), null);
  assert.equal(await read(heading + link(pdf), [{...report, redirected: true}], [pdf]), null);
  assert.deepEqual(await read('', [heading + link(pdf) + zero, report], [root, pdf]),
    {html: expected, balancePdf: btoa(report.body)});
  assert.deepEqual(await read(heading + link(pdf), [report], [pdf]), {html: null, balancePdf: btoa(report.body)});
  for (const badPdf of [{...report, body: 'bad'}, {...report, type: 'text/html'}, {...report, length: 2097153},
    {...report, body: report.body + 'a'.repeat(2097152)}]) {
    assert.deepEqual(await read('', [zero + link(pdf), badPdf], [root, pdf]), {...expected, complete: false});
  }
  assert.equal(await read('', [zero + link(pdf), {status: 403}], [root, pdf]), null);
  async function waitingForPdf(html = zero) {
    const task = start('', [heading + link(pdf) + html, 'blocked']);
    await tick();
    const bridge = task.window.__mbgConnectorBalances;
    assert.equal(bridge.take(owner), 'pending');
    assert.deepEqual(task.requests, [root, pdf]);
    return {...task, bridge};
  }
  const timed = await waitingForPdf();
  timed.timeout();
  await tick();
  assert.equal(timed.aborted(), true);
  assert.deepEqual(JSON.parse(timed.bridge.take(owner)), {...expected, complete: false});
  assert.equal(timed.window.__mbgConnectorBalances, undefined);
  const missing = await waitingForPdf('');
  missing.timeout();
  await tick();
  assert.equal(missing.bridge.take(owner), null);
  for (const leave of [true, false]) {
    const task = await waitingForPdf();
    if (leave) task.window.dispatchEvent(new Event('pagehide'));
    else task.bridge.cancel(owner);
    await tick();
    assert.equal(task.aborted(), true);
    assert.equal(task.window.__mbgConnectorBalances, undefined);
    assert.equal(task.bridge.take(owner), null);
  }
  const cancelled = start('', [link(pdf)]);
  await tick();
  cancelled.window.__mbgConnectorBalances.cancel(owner);
  await tick();
  assert.deepEqual(cancelled.requests, [root]);
  assert.equal(cancelled.window.__mbgConnectorBalances, undefined);
  const pending = start('', ['blocked']);
  pending.window.dispatchEvent(new Event('pagehide'));
  assert.equal(pending.aborted(), true);
  assert.equal(pending.window.__mbgConnectorBalances, undefined);
}
void main();
