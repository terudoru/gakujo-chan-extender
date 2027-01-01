import type {} from 'node:vm';
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { parseHTML, HTMLElement } = require('../../web_scripts/node_modules/linkedom');
const [script, scheduleScript] = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));
const portal = 'https://gakujo.iess.niigata-u.ac.jp';
const servlet = portal + '/campusweb/campussquare.do';
const root = servlet + '?_flowId=RSW0001000-flow';
const second = servlet + '?_flowExecutionKey=e1s1&_eventId=search&gakkiKbnCode=2';
const tab = (url: string) => '<a href="' + url.replaceAll('&', '&amp;') + '">学期</a>';

// linkedom lacks the HTML table accessors used by the shared browser extractor.
Object.defineProperties(HTMLElement.prototype, {
  rows: {get() { return [...this.querySelectorAll('tr')].filter(row => row.closest('table') === this); }},
  rowIndex: {get() { return this.closest('table').rows.indexOf(this); }},
  cells: {get() { return [...this.children].filter(el => el.matches('td,th')); }},
  colSpan: {get() { return Number(this.getAttribute('colspan') || 1); }},
  rowSpan: {get() { return Number(this.getAttribute('rowspan') || 1); }},
  caption: {get() { return this.querySelector('caption'); }},
});

const term = (n: number) => '<h1>履修登録・登録状況照会</h1><table><tr>' +
  '<th>氏名</th><td>PRIVATE</td><th>学籍番号</th><td>26a1234b</td>' +
  '<th>年度・学期</th><td>2026年度 第' + n + '学期</td></tr></table>';
const list = '<table><tr><th>開講番号</th><th>科目名</th><th>単位数</th><th>登録状況</th><th>担当教員</th></tr>';
const row = (code: string, name: string, status = '許可済') =>
  '<tr><td>' + code + '</td><td>' + name + '</td><td>＊２.０単位</td><td>' + status + '</td><td>PRIVATE</td></tr>';
const first = term(1) + list + row('261A1234', '情報科学') + row('261A1235', '数学', 'PRIVATE') + '</table>';
const denied = '<table><caption>不許可となった科目</caption><tr><td>開講番号</td><td>科目名</td></tr>' +
  '<tr><td>261G0001</td><td>物理</td></tr></table>';
const slot = (day: string, period: string, code = '261G0002', title = '英語') =>
  '<td><div class="tblDivNml"><a href="#" onclick="CallDetail(\'2026\',\'09\',\'' + code + '\',\'' +
  day + '\',\'' + period + '\')">？' + code + ' (T3)</a><br>' + title + '◆\u00a0PRIVATE\u00a01.5単位</div></td>';
const meeting = slot('1', '2');
const timetable = (cells: string) => '<table><tr>' + cells + '</tr></table>';
const secondPage = term(2) + '<table><tr>' + meeting + meeting + '</tr></table>' + denied;
const empty = term(1) + list + '</table>';
const grid = '<table><tr><th>時限</th><th>月</th><th>火</th><th>水</th><th>木</th><th>金</th><th>土</th></tr>' +
  '<tr><th>1限</th><td><a href="?_eventId=add">追加</a></td><td></td><td></td><td></td><td></td><td></td></tr></table>';
const invalid = [
  second.replace(portal, 'https://example.org'), second.replace('search', 'apply'), second.replace('search', 'confirm'),
  second.replace('search', 'delete'), second + '&_eventId=change', second + '&extra=1', second + '&nendo=2025',
  servlet + '?_flowId=SIW0001300-flow', servlet + '?_flowId=student-profile-flow',
  second.replace('_flowExecutionKey=e1s1', '_flowId=SIW0001300-flow'), second.replace('e1s1', 'abc'),
  second.replace('campussquare.do', 'campusportal.do'), second.replace('=2', '=1'),
].map(tab).join('');

