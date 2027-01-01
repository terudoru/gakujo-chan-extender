import type {} from 'node:vm';
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { parseHTML } = require('../../web_scripts/node_modules/linkedom');
const { script, list, normal, watch, stop, messages: notices, reference, noticeReads } = JSON.parse(require('node:fs').readFileSync(0, 'utf8'));
const portal = 'https://gakujo.iess.niigata-u.ac.jp';
const row = (label: string, value: string) => '<tr><th>' + label + '</th><td>' + value + '</td></tr>';
const fields = row('課題名', '実験') + row('種別', 'レポート') + row('開講番号', 'A123') +
  row('提出期間', '2026/12/21 09:00 ～ 2026/12/23 10:00');
const body = row('課題内容', '研究<br>結果を示す<input type="hidden" value="PRIVATE">' +
  '<span style="display:none">PRIVATE</span><a href="?_flowExecutionKey=PRIVATE">資料</a>');
const form = fields + body + row('提出済み解答', 'PRIVATE') + row('コメント', 'PRIVATE') +
  row('提出', '<textarea>PRIVATE</textarea><input value="PRIVATE"><button>送信</button>');
const expected = {
  title: '実験', kind: 'レポート', code: 'A123', period: '2026/12/21 09:00 ～ 2026/12/23 10:00',
  content: '研究\n結果を示す資料',
};
let actions = 0;
function protectAnswers(document: Document) {
  for (const el of Array.from(document.querySelectorAll('#enqueteAnsewerInputForm input, #enqueteAnsewerInputForm textarea'))) {
    Object.defineProperty(el, 'value', { get() { throw Error('Read student input'); } });
  }
  for (const el of Array.from(document.querySelectorAll('#enqueteAnsewerInputForm td, #enqueteAnsewerInputForm p'))) {
    for (const node of [el, el.firstChild!]) {
      Object.defineProperty(node, 'textContent', { get() { throw Error('Read student answer'); } });
    }
  }
}
function run(html: string, origin = portal) {
  const { document } = parseHTML('<html><body>' + (html.startsWith('<div') ? html :
    '<form><table>' + html + '</table></form>') + '</body></html>');
  Object.defineProperty(document, 'URL', { value: origin + '/campusweb/campussquare.do' });
  protectAnswers(document);
  for (const el of document.querySelectorAll('*')) {
    el.click = el.submit = el.requestSubmit = () => { actions++; };
  }
  return JSON.parse(vm.runInNewContext(script, {
    document, location: { origin },
    XMLHttpRequest: class { constructor() { actions++; } },
    fetch() { actions++; },
  }));
}
assert.deepEqual(run(form), expected);
assert.equal(run(form, 'https://outside.example'), null);
assert.equal(run(form + body), null);
assert.equal(run(form.replace('レポート', '小テスト')), null);
assert.equal(run(form.replace('課題内容', '回答内容')), null);
for (const value of ['<textarea>PRIVATE</textarea>', '<span contenteditable>PRIVATE</span>',
  '<div hidden>PRIVATE</div>', '提出済み解答 PRIVATE', 'https://example.org/?_flowExecutionKey=PRIVATE']) {
  assert.equal(run(fields + row('課題内容', value)), null);
}
// Synthetic counterpart of the separate CampusSquare metadata and input tables.
const submission = '<div id="main-portlet-title">レポート・小テスト・アンケート提出　レポート 提出</div>' +
  '<table>' + row('科目名', '123A4567&nbsp;&nbsp;合成科目') + row('タイトル', '演習') +
  row('見出し', '問いに解答する<br>根拠を書く') + row('添付ファイル', 'PRIVATE') + '</table>' +
  '<form id="enqueteAnsewerInputForm"><input type="hidden" name="_flowExecutionKey" value="PRIVATE">' +
  '<textarea id="gakuComment">PRIVATE</textarea><table>' + row('見出し', 'PRIVATE') + '</table></form>';
const referencePage = submission.split('<form')[0] + '<form name="InputForm" id="enqueteAnsewerInputForm">' +
  '<input type="hidden" name="questionSort"><p>PRIVATE</p></form><form name="commandForm"></form>';
const namedReference = referencePage.replace('id="enqueteAnsewerInputForm"', '');
const period = '2026/12/21 09:00 ～ 2026/12/23 10:00';
const dated = (page: string) => page.replace('</table>', row('提出期間', period) + '</table>');
const heading = {
  kind: 'レポート', code: '123A4567', title: '演習', content: '問いに解答する\n根拠を書く', source: 'heading',
};
assert.deepEqual(run(submission), heading);
assert.deepEqual(run(referencePage), heading);
assert.deepEqual(run(namedReference), heading);
for (const page of [submission, referencePage]) {
  assert.deepEqual(run(dated(page)), { ...heading, period });
  assert.deepEqual(run(dated(page).replace('提出期間', '実施期間：')), { ...heading, period });
  assert.equal(run(dated(dated(page))), null);
  assert.equal(run(dated(dated(page)).replace('提出期間', '実施期間：')), null);
}
for (const code of ['260DA201', '260ABC123']) {
  for (const page of [submission, referencePage]) {
    assert.deepEqual(run(page.replace('123A4567', code)), { ...heading, code });
  }
}
for (const code of ['260DA20', '260DA201XX', '260da201', '260DA201-1', '1260DA201']) {
  assert.equal(run(submission.replace('123A4567', code)), null);
}
const unsafeReferences = [
  referencePage.replace('commandForm', 'otherForm'),
  referencePage.replace('questionSort', 'otherField'),
  referencePage.replace('name="InputForm"', 'name="otherForm"') +
    '<form name="InputForm"><input type="hidden" name="questionSort"></form>',
  referencePage + '<form name="commandForm"></form>',
  referencePage.replace('<p>', '<textarea>PRIVATE</textarea><p>'),
  referencePage.replace('<p>', '<input type="text" value="PRIVATE"><p>'),
  referencePage.replace('問いに解答する', '<span class="answer">PRIVATE</span>'),
  referencePage.replace('レポート 提出', '小テスト 提出'),
  referencePage.replace('<table>', '<table hidden>'),
];
for (const page of unsafeReferences) assert.equal(run(page), null);
assert.equal(run(submission.replace('レポート 提出','小テスト 提出')), null);
assert.equal(run(submission.replace('見出し','学生コメント')), null);
assert.equal(run(submission.replace('123A4567','記号なし')), null);
assert.equal(run(submission.replace('問いに解答する','<textarea>PRIVATE</textarea>')), null);
assert.equal(actions, 0);

// A CampusSquare navigation can replace only the document inside the frame.
const parentDoc = parseHTML('<html><body><iframe></iframe></body></html>').document;
const frameWindow = { document: parentDoc };
Object.defineProperty(parentDoc.querySelector('iframe'), 'contentWindow', { value: frameWindow });
const messages: unknown[] = [];
let tick = () => {};
const context = {
  document: parentDoc, location: { origin: portal },
  window: {
    GakujoMessageStars: { postMessage(s: string) { messages.push(JSON.parse(s)); } },
    setInterval(cb: () => void) { tick = cb; return 1; },
    clearInterval() { tick = () => {}; },
  },
};
function visit(page = submission) {
  frameWindow.document = parseHTML('<html><body>' + page + '</body></html>').document;
  Object.defineProperty(frameWindow.document, 'URL', { value: portal + '/campusweb/campussquare.do' });
  protectAnswers(frameWindow.document);
  tick();
}
vm.runInNewContext(watch, context);
assert.deepEqual(messages, []);
visit();
tick();
assert.deepEqual(messages, [{ type: 'reportVisible', revision: 42 }]);
assert.equal(JSON.parse(vm.runInNewContext(script, context)).content, '問いに解答する\n根拠を書く');
for (const page of unsafeReferences) visit(page);
assert.equal(messages.length, 1);
visit(referencePage.replace('<p>PRIVATE</p>', '<table><tr><td>PRIVATE</td><td>PRIVATE</td></tr></table>'));
tick();
assert.deepEqual(messages, Array(2).fill({ type: 'reportVisible', revision: 42 }));
assert.deepEqual(JSON.parse(vm.runInNewContext(script, context)), heading);
visit(namedReference);
assert.deepEqual(messages, Array(3).fill({ type: 'reportVisible', revision: 42 }));
assert.deepEqual(JSON.parse(vm.runInNewContext(script, context)), heading);
vm.runInNewContext(stop, context);
visit();
assert.equal(messages.length, 3);

