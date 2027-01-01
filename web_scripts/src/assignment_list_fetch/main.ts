import { readAssignmentRows } from '../shared/assignment_rows.js';
import { pendingReportAction } from '../shared/pending_report.js';
import { inlineInstructions, visibleReferenceButton } from '../report_instructions/fields.js';

declare const __mbgConfig: { instructions: boolean };

function isListPaging(target: URL) {
  const params = target.searchParams;
  if (target.origin !== location.origin || target.username || target.password ||
      target.pathname.replace(/;jsessionid=[^;/]*/gi, '') !== '/campusweb/campussquare.do' ||
      params.getAll('_eventId').length !== 1 || params.get('_eventId') !== 'paging') return false;
  let otherAction = false;
  params.forEach((_, name) => {
    if (name.startsWith('_eventId_') || name === 'seqNo') otherAction = true;
  });
  return !otherAction;
}

function assignmentListFetch() {
  try {
    const instructions = __mbgConfig.instructions === true &&
      location.origin === 'https://gakujo.iess.niigata-u.ac.jp';
    const details: {index: number; content: string}[] = [];
    const references: number[] = [];
    const pendingReports: {index: number; id: string}[] = [];
    let totalLength = 0;
    var base = location.origin + '/campusweb/campussquare.do';
    var url = '/campusweb/campussquare.do?_flowId=ENW3411100-flow';
    var rows: ReturnType<typeof readAssignmentRows> = [];
    const seenRows = new Map<string, {page: number; status: string}>();
    var visited = new Set();
    var total = -1;
    var complete = false;
    var expanded = false;
    for (var page = 0; page < 10 && url && !visited.has(url); page += 1) {
      visited.add(url);
      var xhr = new XMLHttpRequest();
      try {
        xhr.open('GET', url, false);
        xhr.send(null);
      } catch (error) {
        if (!page) throw error;
        break;
      }
      if (xhr.status < 200 || xhr.status >= 400) {
        if (!page) return JSON.stringify({status: 'error', rows: []});
        break;
      }
      var doc = new DOMParser().parseFromString(xhr.responseText, 'text/html');
      var form = doc.querySelector('#enqListForm');
      if (!form) {
        if (!page) return JSON.stringify({status: 'missing', rows: []});
        break;
      }
      // Titles and other row content can contain both counts and paging labels.
      var countForm = form.cloneNode(true) as Element;
      var table = countForm.querySelector<HTMLTableElement>('table:nth-of-type(2)');
      if (table) Array.from(table.rows).slice(1).forEach(function(row) { row.remove(); });
      countForm.querySelectorAll('ul.campussmart-list span.h3').forEach(function(title) {
        var row = title.closest('tr') || title.closest('td') || title.parentElement;
        if (row) row.remove();
      });
      countForm.querySelectorAll('select[name="_displayCount"]').forEach(select => select.remove());
      var countText = String(countForm.textContent || '');
      var count = countText.match(/[0-9]+\s*[～〜~]\s*[0-9]+\s*\/\s*([0-9]+)\s*件/) ||
        countText.match(/([0-9]+)\s*件(?!\s*表示)/);
      const pageTotal = count ? parseInt(count[1]!, 10) : -1;
      if (total < 0) total = pageTotal;
      const sources: Element[] | undefined = instructions ? [] : undefined;
      let skippedRow = false;
      var pageRows = readAssignmentRows(doc, sources, () => { skippedRow = true; });
      var previousLength = rows.length;
      pageRows.forEach(function(row, index) {
        // Re-reading the same row with a changed status cannot fill a missing slot.
        const key = JSON.stringify([row.kind, row.title, row.code, row.course, row.period]);
        const previous = seenRows.get(key);
        seenRows.set(key, {page, status: row.status});
        if (!previous) {
          if (sources && row.kind === 'レポート' && details.length < 200) {
            const button = !page && sources[index]?.querySelector<HTMLInputElement>(
              'input[type=button][value="確認"][onclick*="callEnqInfoSearch"]');
            if (button && visibleReferenceButton(button)) references.push(rows.length);
            const pending = !page && pendingReportAction(row, sources[index]);
            if (pending) pendingReports.push({ index: rows.length, id: pending.id });
            try {
              const body = inlineInstructions(sources[index]);
              if (body && totalLength + body.length <= 200000) {
                details.push({ index: rows.length, content: body });
                totalLength += body.length;
              }
            } catch (_) {
              // A malformed optional field cannot invalidate a deadline.
            }
          }
          rows.push(row);
        } else if (previous.page === page || previous.status !== row.status) {
          skippedRow = true;
        }
      });
      // A later page may omit the count, but cannot revise an earlier total.
      if (skippedRow || (pageTotal >= 0 && pageTotal !== total)) break;
      if (total >= 0 && rows.length === total) {
        complete = true;
        break;
      }
      if (page && rows.length === previousLength) break;
      var next = '';
      var pagingLabel = /次へ|前へ/.test(countText);
      var controls = countForm.querySelectorAll<HTMLInputElement>('a, button, input[type="submit"], input[type="button"]');
      for (var c = 0; c < controls.length; c += 1) {
        var control = controls[c];
        var label = String(control.textContent || control.value || '');
        if (/次へ|前へ/.test(label)) pagingLabel = true;
        if (!/次へ/.test(label) || control.disabled ||
            control.getAttribute('aria-disabled') === 'true') continue;
        var href = control.getAttribute('href') || '';
        var onclick = control.getAttribute('onclick') || '';
        let target = (onclick || href).match(/['"]([^'"]*[?&]_eventId=[^'"]+)['"]/)?.[1];
        if (!target && href && !/^(?:javascript:|#)/i.test(href)) target = href;
        if (target) {
          var candidate = new URL(target.replace(/&amp;/g, '&'), base);
          if (isListPaging(candidate)) {
            next = candidate.href;
            break;
          }
        }
      }
      var displayCount = form.querySelector<HTMLSelectElement & HTMLInputElement>('select[name="_displayCount"], input[name="_displayCount"]');
      var paging = pagingLabel ||
        form.querySelector('[onclick*="paging"], [href*="paging"]') || displayCount;
      if (!next && !expanded && displayCount) {
        const target = new URL(form.getAttribute('action') || url, base);
        var hidden = form.querySelectorAll<HTMLInputElement>('input[type="hidden"]');
        for (var h = 0; h < hidden.length; h += 1) {
          if (hidden[h].name === '_flowExecutionKey') target.searchParams.set(hidden[h].name, hidden[h].value);
        }
        var sizes = Array.from(displayCount.options || [])
          .map(function(option) { return parseInt(option.value, 10); })
          .filter(function(size) { return size > pageRows.length && size <= 500; });
        var size = displayCount.options ? Math.max.apply(null, sizes) : 500;
        target.searchParams.set('_eventId', 'paging');
        target.searchParams.set('_displayCount', String(size));
        if (target.searchParams.get('_flowExecutionKey') && size > pageRows.length && isListPaging(target)) {
          next = target.href;
          expanded = true;
        }
      }
      // Without a count, only a smartphone list without paging is complete.
      if (!page && total < 0 && !next && !paging && form.querySelector('ul.campussmart-list')) {
        total = rows.length;
        complete = true;
      }
      url = next;
    }
    return JSON.stringify({
      status: 'ok',
      total: complete ? total : -1,
      rows: rows,
      ...(instructions && complete ? {details, references} : {}),
      ...(complete && pendingReports.length ? {pendingReports} : {})
    });
  } catch (e) {
    return JSON.stringify({status: 'error', rows: []});
  }
}
__mbgEntryResult = assignmentListFetch();
