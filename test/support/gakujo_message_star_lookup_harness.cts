import type {} from 'node:vm';
const vm = require('node:vm');
const { DOMParser } = require('../../web_scripts/node_modules/linkedom');
const { scripts, scenario } = JSON.parse(require('node:fs').readFileSync(process.argv[2], 'utf8'));
const origin = 'https://gakujo.iess.niigata-u.ac.jp';
const endpoint = origin + '/campusweb/campussquare.do';
const requests: string[] = [];
const pages: number[][] = [];
const phone = scenario.startsWith('phone');
const target = 507762;
const rank = scenario === 'near' ? 137 : 1237;
const storage = new Map();

// Serve the requested slice, rotating the flow key on every response.
function list(p: URLSearchParams) {
  const key = 'key' + requests.length;
  const row = (seq: number, event = 'confirm', genre = 40) => {
    const href = '?_flowExecutionKey=' + key + '&_eventId=' + event +
      '&keijitype=1&genrecd=' + genre + '&seqNo=' + seq;
    return phone ? `<div class="button" onclick="location.href='${href}'"><p>表題 [新着]</p></div>` :
      `<a href="${href}">表題 [新着]</a>`;
  };
  if (p.has('_flowId')) {
    return row(target, 'displayMidoku', 41) +
      (scenario.endsWith('Unread') ? row(target, 'displayMidoku') : '');
  }
  const size = Number(p.get('_displayCount') || (scenario === 'full' ? 500 : 100));
  // Changing the size alone must not implicitly rewind a speculative jump.
  const offset = p.has('_pageCount') ? (Number(p.get('_pageCount')) - 1) * size :
    Number(p.get('_displayOffset') ?? pages.at(-1)?.[0] ?? 0);
  pages.push([offset, size]);
  const rows = Array.from({length: size}, (_, i) => {
    let index = offset + i;
    if (scenario === 'miss') {
      if (index === rank) index = 312;
      else if (index === 312) index = rank;
    }
    if (['unsorted', 'full', 'phoneSequential'].includes(scenario) && index < 2) index = 1 - index;
    // Gaps and either direction are possible even on an ordered page.
    const distance = (rank - index) * 5 + (index === rank || index % 3 === 0 ? 0 : 1);
    return row(target + (scenario === 'ascending' ? -distance : distance));
  });
  for (let start = offset + size; start < 1500; start += size) {
    const label = start === offset + size ? '次へ' : String(start / size + 1);
    const action = phone ? '_eventId_paging=next&_pageCount=' + (start / size + 1)
      : '_eventId=paging&_displayOffset=' + start;
    let href = '?_flowExecutionKey=' + key + '&' + action + '&_displayCount=' + size;
    if (scenario === 'unsafe' && start === 1200) href += '&_eventId=confirm&seqNo=123';
    if (scenario === 'unavailable' && start === 1200) continue;
    rows.push(phone ? `<button onclick="location.href='${href}'">${label}</button>` :
      `<a href="${href}">${label}</a>`);
  }
  return rows.join('');
}

class XHR {
  url: URL;
  status = 200;
  responseText = '';
  open(method: string, raw: string) { this.url = new URL(raw); }
  send() {
    const p = this.url.searchParams;
    requests.push(this.url.href);
    if (this.url.href.split('?')[0] !== endpoint || p.has('seqNo') ||
        (!p.has('_flowId') && p.get('_flowExecutionKey') !== 'key' + (requests.length - 1))) {
      this.status = 400;
      return;
    }
    this.responseText = '<html><head><title>連絡通知</title></head><body>' + list(p) + '</body></html>';
  }
}
const result = JSON.parse(vm.runInNewContext(scripts[0], {
  URL, DOMParser, location: {origin}, XMLHttpRequest: XHR,
  window: {top: {sessionStorage: {setItem: (k, v) => storage.set(k, v)}}},
}));
const remembered = JSON.parse(storage.get('__MBG_MESSAGE_STARS_OPEN_MESSAGE') || 'null');
process.stdout.write(JSON.stringify({result, requests, pages, remembered}));