function readList(src: string, total = 5) {
  const record = (kind: string, name: string, description: string) =>
    '<tr><td>' + kind + '</td><td>' + name + '</td><td>受付中</td><td>123A4567</td><td>演習</td>' +
    '<td>' + description + '</td><td><button onclick="callEnqInfoSearch()">解答</button></td>' +
    '<td>2026/12/21 09:00 ～ 2026/12/23 10:00</td></tr>';
  const responseText = '<html><body><form id="enqListForm">' + total + '件<table></table><table>' +
    '<tr><th>種別</th><th>題名</th><th>状態</th><th>番号</th><th>授業</th><th>見出し</th><th></th><th>期間</th></tr>' +
    record('小テスト', '小問', 'PRIVATE') + record('レポート', '考察', '比較して<br>解答') +
    record('レポート', '演習', '<span class="answer">PRIVATE</span>') +
    record('アンケート', '感想', 'PRIVATE') + record('レポート', '実験', '理由を書く') +
    '</table></form></body></html>';
  return fetchList(src, responseText, 5);
}
function fetchList(src: string, responseText: string, expectedRows: number, second?: string | null) {
  const requests: string[] = [];
  const result = JSON.parse(vm.runInNewContext(src, {
    URL, location: { origin: portal },
    XMLHttpRequest: class {
      status = 200;
      responseText = responseText;
      open(method: string, url: string) { requests.push(method + ' ' + url); }
      send(data: unknown) {
        assert.equal(data, null);
        if (requests.length === 2) {
          if (!second) throw Error('network');
          this.responseText = second;
        }
      }
    },
    DOMParser: class {
      parseFromString(html: string) {
        const doc = parseHTML(html).document;
        const proto = Object.getPrototypeOf(doc.querySelector('table'));
        if (!Object.hasOwn(proto, 'rows')) {
          Object.defineProperties(proto, {
            rows: { get() { return this.querySelectorAll('tr'); } },
            cells: { get() { return this.querySelectorAll('th,td'); } },
          });
        }
        return doc;
      }
    },
  }));
  const expected = ['GET /campusweb/campussquare.do?_flowId=ENW3411100-flow'];
  if (second !== undefined) expected.push('GET ' + endpoint + '?_flowExecutionKey=p2&_eventId=paging');
  assert.deepEqual(requests, expected);
  assert.equal(result.status, 'ok');
  assert.equal(result.rows.length, expectedRows);
  assert.ok(!JSON.stringify(result).includes('PRIVATE'));
  return result;
}
assert.equal(readList(normal).details, undefined);
assert.equal(readList(list, 6).details, undefined);
assert.deepEqual(readList(list).details, [
  { index: 1, content: '比較して\n解答' }, { index: 4, content: '理由を書く' },
]);

// Only same-origin list requests and the exact read-only refer event.
const endpoint = portal + '/campusweb/campussquare.do';
const action = "return callEnqInfoSearch('refer', '01', '1234567', '2026', '12', '123A4567');";
const mobileItem = '<li><table><tr><td><span class="h3">一歩前へ</span> (演習 / 教員) ' +
  '実施期間：' + period + ' 状態：提出済 ' +
  '<dl><dt>見出し</dt><dd>理由を書く</dd></dl>' +
  '<input type="button" value="確認" onclick="' + action.replace('123A4567', '260DA201') + '"></td></tr></table></li>';
function mobilePage(items: string, controls = '') {
  return '<html><body><form id="enqListForm"><ul class="campussmart-list">' +
    '<li class="header">レポート</li>' + items + '</ul>' + controls + '</form></body></html>';
}
const complete = fetchList(list, mobilePage(mobileItem), 1);
assert.equal(complete.total, 1);
assert.equal(complete.rows[0].code, '260DA201');
assert.deepEqual(complete.details, [{ index: 0, content: '理由を書く' }]);
assert.deepEqual(complete.references, [0]);
const structured = mobileItem.replace('実施期間：' + period,
  '<dl><dt>実施期間：</dt><dd>' + period + '</dd></dl>');
assert.deepEqual(fetchList(list, mobilePage(structured), 1), complete);
const hiddenButton = mobileItem.replace('value="確認"', 'value="確認" style="display:none"');
assert.deepEqual(fetchList(list, mobilePage(hiddenButton), 1).references, []);
const answer = mobileItem.replace('状態：提出済 ', '状態：未提出<span class="answer">PRIVATE</span>');
assert.equal(fetchList(list, mobilePage(answer), 1).rows[0].status, '未提出');
const duplicate = mobileItem.replace('1234567', '7654321').replace('理由を書く', '同名の別課題');
assert.equal(fetchList(list, mobilePage(mobileItem + duplicate, '1件'), 1).total, -1);
for (const extra of [
  '<li><span class="h3">B</span> 状態：未提出</li>',
  structured.replace('一歩前へ', 'B').replace('<dd>', '<dd hidden>'),
  duplicate,
  mobileItem.replace('一歩前へ', 'B').replace('実施期間：' + period, '')
    .replace('理由を書く', '実施期間：2026/11/12 10:00 状態：提出済'),
]) {
  const partial = fetchList(list, mobilePage(mobileItem + extra), 1);
  assert.equal(partial.total, -1);
  assert.deepEqual(partial.rows, complete.rows);
  assert.equal(partial.details, undefined);
  assert.equal(partial.references, undefined);
}
const nextPage = '<a href="?_flowExecutionKey=p2&_eventId=paging">次へ</a>';
const optionsHtml = '<select name="_displayCount"><option value="1">1件</option></select>';
const secondItem = mobileItem.replace('一歩前へ', 'B').replace('理由を書く', '考察を書く');
const paged = fetchList(list, mobilePage(mobileItem, optionsHtml + nextPage), 2, mobilePage(secondItem, '2～2/2件'));
assert.equal(paged.total, 2);
assert.deepEqual(paged.details, [{ index: 0, content: '理由を書く' }, { index: 1, content: '考察を書く' }]);
assert.deepEqual(paged.references, [0]);
const firstPage = mobilePage(mobileItem, '1～1/2件' + nextPage);
for (const second of [null, mobilePage(mobileItem.replace('提出済', '未提出'), '1～1/2件')]) {
  const partial = fetchList(list, firstPage, 1, second);
  assert.equal(partial.total, -1);
  assert.deepEqual(partial.rows, complete.rows);
  assert.equal(partial.details, undefined);
  assert.equal(partial.references, undefined);
}

const reportRow = '<tr><td>レポート</td><td>演習</td><td>提出済</td><td>123A4567</td><td>授業</td>' +
  '<td></td><td><input type="button" value="確認" onclick="' + action + '"></td><td>2026/12/23</td></tr>';