type Page = string | number | {html: string; finalUrl: string};
function start(pages: Page[], origin = portal, source = script) {
  const requests: string[] = [];
  const window: any = new EventTarget();
  window.top = window;
  const document = parseHTML('<html><body></body></html>').document;
  document.implementation = { createHTMLDocument: () => parseHTML('<html></html>').document };
  let aborted = false;
  const result = vm.runInNewContext(source, {
    window, document, location: {origin, pathname: '/campusweb/campusportal.do'},
    URL, AbortController, TextDecoder, setTimeout, clearTimeout,
    fetch(url, options) {
      const page = pages[requests.length];
      requests.push(url);
      assert.equal(options.method, 'GET');
      assert.equal(options.mode, 'same-origin');
      assert.equal(options.credentials, 'same-origin');
      assert.equal(options.redirect, 'follow');
      assert.equal(options.cache, 'no-store');
      assert.equal(options.body, undefined);
      if (page === 'blocked') return new Promise((_, reject) =>
        options.signal.addEventListener('abort', () => { aborted = true; reject(new Error()); }));
      const body = typeof page === 'object' ? page.html : page;
      const response = typeof body === 'number' ? new Response('', {status: body}) : new Response(body);
      return Object.defineProperty(response, 'url', {value: typeof page === 'object' ? page.finalUrl : url});
    },
  });
  return {result, requests, window, aborted: () => aborted};
}

const tick = () => new Promise(resolve => setImmediate(resolve));
async function read(pages: Page[], expected = [root], source = script) {
  const {window, requests, result} = start(pages, portal, source);
  assert.equal(result, 'pending');
  const bridge = window.__mbgConnectorRegistrations;
  await tick();
  assert.deepEqual(requests, [root]);
  assert.equal(bridge.take('stale'), null);
  bridge.cancel('stale');
  assert.equal(window.__mbgConnectorRegistrations, bridge);
  let value = bridge.take('test');
  if (value === 'pending') {
    await tick();
    value = bridge.take('test');
  }
  assert.deepEqual(requests, expected);
  assert.equal(window.__mbgConnectorRegistrations, undefined);
  assert.doesNotMatch(String(value), /PRIVATE|26a1234b|campusweb|氏名|教員|学籍|_flow|https?:|tables/);
  return JSON.parse(value);
}

async function checkRegistrationLegend() {
  const legend = '<table><tr><th>開講番号<br>文字色</th><td><span>青字：履修が許可された科目</span>' +
    '<br>赤字：履修許可情報が未入力の科目</td></tr></table>';
  const plain = meeting.replace('？', '');
  const semester = plain.replace('tblDivNml', 'tblDivSem').replace('T3', 'T3,4')
    .replace('<a ', '<br> <!-- gap -->\n<a ');
  for (const source of [script, scheduleScript]) {
    const cases = [
      [legend, plain, '許可'],
      [legend, semester, '許可'],
      [legend, plain.replace('<td>', '<td style="background-color:red">'), '許可'],
      [legend, slot('1', 'HT').replace('？', ''), '許可'],
      [legend, meeting, '申請中'],
      [legend, plain.replace('<a ', '<font color="red">？</font> \n<a '), '申請中'],
      [legend, plain.replace('<a ', '<a style="color:red" '), '申請中'],
      [legend, plain.replace('>261G0002', '><font color="#FF0000">261G0002</font>'), '申請中'],
      [legend, plain.replace('<td>', '<td style="color:red">'), '要確認'],
      [legend, plain.replace('tblDivNml', 'unknown'), '要確認'],
      [legend, plain.replace('tblDivNml', 'tblDivSem'), '要確認'],
      [legend, plain.replaceAll('261G0002', '251G0002'), '要確認'],
      [legend, plain.replace('href="#"', 'href="/other"'), '要確認'],
      [legend, plain.replace('(T3)', ''), '要確認'],
      [legend, plain.replace('T3', 'T5'), '要確認'],
      [legend, plain.replace('<a ', '<a class="unknown" '), '要確認'],
      [legend, plain.replace('<a ', '<a data-status="申請中" '), '要確認'],
      [legend, plain.replace('<a ', '<a style="color:purple" '), '要確認'],
      [legend, plain.replace('<a ', '未確定<a '), '要確認'],
      [legend, plain.replace('</a>', '</a>未確定'), '要確認'],
      [legend, plain.replace('>261G0002', '><span>261G0002</span>'), '要確認'],
      [legend.replace('許可された', '許可されていない'), plain, '要確認'],
      [legend.replace('赤字', '黒字'), plain, '要確認'],
      [legend + legend.replace('赤字', '黒字'), plain, '要確認'],
      [legend.replace('未入力', '不明'), plain, '要確認'],
      [legend.replace('<td>', '<td><input>'), plain, '要確認'],
      [legend.replace('<tr>', '<tr hidden>'), plain, '要確認'],
      [legend.replace('<td>', '<td style="display:none">'), plain, '要確認'],
    ];
    for (const [label, cell, expected] of cases) {
      const value = await read([term(1) + label + timetable(cell)], [root], source);
      assert.equal(value.rows[0].status, expected, label + cell);
    }
    const noTerm = await read([legend + timetable(plain)], [root], source);
    assert.equal(noTerm.rows[0].status, '要確認');
    const mismatch = plain.replace('>261G0002', '>261G0003');
    const invalid = await read([term(1) + legend + timetable(mismatch) + denied], [root], source);
    assert.deepEqual(invalid.rows.map(row => row.status), ['不許可']);
    const rejected = plain.replaceAll('261G0002', '261G0001').replace('英語', '物理');
    const disputed = await read([term(1) + legend + timetable(rejected) + denied], [root], source);
    assert.equal(disputed.rows[0].status, '要確認');
    if (source === scheduleScript) assert.deepEqual(disputed.semesters, [[{semester: 1, meetings: []}]]);
    const page = term(1) + legend + timetable(plain) + tab(second);
    const other = term(2) + timetable(plain.replaceAll('261G0002', '261G0003')) + denied;
    const both = await read([page, other], [root, second], source);
    assert.deepEqual(both.rows.map(row => row.status), ['許可', '要確認', '不許可']);
    const conflict = await read([page, secondPage], [root, second], source);
    assert.equal(conflict.rows[0].status, '要確認');
  }
}

async function checkRegistrationMarks() {
  for (const source of [script, scheduleScript]) {
    for (const cell of [meeting, slot('1', 'HT')]) {
      const plain = cell.replace('？', '');
      const marked = plain.replace('<a ', '<font color="red">？</font> \n <a ');
      const cases = [
        [plain, '要確認'],
        [plain.replace('<td>', '<td style="background-color:blue;color:blue">'), '要確認'],
        [plain.replace('<a ', '<a style="color:red" '), '要確認'],
        [marked, '申請中'],
        [marked.replace('？</font>', '?</font><!-- gap -->'), '申請中'],
        [marked.replace('color="red"', 'hidden'), '要確認'],
        [marked.replace('</font>', '</font><br>'), '要確認'],
        [marked.replace('<a ', '<a style="color:blue" '), '要確認'],
        [plain.replace('>261G0002', '><span><font color="blue">261G0002</font></span>'), '許可'],
        [plain.replace('>261G0002', '><span style="color:blue"></span>261G0002'), '要確認'],
        [plain.replace(' (T3)', ' <span style="color:blue">(T3)</span>'), '要確認'],
      ];
      for (const [html, expected] of cases) {
        const value = await read([term(1) + timetable(html)], [root], source);
        assert.equal(value.rows[0].status, expected, html);
      }
    }
  }
}