const reportList = '<form id="enqListForm"><table></table><table><tr></tr>' + reportRow + '</table></form>' +
  '<form name="EnqKeyForm" action="' + endpoint + '" method="post">' +
  ['_flowExecutionKey','_eventId','enqType','seqNo','jikanwariNendo','jikanwariShozokucd','jikanwaricd']
    .map((name, i) => '<input type="hidden" name="' + name + '" value="' + (i ? '' : 'FIXTURE_KEY') + '">').join('') +
  '</form>';
const pendingList = reportList.replace('提出済', '未提出').replace('確認', '提出').replace("'refer'", "'answer'")
  .replace('<table></table>', '1件<table></table>');
const pendingId = '01/1234567/2026/12';
const pending = fetchList(list, pendingList, 1);
assert.deepEqual(pending.pendingReports, [{ index: 0, id: pendingId }]);
assert.deepEqual(pending.references, []);
assert.equal(fetchList(normal, pendingList, 1).pendingReports, undefined);
const pendingRequest = reference.replace('"attempt":"test"', '"attempt":"test","pendingReport":"' + pendingId + '"');
const noticeRoot = ['displayJugyo','displayOshirase'].map(event =>
  '<a href="?_flowExecutionKey=FIXTURE_KEY&_eventId=' + event + '"></a>').join('');
function noticePage(type: string) {
  const line = (flag: string, title: string, id: number) =>
    '<tr><td>連絡</td><td><a href="?_flowExecutionKey=FIXTURE_KEY&_eventId=confirm&keijitype=1&genrecd=2&seqNo=' + id + '">' +
    title + '</a></td><td>' + flag + '</td><td>2026/12/24</td></tr>';
  return '<table><tr><th>ジャンル</th><th>件名</th><th>未読</th><th>掲載日時</th></tr>' +
    line('○', 'PRIVATE', 1) + line('-', '既読', 2) + line('?', 'PRIVATE', 3) +
    (type === 'displayOshirase' ? line('-', '告知', 4) : '') + '</table>';
}
const unreadPage = '<table><tr><th>表題</th><th>ジャンル</th><th>掲載日時</th></tr>' +
  '<tr><td><a href="?_flowExecutionKey=FIXTURE_KEY&_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=2">既読</a></td>' +
  '<td>連絡</td><td>2026/12/24</td></tr></table>';
const noticeDetail = '<span class="keiji-title">既読</span><div class="keiji-naiyo">持ち物<br>' +
  '<a href="https://PRIVATE">資料</a><textarea>PRIVATE</textarea><input value="PRIVATE">' +
  '<span hidden>PRIVATE</span><em style="display:none">PRIVATE</em><script>PRIVATE</script>' +
  '<br>https://gakujo.iess.niigata-u.ac.jp/campusweb/?_flowExecutionKey=PRIVATE</div>' +
  '<table class="keiji-normal"><thead><tr><th>所属区分</th><th>開講番号</th><th>科目名</th></tr></thead>' +
  '<tbody><tr><td>PRIVATE</td><td>123A4567</td><td>演習</td></tr></tbody></table>' +
  '<a href="?_eventId=download&key=PRIVATE">PRIVATE</a>';