async function checkSchedule() {
  const schedule = (pages: Page[], expected = [root]) => read(pages, expected, scheduleScript);
  const previous = second.replace('gakkiKbnCode=2', 'gakkiKbnCode=1&nendo=2026');
  const autumn = term(2) + timetable(meeting + meeting + slot('7', '7')) + denied;
  const spring = term(1) + timetable(slot('2', '3', '261G0003', '実習') + slot('4', '5')) + denied;
  const pages = [autumn + tab(previous), spring];
  const plain = await read(pages, [root, previous]);
  assert.equal(plain.complete, true);
  assert.deepEqual(Object.keys(plain).sort(), ['complete', 'rows']);
  assert.deepEqual(plain.rows.map(row => row.courseCode), ['261G0002', '261G0001', '261G0003']);
  const fall = {semester: 2, meetings: [{day: 1, period: 2}, {day: 7, period: 7}]};
  const rejected = [{semester: 1, meetings: []}, {semester: 2, meetings: []}];
  assert.deepEqual(await schedule(pages, [root, previous]), {
    rows: plain.rows, complete: true, semesters: [
      [{semester: 1, meetings: [{day: 4, period: 5}]}, fall],
      rejected,
      [{semester: 1, meetings: [{day: 2, period: 3}]}],
    ],
  });
  const partial = {rows: plain.rows.slice(0, 2), complete: false, semesters: [[fall], [rejected[1]]]};
  assert.deepEqual(await schedule([autumn + tab(second)]), partial);
  assert.deepEqual(await schedule([autumn + tab(previous), 503], [root, previous]), partial);
  assert.deepEqual(await schedule([autumn + tab(previous), autumn], [root, previous]), partial);
  assert.equal(await schedule([autumn + tab(previous), 403], [root, previous]), null);
  const noTerm = await schedule([timetable(meeting) + tab(second)]);
  assert.equal(noTerm.complete, false);
  assert.deepEqual(noTerm.semesters, [[]]);
  const noSlots = await schedule([first + tab(second), secondPage], [root, second]);
  assert.equal(noSlots.complete, false);
  assert.deepEqual(noSlots.semesters, [
    [{semester: 1, meetings: []}], [{semester: 1, meetings: []}],
    [{semester: 2, meetings: [{day: 1, period: 2}]}], [rejected[1]],
  ]);
  const conflict = term(2) + timetable(slot('1', '2', '261G0001', '物理')) + denied;
  const rejectedSlot = await schedule([empty + tab(second), conflict], [root, second]);
  assert.equal(rejectedSlot.complete, false);
  assert.equal(rejectedSlot.rows[0].status, '要確認');
  assert.deepEqual(rejectedSlot.semesters, [[rejected[1]]]);
  for (const missing of [slot('1', 'HT'), slot('0', '0'), meeting.replace(",'1','2'", '')]) {
    const mixed = term(1) + timetable(slot('2', '3', '261G0003', '実習') + missing);
    const legacy = await read([mixed + tab(second), term(2) + grid], [root, second]);
    assert.deepEqual(legacy, {rows: [plain.rows[2], plain.rows[0]], complete: false});
  }
  for (const cells of [slot('1', 'HT'), slot('0', '0'), slot('', ''), slot('8', '2'), slot('1', '8'),
    meeting.replace(",'1','2'", ''), '<th>HT</th>' + meeting, '<th>集中</th>' + meeting]) {
    const pages = [empty + tab(second), term(2) + timetable(cells)];
    assert.deepEqual(await read(pages, [root, second]), {rows: [plain.rows[0]], complete: false});
    const result = await schedule(pages, [root, second]);
    assert.deepEqual(result, {rows: [plain.rows[0]], complete: false, semesters: [[{semester: 2, meetings: []}]]});
  }
  const intensive = timetable(meeting).replace('<table>', '<table><caption>集中講義</caption>');
  assert.deepEqual(await schedule([empty + tab(second), term(2) + intensive], [root, second]),
    {rows: [plain.rows[0]], complete: false, semesters: [[{semester: 2, meetings: []}]]});
  const mixed = await schedule([empty + tab(second), term(2) + timetable(meeting + slot('1', 'HT'))], [root, second]);
  assert.deepEqual(mixed, {rows: [plain.rows[0]], complete: false, semesters: [[{semester: 2, meetings: [{day: 1, period: 2}]}]]});
  const unsafe = timetable(slot('0', '0', '261G0011', '教員名 PRIVATE') +
    slot('1', '1', '261G0012', '氏名 PRIVATE') + slot('1', '4', '261G0013', '/campusweb/PRIVATE'));
  assert.deepEqual(await schedule([empty + tab(second), autumn + unsafe], [root, second]), partial);
  assert.deepEqual(await schedule([empty + tab(second), term(2) + grid], [root, second]),
    {rows: [], complete: true, semesters: []});
}

async function checkRegistrationTables() {
  const course = {courseCode: '261A1234', title: '情報科学', credits: '2.0', status: '許可', year: '2026'};
  const marked = first.replace('261A1235', '？261A1235');
  assert.deepEqual(await read([marked + tab(second), term(2) + grid], [root, second]),
    {rows: [course], complete: false});

  // A bad row in another table must not disappear behind a valid timetable.
  const rejected = denied.replace('261G0001', 'invalid');
  const broken = [
    list + row('?261A1235', '数学') + '</table>',
    list + row('', '数学') + '</table>',
    list + '<tr><td>261A1235</td><td>数学</td></tr></table>',
    list + '<tr><td>？261A1235</td></tr></table>',
    list.replace('担当教員', '科目コード') + row('261A1235', '数学') + '</table>',
    rejected,
    denied.replace('261G0001', ''),
    denied.replace('<td>261G0001</td>', ''),
  ];
  const other = term(2) + timetable(meeting);
  const note = '<tr><td colspan="5">※ 申請中の科目を含みます。</td></tr>' +
    '<tr><th>注記</th><td colspan="4">今学期の履修科目のみ表示</td></tr>';
  const unrelated = '<table><tr><th>開講番号</th><th>科目名</th></tr>' +
    '<tr><td>？261A1235</td><td>PRIVATE</td></tr></table>';
  const annotated = list + note + list.slice('<table>'.length) +
    row('invalid', 'PRIVATE').replace('<tr>', '<tr hidden>') +
    '<tr><td colspan="5">個人情報</td></tr>' + row('261A1235', 'PRIVATE') + '</table>';
  for (const source of [script, scheduleScript]) {
    const both = (page: string) => read([empty + tab(second), other + page], [root, second], source);
    const valid = await both('');
    assert.equal(valid.complete, true);
    assert.deepEqual(await both(annotated + unrelated), valid);
    for (const table of broken) {
      assert.deepEqual(await both(table), {...valid, complete: false});
    }
    assert.equal(await read([term(1) + unrelated], [root], source), null);
    assert.equal(await read([term(1) + rejected], [root], source), null);
  }
}