async function read(source: string, html = reportList, detail = referencePage, openPage = '',
                    changeList = (s: string) => s, cancel = false, response = 'text',
                    next?: (p: URLSearchParams) => string, interrupt = '') {
  const calls: string[] = [];
  const window: any = Object.assign(new EventTarget(), { setTimeout, clearTimeout });
  window.top = window;
  const context = {
    window, location: { origin: portal, href: endpoint }, document: parseHTML('<html><body>' + openPage + '</body></html>').document,
    URL, URLSearchParams, AbortController, TextDecoder, btoa,
    async fetch(url: string, options: any) {
      const u = new URL(url);
      assert.equal(u.origin + u.pathname, endpoint);
      assert.equal(options.mode, 'same-origin');
      const params = options.body || u.searchParams;
      const event = params.get('_eventId') || params.get('_flowId') ||
        (params.has('_eventId_paging') ? 'paging' : 'unknown');
      calls.push(options.method + ' ' + event);
      if (options.body) {
        assert.deepEqual([...options.body.keys()].sort(),
          ['_eventId','_flowExecutionKey','enqType','jikanwariNendo','jikanwariShozokucd','jikanwaricd','seqNo']);
        assert.equal(params.get('_flowExecutionKey'), 'FIXTURE_KEY');
      }
      if (event === 'download') {
        assert.equal(options.redirect, 'error');
        assert.equal(params.get('index'),'0');
        const bytes = response === 'large' ? 'a'.repeat(5*1024*1024+1) : response === 'html' ?
          '<!DOCTYPE html><form>login</form>' : '文'.repeat(40000);
        const binary = new Response(bytes,{headers:{'content-type':'text/plain'}});
        Object.defineProperty(binary,'url',{value:response === 'redirect'?'https://outside.example/':url});
        return binary;
      }
      const page = event === 'KJW0001100-flow' ? changeList(noticeRoot + unreadPage) :
        event.startsWith('paging') && next ? next(params) :
        event === 'confirm' || event === 'displayMidoku' ? detail :
        event.startsWith('display') ? changeList(noticePage(event)) : options.body ? detail : html;
      if (interrupt === 'loginAtRoot' && event === 'KJW0001100-flow') {
        context.document.body.innerHTML = '<input type="password">';
      }
      if (interrupt === 'loginAtDetail' && event === 'displayMidoku') {
        context.document.body.innerHTML = '<input name="ninshoCode">';
      }
      if (event === 'confirm' || event === 'displayMidoku') {
        assert.equal(params.get('seqNo'),'2');
        assert.equal(params.get('_flowExecutionKey'),'FIXTURE_KEY');
        assert.equal(params.size,5);
        if (response === 'redirectedNotice') {
          return { ok: true, url: endpoint + '?keijitype=1&genrecd=2&seqNo=3', text: async () => '<body>' + page + '</body>' };
        }
      }
      return { ok: true, url: endpoint, text: async () => event === 'refer' || event === 'ENW3411100-flow' ? page : '<body>' + page + '</body>' };
    },
    DOMParser: class {
      parseFromString(body: string) {
        const d = parseHTML('<html><body>' + body + '</body></html>').document;
        for (const f of d.querySelectorAll('form')) {
          Object.defineProperty(f,'method',{value:f.getAttribute('method')});
          Object.defineProperty(f,'elements',{value:f.querySelectorAll('input')});
        }
        return d;
      }
    },
  };
  context.document.implementation = {createHTMLDocument: () => parseHTML('<html></html>').document};
  const frame = { document: parseHTML('<html><body></body></html>').document };
  if (openPage === '<iframe></iframe>') {
    Object.defineProperty(context.document.querySelector('iframe'), 'contentWindow', { value: frame });
  }
  assert.equal(vm.runInNewContext(source, context), 'pending');
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(window.__mbgConnectorRead.take('other'), null);
  assert.ok(!calls.some(c => c === 'GET confirm' || c === 'GET displayMidoku'));
  const id = source === noticeReads.fileList ? '1234' : 'test';
  if (interrupt === 'login') frame.document.body.innerHTML = '<input type="password">';
  if (interrupt === 'frame') frame.document = parseHTML('<html><body></body></html>').document;
  if (interrupt === 'navigate') context.location.href += '?page=home';
  if (interrupt === 'hide') window.dispatchEvent(new Event('pagehide'));
  const poll = () => window.__mbgConnectorRead?.take(id) ?? 'null';
  let reply = poll();
  for (let i = 0; i < 30 && reply === 'pending'; i++) {
    if (cancel) window.__mbgConnectorRead.cancel('test');
    await new Promise(resolve => setImmediate(resolve));
    reply = poll();
  }
  let payload = '';
  while (JSON.parse(reply)?.messageChunk) {
    payload += JSON.parse(reply).messageChunk;
    if (interrupt === 'chunk') context.document.body.innerHTML = '<input type="password">';
    reply = poll();
  }
  if (interrupt === 'chunk') assert.ok(payload.length > 0);
  const result = JSON.parse(payload && reply !== 'null' ? payload + JSON.parse(reply).messageEnd : reply);
  assert.equal(window.__mbgConnectorRead, undefined);
  assert.ok(!JSON.stringify(result).includes('PRIVATE'));
  let downloaded='';
  if (result?.files?.length) {
    try {
      assert.deepEqual(result.files,[{name:'授業資料.txt',format:'txt',handle:'1234-0'}]);
      assert.equal(result.content,undefined);
      assert.equal(vm.runInNewContext(noticeReads.fileGet,context),'pending');
      await new Promise(resolve=>setImmediate(resolve));
      assert.deepEqual(calls,['GET KJW0001100-flow','GET displayMidoku']);
      if(response==='cancel') window.__mbgConnectorRead.cancel('5678');
      else {
        if(response==='editing') context.document.body.innerHTML='<form id="enqueteAnsewerInputForm"></form>';
        assert.equal(window.__mbgConnectorRead.take('5678'),'pending');
      }
      await new Promise(resolve=>setImmediate(resolve));
      let part = JSON.parse(window.__mbgConnectorRead?.take('5678') ?? 'null');
      while (part?.chunk) {
        downloaded+=part.chunk;
        part=JSON.parse(window.__mbgConnectorRead.take('5678'));
      }
      if (response==='text') assert.equal(part?.complete,true);
      else if (response==='large') assert.equal(part?.tooLarge,true);
      else assert.equal(part,null);
    } finally { window.__mbgConnectorFiles?.clear(); }
  }
  return { calls, result, downloaded };
}
async function checkConnectorReads() {
  const onlyList = ['GET ENW3411100-flow'];
  assert.deepEqual((await read(reference, pendingList, submission)).calls, onlyList);
  const openedReport = await read(pendingRequest, pendingList, submission);
  assert.deepEqual(openedReport.calls, [...onlyList, 'POST answer']);
  assert.deepEqual(openedReport.result, heading);
  for (const page of [
    pendingList.replace('未提出','一時保存'), pendingList.replace('未提出','提出済'),
    pendingList.replace('レポート','小テスト'), pendingList.replace('レポート','アンケート'),
    pendingList.replace('1234567','1234568'), pendingList.replace("'01'", "'02'"),
    pendingList.replace('2026/12/23', '2026/12/24'), pendingList.replace('演習','別の課題'),
    pendingList.replace('value="提出"', 'value="再提出"'), pendingList.replace('value="提出"', 'disabled value="提出"'),
    pendingList.replace('value="提出"', 'style="display:none" value="提出"'),
    pendingList.replace("'answer'","'delete'"), pendingList.replace(');', ');other();'),
    pendingList.replace(endpoint,'https://outside.example/'), pendingList.replace('method="post"','method="get"'),
    pendingList.replace('name="seqNo"','name="anotherField"'),
    pendingList.replace('</tr></table>', '</tr>' + reportRow + '</table>'),
    pendingList.replace('value="提出"', 'value="提出" formaction="https://outside.example/"'),
    reportList,
  ]) {
    const result = await read(pendingRequest, page, submission);
    assert.deepEqual(result.calls, onlyList);
    assert.equal(result.result, null);
  }
  for (const page of [submission, referencePage]) {
    assert.deepEqual((await read(pendingRequest,pendingList,submission,page)).calls, []);
  }
  for (const page of [submission.replace('演習','別の課題'), submission.replace('123A4567','260AA123'),
    submission.replace('レポート 提出','小テスト 提出'), submission.replace('見出し','解答欄'),
    submission.replace('問いに解答する','<span class="answer">PRIVATE</span>'), referencePage, dated(submission)]) {
    assert.equal((await read(pendingRequest,pendingList,page)).result?.content, undefined);
  }
  for (const interrupt of ['login','frame','navigate','hide']) {
    const lost = await read(pendingRequest,pendingList,submission,'<iframe></iframe>',s=>s,false,'text',undefined,interrupt);
    assert.deepEqual(lost.calls, onlyList);
  }
  assert.deepEqual((await read(pendingRequest,pendingList,submission,'',s=>s,true)).calls,onlyList);
  for (const opened of [submission, referencePage, namedReference]) {
    const blocked = await read(reference, reportList, referencePage, opened);
    assert.deepEqual(blocked.calls, []);
    assert.equal(blocked.result, null);
  }
  for (const editable of [submission, referencePage.replace('<p>', '<input type="text"><p>'),
    referencePage.replace('<p>', '<div contenteditable></div><p>')]) {
    const unexpectedInput = await read(reference, reportList, editable);
    assert.deepEqual(unexpectedInput.calls, ['GET ENW3411100-flow','POST refer']);
    assert.deepEqual(unexpectedInput.result, { stop: true });
  }
  const valid = await read(reference);
  assert.deepEqual(valid.calls, ['GET ENW3411100-flow','POST refer']);
  assert.equal(valid.result?.content, '問いに解答する\n根拠を書く');
  assert.deepEqual((await read(reference, reportList, namedReference)).result, heading);
  const datedList = reportList.replace('2026/12/23', period);
  const datedRequest = reference.replace('"2026/12/23"', JSON.stringify(period));
  assert.deepEqual((await read(datedRequest, datedList, dated(referencePage))).result, { ...heading, period });
  const wrongDate = dated(referencePage).replace('12/23', '12/24');
  assert.equal((await read(datedRequest, datedList, wrongDate)).result, null);
  const changed = await read(reference, reportList.replace('2026/12/23', '2026/12/25'), referencePage);
  assert.deepEqual(changed.calls, ['GET ENW3411100-flow']);
  assert.equal(changed.result, null);
  for (const code of ['260DA201', '260ABC123']) {
    const request = reference.replace('"123A4567"', JSON.stringify(code));
    const matchingList = reportList.replaceAll('123A4567', code);
    const page = referencePage.replace('123A4567', code);
    const confirmed = await read(request, matchingList, page);
    assert.deepEqual(confirmed.calls, ['GET ENW3411100-flow','POST refer']);
    assert.deepEqual(confirmed.result, { ...heading, code });
    for (const mismatch of [reportList.replace('123A4567', code), reportList.replace(action, action.replace('123A4567', code))]) {
      const rejected = await read(request, mismatch, page);
      assert.deepEqual(rejected.calls, ['GET ENW3411100-flow']);
      assert.equal(rejected.result, null);
    }
    assert.equal((await read(request, matchingList, referencePage)).result, null);
  }
  for (const code of ['260DA20', '260DA201XX', '260da201', '260DA201-1']) {
    const rejected = await read(reference.replace('"123A4567"', JSON.stringify(code)));
    assert.deepEqual(rejected.calls, []);
    assert.equal(rejected.result, null);
  }
  for (const unsafe of [
    reportList.replace('refer','answer'), reportList.replace('refer','delete'),
    reportList.replace('確認','提出'), reportList.replace('レポート','小テスト'),
    reportList.replace(endpoint,'https://outside.example/'), reportList.replace('method="post"','method="get"'),
    reportList.replace("'refer'", "'referX'"), reportList.replace(');', ');doMore();'),
    reportList.replace(reportRow,reportRow + reportRow),
    reportList.replace(reportRow, reportRow + reportRow.replace('2026/12/23', '')),
    reportList.replace('value="確認"', 'value="確認" style="display:none"'),
    reportList.replace('<tr><td>', '<tr class="d-none"><td>'),
    reportList.replace('name="seqNo"', 'name="_eventId_answer"'),
  ]) {
    const res = await read(reference, unsafe);
    assert.deepEqual(res.calls, ['GET ENW3411100-flow']);
    assert.equal(res.result, null);
  }
  for (const page of [referencePage.replace('演習','同名の別科目'), referencePage.replace('123A4567','111B2222'),
    referencePage.replace('問いに解答する','<span class="secret">PRIVATE</span>')]) {
    assert.equal((await read(reference,reportList,page)).result, null);
  }
  assert.deepEqual((await read(reference,reportList,'<input type="password">')).result, { stop: true });
  const { currentRead, unopened, confirmed, listUnread } = noticeReads;
  const opened = (calls: string[]) => calls.filter(s => /confirm|displayMidoku/.test(s));
  const get = (s: string, change = (x: string) => x, page = noticeDetail) =>
    read(s,reportList,page,'',change);
  const message = await get(currentRead);
  assert.deepEqual(message.calls,['GET KJW0001100-flow','GET displayJugyo','GET confirm']);
  assert.equal(message.result?.content,'持ち物\n資料\n［学情の内部リンクを省略］');
  assert.equal(message.result?.attachmentCount,1);
  assert.equal(message.result?.courseCode,'123A4567');
  assert.equal(message.result?.course,'演習');
  const badge = noticeDetail.replace('>既読<','><span>お知らせ</span>既読<');
  assert.equal((await get(currentRead,s=>s,badge)).result?.content,message.result.content);
  assert.equal((await get(currentRead,s=>s,badge.replace('既読','既読追記'))).result,null);
  // A matching title alone cannot override a different ID supplied by a redirect.
  for (const requested of [currentRead, confirmed]) {
    const different = await read(requested, reportList, noticeDetail, '', s => s, false, 'redirectedNotice');
    assert.equal(opened(different.calls).length, 1);
    assert.equal(different.result, null);
  }
  const subject = 'ページの有効期限が過ぎていますと表示される場合';
  const legitimate = await get(currentRead.replace('"既読"', JSON.stringify(subject)),
    s => s.replace('既読', subject), noticeDetail.replace('既読', subject));
  assert.equal(legitimate.result?.content, message.result.content);
  const listing = await get(listUnread);
  assert.deepEqual(listing.calls,['GET KJW0001100-flow']);
  assert.equal(listing.result?.items[0].id,'1/2/2');
  assert.equal(listing.result?.complete,true);
  const batch = (start: number, count: number, total: number) =>
    '未読一覧 未読が' + total + '件あります。' + unreadPage.split('<tr><td>')[0] +
    Array.from({length: count}, (_, i) => unreadPage.match(/<tr><td>.*?<\/tr>/)![0]
      .replace('seqNo=2', 'seqNo=' + (start + i))).join('') + '</table>';
  for (const size of [60, 61, 120, 501]) {
    const full = (await get(listUnread, () => batch(1, size, size))).result;
    assert.equal(full.items.length, size);
    assert.equal(full.items.at(-1).id, '1/2/' + size);
    assert.equal(full.complete, true);
  }
  // The connector must not import the notification scanner's standalone
  // genre links. A heading-only request returns no internal IDs or URLs.
  const heads = async (html: string) => {
    const result = await get(noticeReads.headings, () => '連絡通知 未読一覧 ' + html);
    assert.deepEqual(result.calls, ['GET KJW0001100-flow']);
    return result.result;
  };
  const otherTable = '<table><tr><td>2026/12/25</td><td><a href="/other">PRIVATE</a></td><td>備考</td></tr></table>';
  assert.deepEqual(await heads(unreadPage + otherTable), {
    status: 'ok', complete: true, items: [{ title: '既読', postedAt: '2026/12/24' }],
  });
  const phone = (event: string) => '<table class="bgnone"><tr><td></td><td>' +
    '<div class="button" onclick="location.href=\'?_eventId=' + event +
    '&keijitype=1&genrecd=2&seqNo=2\'"><p>2026/12/24 休講</p></div></td></tr></table>';
  assert.equal(await heads(phone('confirm')), null);
  assert.deepEqual(await heads(phone('displayMidoku')), {
    status: 'ok', complete: false, items: [{ title: '2026/12/24 休講', postedAt: '' }],
  });
  const unread = async (html: string) => {
    const response = await get(listUnread, () => '連絡通知 未読一覧 ' + html);
    assert.deepEqual(response.calls, ['GET KJW0001100-flow']);
    return response.result;
  };
  const mismatch = await unread('未読が2件あります。' + unreadPage);
  assert.deepEqual(mismatch?.items, listing.result.items);
  assert.equal(mismatch?.complete, false);
  const duplicate = await unread('未読が2件あります。' +
    unreadPage.replace('</table>', unreadPage.slice(unreadPage.indexOf('<tr><td>'))));
  assert.deepEqual(duplicate?.items, listing.result.items);
  assert.equal(duplicate?.complete, false);
  const badDate = unreadPage.replace('2026/12/24', '2026/02/30');
  assert.deepEqual(await heads(badDate), {
    status: 'ok', complete: false, items: [{ title: '既読', postedAt: '' }],
  });
  const otherAction = '<a href="?_flowExecutionKey=FIXTURE_KEY&_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=2">別件</a>';
  assert.deepEqual(opened((await get(confirmed, s => s + otherAction)).calls), []);
  const extraButton = '<a href="#" onclick="location.href=\'?_eventId=displayMidoku&keijitype=1&genrecd=2&seqNo=2\'">別件</a>';
  assert.deepEqual(opened((await get(confirmed, s => s + extraButton)).calls), []);
  assert.deepEqual(opened((await get(confirmed, s => s + otherAction.replace('seqNo=2','seqNo=8'))).calls),
    ['GET displayMidoku']);
  assert.deepEqual(opened((await get(confirmed, s => s.replace('<td><a', '<td hidden><a'))).calls), []);
  const twin = unreadPage.slice(unreadPage.indexOf('<tr><td>'));
  for (const [duplicateId, expected] of [[true, []], [false, ['GET displayMidoku']]] as const) {
    const extra = duplicateId ? twin : twin.replace('seqNo=2', 'seqNo=3');
    assert.deepEqual(opened((await get(confirmed, s => s.replace('</table>', extra))).calls), expected);
  }
  const emptyTable = unreadPage.split('<tr><td>')[0] + '</table>';
  for (const table of ['', emptyTable]) {
    assert.equal(await unread('既読0件' + table), null);
    assert.equal(await unread('返信未読が0件あります。' + table), null);
    assert.equal(await unread('<script>const empty = "未読が0件";</script>' + table), null);
    assert.equal(await unread('0件 未読が2件あります。' + table), null);
    assert.equal(await unread('未読が2件あります。既読0件' + table), null);
    assert.deepEqual(await unread('未読が0件あります。' + table), { status: 'ok', complete: true, items: [] });
    assert.equal(await unread('0件' + table + '<a href="?seqNo=7">不明</a>'), null);
    assert.equal(await unread('0件' + table + '<a href="#">次へ</a>'), null);
  }
  assert.deepEqual((await get(unopened)).calls,[]);
  assert.deepEqual((await get(confirmed.replace('"openUnread":true', '"openUnread":"true"'))).calls, []);
  assert.deepEqual((await get(confirmed.replace('"source":"unread"', '"source":"displayJugyo"'))).calls, []);
  assert.deepEqual((await get(confirmed)).calls,['GET KJW0001100-flow','GET displayMidoku']);
  const aborted = await read(confirmed,reportList,noticeDetail,'',s => s,true);
  assert.deepEqual(opened(aborted.calls),[]);
  assert.deepEqual((await read(currentRead,reportList,noticeDetail,submission)).calls,[]);
  for (const change of [
    (s:string) => s.replace('>-<','>○<'), (s:string) => s.replace('>-<','>?<'),
    (s:string) => s.replace('seqNo=2','seqNo=8'), (s:string) => s.replace('>既読<','>別の連絡<'),
    (s:string) => s.replaceAll('confirm','download'), (s:string) => s.replaceAll('confirm','confirm&extra=1'),
    (s:string) => s.replaceAll('href="?','href="https://outside.example/?'),
    (s:string) => s.replaceAll('seqNo=2','seqNo=2&seqNo=3'),
  ]) assert.deepEqual(opened((await get(currentRead,change)).calls),[]);
  assert.deepEqual(opened((await get(confirmed,s=>s.replace('seqNo=2','seqNo=3'))).calls),[]);
  for (const page of [noticeDetail.replace('既読','別の連絡'),
                      noticeDetail + '<div class="keiji-naiyo">PRIVATE</div>',
                      noticeDetail.replace('持ち物','文'.repeat(10001))]) {
    const rejected = await get(currentRead, s=>s, page);
    assert.deepEqual(opened(rejected.calls),['GET confirm']);
    assert.equal(rejected.result,null);
  }
  const expiredDetail = await get(currentRead, s=>s, '<input type=password>');
  assert.deepEqual(opened(expiredDetail.calls), ['GET confirm']);
  assert.deepEqual(expiredDetail.result, { stop: true });
  const fileLink='<a href="?_flowExecutionKey=FIXTURE_KEY&_eventId=download&keijitype=1&genrecd=2&seqNo=2&index=0">授業資料.txt</a>';
  const field='<table class="keiji-normal"><tr><th>添付ファイル</th></tr><tr><td>'+fileLink+'</td></tr></table>';
  const withFile=noticeDetail+field;
  const mobileDetail = '<div id="main-portlet-body"><ul class="campussmart-list">' +
    '<li class="header">表題</li><li>既読</li><li class="header">内容</li><li>持ち物<br>資料</li>' +
    '<li class="header">添付ファイル</li><li>' + fileLink + '</li>' +
    '<li class="header">掲載日時</li><li>2026/12/24 12:30:00</li></ul></div>';
  const mobileBody = await get(confirmed, s => s, mobileDetail);
  assert.equal(mobileBody.result?.content, '持ち物\n資料');
  assert.equal(mobileBody.result?.attachmentCount, 1);
  assert.equal((await get(noticeReads.fileList, s => s, mobileDetail)).result.files.length, 1);
  const timed = confirmed.replace('"2026/12/24"', '"2026/12/24 12:30:00"');
  const phoneRow = phone('displayMidoku').replace('2026/12/24 休講', '既読')
    .replace('?_eventId=', '?_flowExecutionKey=FIXTURE_KEY&_eventId=')
    .replace('<td></td>', '<td><table><tr><td>2026/12</td></tr><tr><td><b>24</b><br> 12:30:00</td></tr></table></td>');
  const timedList = () => '連絡通知 未読一覧 ' + phoneRow;
  assert.deepEqual(await heads(phoneRow), {
    status: 'ok', complete: true, items: [{ title: '既読', postedAt: '2026/12/24 12:30:00' }],
  });
  assert.deepEqual(opened((await get(timed, () => timedList().replace('<p>', '<p hidden>'))).calls), []);
  assert.deepEqual(opened((await get(timed, () => timedList() + phoneRow)).calls), []);
  assert.equal((await get(timed, timedList, mobileDetail)).result?.content, '持ち物\n資料');
  assert.equal((await get(timed, timedList, mobileDetail.replace('12:30', '12:45'))).result, null);
  const hiddenText = withFile.replace('演習','演習<span hidden>PRIVATE</span>')
    .replace('授業資料.txt','<span hidden>PRIVATE</span>授業資料.txt');
  assert.equal((await get(confirmed, s => s, hiddenText)).result.course, '演習');
  assert.equal((await get(noticeReads.fileList, s => s, hiddenText)).result.files.length, 1);
  for (const wrong of [
    mobileDetail.replace('<li>持ち物<br>資料</li>', ''),
    mobileDetail.replace('2026/12/24', '2026/12/23'),
    mobileDetail + '<div class="keiji-naiyo">別の連絡</div>',
    '<div style="display:none">' + noticeDetail + '</div>',
    noticeDetail.replace('>既読<','>既読<span>訂正版</span><'),
    withFile.replace('seqNo=2','seqNo=7'),
  ]) assert.equal((await get(confirmed, s => s, wrong)).result, null);
  const cells = '<table><tr><td>12月5日</td><td>101号室</td></tr></table>';
  assert.equal((await get(confirmed, s => s, noticeDetail.replace('持ち物', cells))).result.content
    .split('\n')[0], '12月5日 101号室');
  for (const unrelated of [
    '<span hidden>' + fileLink.replace('seqNo=2','seqNo=7') + '</span>',
    fileLink.replace('href="?','href="https://[invalid/?'),
    fileLink.replace('href="?','href="https://outside.example/?'),
  ]) {
    const page = withFile.replace(fileLink, fileLink + unrelated);
    const detail = await get(confirmed, s => s, page);
    assert.equal(detail.result?.content, message.result.content);
    assert.equal(detail.result?.attachmentCount, 1);
    assert.equal((await get(noticeReads.fileList, s => s, page)).result?.files.length, 1);
  }
  const sameIndex = withFile.replace(fileLink, fileLink + fileLink.replace('授業資料','別の資料'));
  assert.deepEqual((await get(noticeReads.fileList, s => s, sameIndex)).result?.files, []);
  assert.equal((await get(confirmed, s => s, sameIndex)).result?.attachmentCount, 1);
  const afterHidden = withFile.replace(fileLink, '<span hidden>' + fileLink.repeat(20) + '</span>' + fileLink);
  assert.equal((await get(noticeReads.fileList, s => s, afterHidden)).result?.files.length, 1);
  const hidden = '<div hidden>' + fileLink + '</div>' + fileLink.replace('<a ', '<a aria-hidden="true" ') +
    '<span style="display:none">' + fileLink + '</span><div class="d-none">' + fileLink + '</div>';
  const unsupported = fileLink.replace('授業資料.txt','図面.zip').replace('index=0','index=1');
  const visibleFiles = noticeDetail + field.replace(fileLink, fileLink + unsupported + hidden) + hidden;
  const counted = await get(confirmed, s => s, visibleFiles);
  assert.deepEqual(counted.calls, ['GET KJW0001100-flow','GET displayMidoku']);
  assert.equal(counted.result?.attachmentCount, 2);
  assert.equal(counted.result?.files, undefined);
  const selectable = await get(noticeReads.fileList, s => s, visibleFiles);
  assert.equal(selectable.result?.attachmentCount, 2);
  assert.equal(selectable.result?.files.length, 1);
  assert.equal((await get(currentRead, s => s, noticeDetail + hidden)).result?.attachmentCount, 1);
  const duplicateFields=withFile+field;
  assert.equal((await get(confirmed,s=>s,duplicateFields)).result?.content,message.result.content);
  const ambiguous=await get(noticeReads.fileList,s=>s,duplicateFields);
  assert.deepEqual(ambiguous.result?.files,[]);
  assert.equal(ambiguous.result?.attachmentCount, undefined);
  assert.deepEqual(ambiguous.calls,['GET KJW0001100-flow','GET displayMidoku']);
  assert.equal((await get(confirmed,s=>s,withFile)).result.files,undefined);
  for (const type of ['text','html','large','redirect']) {
    const item=await read(noticeReads.fileList,reportList,withFile,'',s=>s,false,type);
    assert.deepEqual(item.calls,['GET KJW0001100-flow','GET displayMidoku','GET download']);
    assert.equal(Buffer.from(item.downloaded,'base64').toString('utf8'),type==='text'?'文'.repeat(40000):'');
  }
  for (const type of ['cancel','editing']) {
    const item=await read(noticeReads.fileList,reportList,withFile,'',s=>s,false,type);
    assert.deepEqual(item.calls,['GET KJW0001100-flow','GET displayMidoku']);
    assert.equal(item.downloaded,'');
  }
  for (const invalid of [
      field.replace('href="?','href="https://outside.example/?'),field.replace('seqNo=2','seqNo=3'),
      field.replace('seqNo=2','seqNo=2&seqNo=2'), field.replace('index=0','index=0&other=1'),
      field.replace('添付ファイル','別欄'),field.replace('&index=0',''),
      field.replace('<a ','<a onclick="danger()" '),field.replace('<a ','<a hidden '),
      field.replace('download','submit'),field.replace('index=0','index=0&index=1'),
      field.replace('href="?','href="/campusweb/other.do?'),field.replace('index=0','index=0#section'),
      field.replace('href="?','href="https://name@gakujo.iess.niigata-u.ac.jp/campusweb/campussquare.do?'),
      '<form>'+field+'</form>',fileLink,'<div class="keiji-naiyo">'+field+'</div>',
  ]){
    const item=await get(noticeReads.fileList,s=>s,noticeDetail+invalid);
    assert.deepEqual(item.calls,['GET KJW0001100-flow','GET displayMidoku']);
    assert.ok(!item.result?.files?.length);
  }
  const result = await read(notices);
  assert.deepEqual(result.calls,['GET KJW0001100-flow','GET displayJugyo','GET KJW0001100-flow','GET displayOshirase']);
  assert.equal(result.result?.complete, false);
  assert.deepEqual(result.result?.items.map((m: any) => m.title), ['既読','告知']);
  // Both read tabs can show a notice. Repeated or conflicting rows inside
  // a single tab must not turn a partial result into a complete one.
  const tab = (html: string) => (s: string) => s.includes('displayJugyo') ? s : html;
  const header = noticePage('displayJugyo').split('<tr><td>')[0];
  const table = (...rows: string[]) => header + rows.join('') + '</table>';
  const seen = noticePage('displayJugyo').match(/<tr><td>.*?<\/tr>/g)![1];
  const numbered = (page: number) =>
    '<a href="?_flowExecutionKey=FIXTURE_KEY&_eventId_paging=next&_displayCount=100&_pageCount=' + page + '">次へ</a>';
  const offset = (start: number) =>
    '<a href="?_eventId=paging&_displayOffset=' + start + '">次へ</a>';
  const paged = (script: string, first: string, next: (p: URLSearchParams) => string, cancel = false) =>
    read(script, reportList, noticeDetail, '', html => html.includes('displayJugyo') &&
      (script === notices || script === currentRead) ? html : first, cancel, 'text', next);
  const many = await paged(listUnread, batch(1, 100, 601) + numbered(2), p => {
    assert.equal(p.get('_flowExecutionKey'), 'FIXTURE_KEY');
    assert.equal(p.get('_eventId_paging'), 'next');
    assert.equal(p.size, 4);
    const page = Number(p.get('_pageCount'));
    return batch((page - 1) * 100 + 1, page < 7 ? 100 : 1, 601) +
      (page < 7 ? numbered(page + 1) : '');
  });
  assert.equal(many.result.complete, true);
  assert.equal(many.result.items.length, 601);
  assert.equal(many.result.items.at(-1).id, '1/2/601');
  assert.deepEqual(many.calls, ['GET KJW0001100-flow', ...Array(6).fill('GET paging')]);
  const nextBatch = () => batch(2, 1, 2);
  const firstBatch = batch(1, 1, 2) + offset(1);
  // Upper and lower pagers may serialize the same parameters in a different order.
  const reordered = '<a href="?_pageCount=2&_eventId_paging=next&_displayCount=100&_flowExecutionKey=FIXTURE_KEY">次へ</a>';
  const repeated = await paged(listUnread, numbered(2) + batch(1, 1, 2) + reordered, nextBatch);
  assert.deepEqual(repeated.calls, ['GET KJW0001100-flow', 'GET paging']);
  assert.equal(repeated.result.complete, true);
  assert.deepEqual(repeated.result.items.map((item: any) => item.id), ['1/2/1', '1/2/2']);
  const headings = await paged(noticeReads.headings, firstBatch, nextBatch);
  assert.equal(headings.result.complete, true);
  assert.equal(headings.result.items.length, 2);
  assert.equal(headings.result.items[1].id, undefined);
  const mobilePage = (id: number) => '未読一覧 未読が2件あります。' + phone('displayMidoku')
    .replace('seqNo=2', 'seqNo=' + id + '&_flowExecutionKey=FIXTURE_KEY')
    .replace('<td></td>', '<td><table><tr><td>2026/12</td></tr><tr><td>10:00:00</td></tr></table><b>24</b></td>');
  const mobile = await paged(listUnread, mobilePage(1) + offset(1), () => mobilePage(2));
  assert.deepEqual(mobile.calls, ['GET KJW0001100-flow', 'GET paging']);
  assert.equal(mobile.result.complete, true);
  assert.equal(mobile.result.items.length, 2);
  const longHeading = '次へ📚'.repeat(60);
  const large = await paged(noticeReads.headings, batch(1, 300, 300).replaceAll('既読', longHeading), nextBatch);
  assert.equal(large.result.complete, true);
  assert.equal(large.result.items[299].title, longHeading);
  assert.deepEqual(large.calls, ['GET KJW0001100-flow']);
  assert.deepEqual(opened((await paged(unopened, firstBatch, nextBatch)).calls), []);
  assert.deepEqual((await paged(confirmed, firstBatch, nextBatch)).calls,
    ['GET KJW0001100-flow', 'GET paging', 'GET displayMidoku']);
  // A second page must still contain the exact notice the user confirmed.
  const flagged = (flag: string) => nextBatch()
    .replace('<th>表題', '<th>未読</th><th>表題').replace('<td><a', '<td>' + flag + '</td><td><a');
  assert.equal((await paged(confirmed, firstBatch, () => flagged('○'))).result.content, message.result.content);
  for (const changed of [
    flagged('-'), flagged('?'), flagged('<span class="d-none">○</span>'),
    nextBatch().replace('既読', '別の連絡'), nextBatch().replace('12/24', '12/25'),
    nextBatch().replace('genrecd=2', 'genrecd=3'), nextBatch().replace('keijitype=1', 'keijitype=3'),
    nextBatch() + extraButton,
  ]) {
    const stale = await paged(confirmed, firstBatch, () => changed);
    assert.deepEqual(stale.calls, ['GET KJW0001100-flow', 'GET paging']);
    assert.equal(stale.result, null);
  }
  assert.deepEqual((await paged(confirmed, firstBatch, nextBatch, true)).calls, ['GET KJW0001100-flow']);
  const readBatch = (page: number) => table(...Array.from({length: 100}, (_, i) =>
    seen.replace('seqNo=2', 'seqNo=' + ((page - 1) * 100 + i + 3)))) + numbered(page + 1);
  const firstRead = readBatch(1);
  const moreRead = () => table(seen);
  // Six hundred identically titled notices precede the one confirmed row.
  const rotated = (page: number) => readBatch(page).replaceAll('FIXTURE_KEY', 'PAGE_' + page);
  const freshDetail = await paged(currentRead, rotated(1), p => {
    const page = Number(p.get('_pageCount'));
    assert.deepEqual(Object.fromEntries(p), {
      _flowExecutionKey: 'PAGE_' + (page - 1), _eventId_paging: 'next', _displayCount: '100', _pageCount: String(page),
    });
    return page < 7 ? rotated(page) : moreRead() + numbered(8);
  });
  assert.deepEqual(freshDetail.calls, ['GET KJW0001100-flow', 'GET displayJugyo', ...Array(6).fill('GET paging'), 'GET confirm']);
  assert.equal(freshDetail.result.content, message.result.content);
  const samePage = await paged(currentRead, firstRead + reordered, moreRead);
  assert.deepEqual(samePage.calls, ['GET KJW0001100-flow', 'GET displayJugyo', 'GET paging', 'GET confirm']);
  assert.equal(samePage.result.content, message.result.content);
  const fullRead = await paged(notices, firstRead, moreRead);
  assert.deepEqual(fullRead.calls, ['GET KJW0001100-flow', 'GET displayJugyo', 'GET paging',
    'GET KJW0001100-flow', 'GET displayOshirase', 'GET paging']);
  assert.equal(fullRead.result.complete, true);
  assert.equal(fullRead.result.items.length, 101);
  const missing = await paged(notices, firstRead, () => '連絡通知 0件');
  assert.equal(missing.result.complete, false);
  assert.equal(missing.result.items.length, 100);
  for (const login of ['<input type="password">', '<input name="ninshoCode">', 'ページの有効期限が過ぎています。']) {
    const expired = await paged(notices, firstRead, () => login);
    assert.deepEqual(expired.calls, ['GET KJW0001100-flow', 'GET displayJugyo', 'GET paging']);
    assert.equal(expired.result, null);
    assert.equal((await paged(listUnread, firstBatch, () => login)).result, null);
    if (login.startsWith('<input')) {
      assert.deepEqual((await read(confirmed, reportList, noticeDetail, login)).calls, []);
    }
  }
  for (const interrupt of ['hide', 'login', 'frame', 'navigate']) {
    const interrupted = await read(confirmed, reportList, noticeDetail, '<iframe></iframe>',
      s => s, false, 'text', undefined, interrupt);
    assert.deepEqual(interrupted.calls, ['GET KJW0001100-flow'], interrupt);
    assert.deepEqual(interrupted.result, interrupt === 'hide' ? null : { stop: true });
  }
  const duringRoot = await read(currentRead, reportList, noticeDetail, '', s => s, false, 'text', undefined, 'loginAtRoot');
  assert.deepEqual(duringRoot.calls, ['GET KJW0001100-flow']);
  assert.deepEqual(duringRoot.result, { stop: true });
  const duringDetail = await read(confirmed, reportList, noticeDetail, '', s => s, false, 'text', undefined, 'loginAtDetail');
  assert.deepEqual(duringDetail.calls, ['GET KJW0001100-flow', 'GET displayMidoku']);
  assert.deepEqual(duringDetail.result, { stop: true });
  const interruptedList = await read(noticeReads.headings, reportList, noticeDetail, '',
    () => batch(1, 300, 300).replaceAll('既読', longHeading), false, 'text', undefined, 'chunk');
  assert.equal(interruptedList.result, null);
  assert.deepEqual((await paged(currentRead, firstRead, moreRead)).calls,
    ['GET KJW0001100-flow', 'GET displayJugyo', 'GET paging', 'GET confirm']);
  assert.deepEqual(opened((await paged(currentRead, firstRead, () => table(seen.replace('>-<', '>○<')))).calls), []);
  for (const bad of [
    offset(1).replace('paging', 'displayMidoku'), offset(1).replace('=1', '=1&seqNo=8'),
    numbered(2).replace('FIXTURE_KEY', 'other'), numbered(2).replace('?', 'https://outside.example/?'),
    numbered(2).replace('=2', '=2&_pageCount=2'), numbered(2).replace('=2', '=2&_eventId=confirm'),
    numbered(2).replace('=2', '=2#fragment'), numbered(3), offset(0), offset(1) + offset(2),
    numbered(2) + reordered.replace('=100', '=50'),
  ]) {
    const partial = await paged(listUnread, batch(1, 1, 1) + bad, nextBatch);
    assert.equal(partial.result.complete, false, bad);
    assert.deepEqual(partial.calls, ['GET KJW0001100-flow']);
  }
  for (const later of [
    firstBatch, batch(1, 1, 2) + offset(2), batch(2, 1, 3), nextBatch() + offset(1),
    '未読一覧 未読が0件あります。',
  ]) {
    const partial = await paged(listUnread, firstBatch, () => later);
    assert.equal(partial.result.complete, false);
    assert.deepEqual(partial.calls, ['GET KJW0001100-flow', 'GET paging']);
  }
  const conflictPage = await paged(notices, firstRead, () =>
    table(seen.replace('seqNo=2', 'seqNo=3').replace('>-<', '>○<')));
  assert.equal(conflictPage.result.complete, false);
  assert.equal(conflictPage.result.items.length, 99);
  const unseen = seen.replace('>-<', '>○<');
  const another = seen.replace('seqNo=2','seqNo=4').replace('既読','告知');
  const readTab = async (html: string) => (await get(notices, tab(html))).result;
  assert.equal((await readTab(table(seen, another))).complete, true);
  assert.equal((await readTab(table(seen, seen))).complete, false);
  assert.equal((await readTab(table(seen.replace('2026/12/24','')))).complete, false);
  for (const rows of [[unseen, seen], [seen, unseen], [seen, seen.replace('>-<','>?<')]]) {
    const partial = await readTab(table(...rows, another));
    assert.equal(partial.complete, false);
    assert.deepEqual(partial.items.map((m: any) => m.title), ['告知']);
    assert.deepEqual(opened((await get(currentRead, tab(table(...rows, another)))).calls), []);
  }
  const misplaced = table(seen).replace('<th>ジャンル</th><th>件名</th>', '<th>表題</th><th>ジャンル</th>');
  assert.deepEqual(opened((await get(currentRead, tab(misplaced))).calls), []);
  for (const flag of ['<td hidden>-</td>', '<td><span hidden>-</span></td>', '<td><span class="hidden">-</span></td>']) {
    const html = table(seen.replace('<td>-</td>', flag), another);
    assert.deepEqual(opened((await get(currentRead, tab(html))).calls), []);
  }
  for (const conflict of [unseen, seen.replace('>-<','>?<'), seen.replace('>連絡<','>別ジャンル<')]) {
    for (const pair of [[seen, conflict], [conflict, seen]]) {
      let i = 0;
      const across = await get(notices, s => s.includes('displayJugyo') ? s : table(pair[i++], another));
      assert.equal(across.result?.complete, false);
      assert.deepEqual(across.result?.items.map((m: any) => m.title), ['告知']);
    }
  }
  assert.deepEqual(await readTab('連絡通知 0件'), { status: 'ok', complete: true, items: [] });
  assert.equal(await readTab('連絡通知 未読一覧 未読が0件あります。'), null);
  assert.equal(await readTab('連絡通知 未読一覧 0件 全10件' + table()), null);
  assert.equal(await readTab('連絡通知 0件' + table() + '<a href="#">次へ</a>'), null);
}
checkConnectorReads().catch(error => { console.error(error); process.exitCode = 1; });