async function checkConflictingEvidence() {
  const course = {courseCode: '261G0002', title: '英語', status: '申請中', year: '2026', credits: '1.5'};
  const {credits, ...withoutCredits} = course;
  const listed = list + row('261G0002', '英語', '申請中') + '</table>';
  const inGrid = (cell: string) => grid.replace('追加</a>', '追加</a>' + cell.slice(4, -5));
  const titled = (n: number) => timetable(meeting).replace('<table>', '<table><caption>第' + n + '学期</caption>');
  for (const source of [script, scheduleScript]) {
    const both = (body: string, firstPage = empty) =>
      read([firstPage + tab(second), term(2) + body], [root, second], source);
    const valid = await both(timetable(meeting));
    assert.equal(valid.complete, true);
    assert.deepEqual(await both(titled(2)), valid);
    assert.deepEqual(await both(timetable(meeting.replace('CallDetail(', 'CallDetail ('))), valid);
    assert.deepEqual(await both(timetable(meeting.replace('<a ', '<font>？</font><a '))), valid);
    assert.deepEqual(await both(timetable(meeting.replace('？', '').replace('<a ', '<span hidden>？</span><a '))),
      {...valid, rows: [{...course, status: '要確認'}]});
    const grades = list.replace('担当教員', '成績') + row('261A1235', 'PRIVATE').replace('許可済', '許可') + '</table>';
    assert.deepEqual(await both(timetable(meeting) + grades), valid);
    const deniedOnly = await both(denied);
    assert.deepEqual(await both(titled(1) + denied), {...deniedOnly, complete: false});
    assert.deepEqual(await both(timetable(meeting.replace('？', '<span hidden>？</span>')) + denied),
      {...deniedOnly, complete: false});
    assert.equal((await both(grid + grid.replace('追加', '読取不能')))?.complete, false);
    const monday = await both(inGrid(slot('1', '1')));
    assert.equal(monday.complete, true);
    for (const label of ['1 限', '１　限', '1&nbsp;限', '1<br> 限']) {
      assert.deepEqual(await both(inGrid(slot('1', '1')).replace('1限', label)), monday);
      const mismatch = await both(inGrid(slot('1', '2')).replace('1限', label));
      assert.equal(mismatch.complete, false);
      if (source === scheduleScript) assert.deepEqual(mismatch.semesters, [[{semester: 2, meetings: []}]]);
    }
    for (const label of ['8 限', '1 2限', '1 限 追加', '第 1 限']) {
      assert.equal((await both(inGrid(slot('1', '1')).replace('1限', label))).complete, false);
    }
    const missing = inGrid(slot('1', '1')).replace('</td><td></td>', '</td><td>261G0004</td>');
    assert.deepEqual(await both(missing), {...monday, complete: false});
    for (const cell of [slot('2', '1'), slot('1', '2')]) {
      const wrong = await both(inGrid(cell));
      assert.equal(wrong.complete, false);
      assert.deepEqual(wrong.rows, [course]);
      if (source === scheduleScript) assert.deepEqual(wrong.semesters, [[{semester: 2, meetings: []}]]);
    }
    for (const conflict of [
      await both(timetable(meeting) + listed + listed),
      await both(timetable(meeting + slot('2', '1').replace('1.5', '3')) + listed),
      await both(timetable(meeting), term(1) + listed),
    ]) {
      assert.equal(conflict.complete, false);
      assert.deepEqual(conflict.rows, [withoutCredits]);
    }
    assert.deepEqual(await both(timetable(meeting) + listed.replace('２.０', '１.５０')), valid);
    const different = await both(timetable(meeting.replace('1.5単位', '')) + listed.replace('英語', '数学'));
    assert.equal(different.complete, false);
    assert.deepEqual(different.rows, [{...withoutCredits, status: '要確認'}]);
    const disputed = await both(timetable(meeting) + denied.replace('261G0001', '261G0002'));
    assert.equal(disputed.complete, false);
    if (source === scheduleScript) assert.deepEqual(disputed.semesters, [[{semester: 2, meetings: []}]]);
    const other = slot('7', '7', '261G0004', '実験');
    const old = await both(timetable(meeting + other.replace("'2026'", "'2025'")));
    assert.deepEqual(old, {...valid, complete: false});
    const stale = await both(timetable(meeting + other.replaceAll('261G0004', '251G0004')));
    assert.equal(stale.complete, false);
    if (source === scheduleScript) assert.deepEqual(stale.semesters, [
      ...valid.semesters, [{semester: 2, meetings: []}],
    ]);
    const clash = await both(timetable(meeting + other + other.replace('実験', '実験A') + other));
    assert.equal(clash.complete, false);
    if (source === scheduleScript) assert.deepEqual(clash.semesters, [
      ...valid.semesters, [{semester: 2, meetings: []}],
    ]);
    assert.deepEqual(await both(term(1).replace('第1学期', '第 １ 学期') + timetable(meeting)),
      {rows: [], complete: false, ...(source === scheduleScript && {semesters: []})});
    assert.deepEqual(await both(titled(1).replace('第1学期', '2026年度 第1学期') + denied),
      {...deniedOnly, complete: false});
  }
}

async function checkReverseSemester() {
  const previous = second.replace('gakkiKbnCode=2', 'gakkiKbnCode=1&nendo=2026');
  const current = timetable(slot('2', '4', '261G0007', '生物学'));
  const panel = '<div role="tabpanel" aria-label="第２学期">' + timetable(meeting) + '</div>';
  const firstRow = list + row('261A1234', '化学');
  const after = row('261A1235', 'PRIVATE') + '</table>';
  const changed = list.slice(7).replace('単位数', '履修単位数').replace('担当教員', '単位数');
  for (const source of [script, scheduleScript]) {
    const reverse = (body: string) =>
      read([term(2) + grid + tab(previous), term(1) + body], [root, previous], source);
    const valid = await reverse(current);
    for (const extra of [
      panel,
      grid.replace('追加', '261A1235'),
      denied.replace('<td>開講番号', '<td rowspan="2">開講番号'),
      (list + after).replace('担当教員', '開講年度').replace('</td><td>PRIVATE</td></tr>', '</td><td>2025/26</td></tr>'),
      (list + after).replace('担当教員', '学期').replace('</td><td>PRIVATE</td></tr>', '</td><td>第2学期</td></tr>'),
    ]) assert.deepEqual(await reverse(current + extra), {...valid, complete: false}, extra);
    const normal = await reverse(firstRow + '</table>');
    for (const separator of [changed, list.slice(7).replace('登録状況', '評価'),
      '<tr><td colspan="5">不許可となった科目</td></tr>']) {
      assert.deepEqual(await reverse(firstRow + separator + after), {...normal, complete: false});
    }
    assert.equal((await reverse(list + row('261A1234', '評価') + '</table>')).rows[0].title, '評価');
    assert.deepEqual(await reverse(current + panel.replace('第２学期', '第１学期')),
      await reverse(current + timetable(meeting)));
  }
}

async function main() {
  await checkReverseSemester();
  await checkConflictingEvidence();
  await checkRegistrationTables();
  await checkRegistrationLegend();
  await checkRegistrationMarks();
  await checkSchedule();
  const outside = start([], 'https://example.org');
  assert.equal(outside.result, null);
  assert.deepEqual(outside.requests, []);
  const data = await read([first + denied + invalid + tab(second), secondPage + tab(second)], [root, second]);
  assert.deepEqual(data, {complete: true, rows: [
    {courseCode: '261A1234', title: '情報科学', credits: '2.0', status: '許可', year: '2026'},
    {courseCode: '261A1235', title: '数学', credits: '2.0', status: '要確認', year: '2026'},
    {courseCode: '261G0001', title: '物理', status: '不許可', year: '2026'},
    {courseCode: '261G0002', title: '英語', status: '申請中', year: '2026', credits: '1.5'},
  ]});
  const partial = await read([first + invalid]);
  assert.equal(partial.complete, false);
  assert.equal(partial.rows.length, 2);
  const execution = servlet + ';jsessionid=fixture?_flowExecutionKey=e1s1';
  const redirected = await read([
    {html: first + tab(second.slice(servlet.length)), finalUrl: execution},
    {html: secondPage, finalUrl: servlet + '?_flowExecutionKey=e1s2'},
  ], [root, second.replace(servlet, servlet + ';jsessionid=fixture')]);
  assert.deepEqual(redirected, {complete: true, rows: [data.rows[0], data.rows[1], data.rows[3], data.rows[2]]});
  // A fresh registration flow may issue an opaque key instead of e1s1.
  const key = '_cFixture-X_kPrivate-1';
  const here = servlet + '?_flowExecutionKey=' + key;
  const other = second.replace('e1s1', key);
  const page = (tabs: string, finalUrl = here) => ({html: first + tabs, finalUrl});
  const both = await read([page(tab(other)), secondPage], [root, other], scheduleScript);
  assert.equal(both.semesters.some((terms: any[]) => terms.some(t => t.semester === 2 && t.meetings.length)), true);
  assert.ok(!JSON.stringify(both).includes(key));
  const previousTab = other.replace('gakkiKbnCode=2', 'gakkiKbnCode=1');
  const fromSecond = await read([{html: secondPage + tab(previousTab), finalUrl: here},
    term(1) + timetable(slot('5', '3')) + denied], [root, previousTab], scheduleScript);
  assert.equal(fromSecond.complete, true);
  assert.deepEqual(fromSecond.semesters[0].map((t: any) => t.semester), [1, 2]);
  for (const bad of [
    page(tab(second)), page(tab(other.replace(key, 'abc'))), page(tab(other), here + '&_flowExecutionKey=' + key),
    page(tab(other) + tab(other + '&nendo=2026')), page(tab(other.replace('search', 'apply'))),
    page(tab(other), root), page(tab(second.replace('e1s1', 'e1s2')), execution),
    page(tab(other), here + '&_eventId=change'),
  ]) {
    const result = await read([bad]);
    assert.ok(!result || !result.complete);
  }
  for (const finalUrl of [execution.replace(portal, 'https://example.org'), servlet + '/attachment',
    servlet + '?_flowId=SIW0001300-flow', portal + '/campusweb/login.do']) {
    assert.equal(await read([{html: first, finalUrl}]), null);
    assert.equal(await read([first + tab(second), {html: secondPage, finalUrl}], [root, second]), null);
  }
  const noTerm = await read([first.replace(term(1), '') + tab(second)]);
  assert.equal(noTerm.complete, false);
  assert.equal(noTerm.rows[0].year, undefined);
  const blue = secondPage.replaceAll('？261G0002', '261G0002').replaceAll('href="#"', 'href="#" style="color:blue"');
  assert.equal((await read([blue])).rows[0].status, '許可');
  const conflict = term(2) + list + row('261A1234', '情報科学', '不許可') + '</table>';
  assert.equal((await read([first + tab(second), conflict], [root, second])).rows[0].status, '要確認');
  for (const other of [503, secondPage.replaceAll('2026', '2025'), first, '<p>error</p>']) {
    assert.deepEqual(await read([first + tab(second), other], [root, second]), partial);
  }
  assert.deepEqual(await read([empty + tab(second), term(2) + '<p>登録科目はありません。</p>'], [root, second]),
    {rows: [], complete: true});
  const previous = second.replace('gakkiKbnCode=2', 'gakkiKbnCode=1&nendo=2026');
  assert.deepEqual(await read([term(2) + grid + tab(previous), empty], [root, previous]),
    {rows: [], complete: true});
  const password = '<input type="password">';
  for (const failed of [500, 401, password + first, term(1), '<html>error</html>', term(1) + grid.replace('追加', '読取不能'),
    list + row('invalid', '数学') + '</table>', first.replace('情報科学', '').replace('数学', '氏名：PRIVATE'),
    first + 'x'.repeat(4 * 1024 * 1024)]) {
    assert.equal(await read([failed]), null);
  }
  assert.equal(await read([first + tab(second), password + secondPage], [root, second]), null);
  assert.equal(await read([first + tab(second), 403], [root, second]), null);
  const missing = await read([first.replace('情報科学', '/campusweb/PRIVATE') + tab(second), secondPage], [root, second]);
  assert.equal(missing.complete, false);
  assert.ok(missing.rows.every(row => row.courseCode !== '261A1234'));
  const pending = start(['blocked']);
  pending.window.dispatchEvent(new Event('pagehide'));
  assert.equal(pending.aborted(), true);
  assert.equal(pending.window.__mbgConnectorRegistrations, undefined);
  const cancelled = start([first + tab(second)]);
  await tick();
  cancelled.window.__mbgConnectorRegistrations.cancel('test');
  await tick();
  assert.deepEqual(cancelled.requests, [root]);
  assert.equal(cancelled.window.__mbgConnectorRegistrations, undefined);
}
void main();
