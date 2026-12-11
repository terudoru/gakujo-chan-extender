import { watchPage } from '../shared/page_watch.js';
import { mainFrameDocument } from '../shared/main_frame_document.js';
import { injectedButton } from '../shared/design.js';
declare const __mbgConfig: { initialSort?: string };
function reportSorter() {
  var version = 8;
  var pendingButtonId = 'mbg-report-pending-button';
  var mobileButtonId = 'mbg-report-mobile-pending-button';
  function normalizeInitialSort(value: unknown) {
    return value === 'original' || value === 'title' || value === 'courseNumber' ||
      value === 'pending' ? value : 'deadline';
  }
  var initialSort = normalizeInitialSort(typeof __mbgConfig === 'object' && __mbgConfig ? __mbgConfig.initialSort : undefined);
  if (window.__MBG_REPORT_SORTER_VERSION === version) {
    if (window.__MBG_REPORT_SORTER_UPDATE) {
      window.__MBG_REPORT_SORTER_UPDATE(initialSort);
    }
    return;
  }
  window.__MBG_REPORT_SORTER_VERSION = version;
  var sortedTables = new WeakMap<HTMLTableElement, HTMLTableRowElement[]>();
  var manualSort = new WeakMap<HTMLTableElement, {kind: string; descending: boolean}>();
  var descending = false;

  function reportTable() {
    var doc = mainFrameDocument() || document;
    return doc.querySelector<HTMLTableElement>('#enqListForm table:nth-of-type(2)') ||
      document.querySelector<HTMLTableElement>('#enqListForm table:nth-of-type(2)');
  }

  function textOf(element: HTMLElement | null | undefined) {
    return (element && (element.innerText || element.textContent) || '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  function normalizeDateNumber(text: string, opening = false) {
    var normalized = (text || '').replace(/[０-９／：　]/g, function(character) {
      return character === '　' ? ' ' :
        String.fromCharCode(character.charCodeAt(0) - 0xFEE0);
    });
    var parts = normalized.split(/[～〜~]|\s+[-–]\s+/);
    var end = parts.pop() || '';
    // Parse Y/M/D and optional H:M explicitly so the comparable value is always
    // YYYYMMDDhhmm (12 digits), regardless of separators or trailing seconds.
    var pattern = /(\d{4})\D+(\d{1,2})\D+(\d{1,2})(?:\D+(\d{1,2})\D+(\d{1,2}))?/;
    var match: (string | number)[] | null = end.match(pattern);
    function dateNumber(value: (string | number)[], closing = true) {
      // UTC arithmetic normalizes 24:00 across days, months and years.
      var date = new Date(Date.UTC(+value[1], +value[2] - 1, +value[3],
        +(value[4] ?? (closing ? 23 : 0)), +(value[5] ?? (closing ? 59 : 0))));
      function pad(value: number) {
        return ('0' + value).slice(-2);
      }
      return Number(String(date.getUTCFullYear()) + pad(date.getUTCMonth() + 1) +
        pad(date.getUTCDate()) + pad(date.getUTCHours()) + pad(date.getUTCMinutes()));
    }
    if (opening) {
      var start = parts[0]?.match(pattern);
      return start ? dateNumber(start, false) : Infinity;
    }
    if (!match && parts.length) {
      var start = parts[0].match(pattern);
      var shortEnd = end.match(/^\s*(\d{1,2})\D+(\d{1,2})(?:\D+(\d{1,2})\D+(\d{1,2}))?/);
      if (start && shortEnd) {
        match = [shortEnd[0], start[1]].concat(shortEnd.slice(1));
        if (dateNumber(match) < dateNumber(start, false)) match[1] = +start[1] + 1;
      }
    }
    if (match) return dateNumber(match);
    return Infinity;
  }

  function statusRank(row: HTMLTableRowElement) {
    var text = textOf(row.cells[2]);
    if (/未提出|Not submitted/i.test(text)) {
      return 1;
    }
    if (/一時保存|Temporarily saved/i.test(text)) {
      return 2;
    }
    if (/提出済|Submitted/i.test(text)) {
      return 3;
    }
    return 9;
  }

  function deadlineValue(row: HTMLTableRowElement) {
    return normalizeDateNumber(textOf(row.cells[7]));
  }

  function japanNowValue() {
    var now = new Date(Date.now() + 9 * 60 * 60 * 1000);
    return Number(
      String(now.getUTCFullYear()) +
      String(now.getUTCMonth() + 1).padStart(2, '0') +
      String(now.getUTCDate()).padStart(2, '0') +
      String(now.getUTCHours()).padStart(2, '0') +
      String(now.getUTCMinutes()).padStart(2, '0')
    );
  }

  function isExpired(row: HTMLTableRowElement) {
    var deadline = deadlineValue(row);
    return deadline > 0 && deadline < japanNowValue();
  }

  function pendingOrder(status: string, period: string, now: number) {
    if (!/未提出|未回答|未解答|一時保存|not\s+(?:submitted|answered)|temporarily saved/i.test(status)) {
      return {rank: 2, time: Infinity, deadline: Infinity};
    }
    var deadline = normalizeDateNumber(period);
    if (deadline < now) return {rank: 3, time: Infinity, deadline: Infinity};
    var opening = normalizeDateNumber(period, true);
    if (Number.isFinite(opening) && opening > now) return {rank: 1, time: opening, deadline};
    return {rank: 0, time: deadline, deadline};
  }

  function comparePending(a: ReturnType<typeof pendingOrder>, b: ReturnType<typeof pendingOrder>) {
    return a.rank - b.rank || a.time - b.time || a.deadline - b.deadline || 0;
  }

  function sortPendingTable(table: HTMLTableElement) {
    var rows = bodyRows(table);
    var now = japanNowValue();
    var sorted = rows.map(row => ({
      row,
      order: pendingOrder(textOf(row.cells[2]), textOf(row.cells[7]), now)
    })).sort((a, b) => comparePending(a.order, b.order)).map(entry => entry.row);
    if (sorted.some((row, index) => row !== rows[index])) rewriteRows(table, sorted);
  }

  function sortPendingMobile(form: HTMLElement) {
    var now = japanNowValue();
    form.querySelectorAll('ul.campussmart-list').forEach(group => {
      var siblings = new Map<HTMLElement, {node: HTMLElement; order: ReturnType<typeof pendingOrder>}[]>();
      group.querySelectorAll('span.h3').forEach(title => {
        var item = title.closest('li');
        var node = item?.querySelectorAll('span.h3').length === 1 ? item : title.closest('tr');
        if (!node?.parentElement || !group.contains(node) ||
            node.matches('li.header') || node.querySelectorAll('span.h3').length !== 1) return;
        var text = textOf(title.closest('td') || node);
        var status = (text.match(/状態[：:]\s*(.+)$/) || [])[1] || '';
        var period = (text.match(/実施期間[：:]\s*(.+?)(?:\s*状態[：:]|$)/) || [])[1] || '';
        var entries = siblings.get(node.parentElement) || [];
        entries.push({node, order: pendingOrder(status, period, now)});
        siblings.set(node.parentElement, entries);
      });
      siblings.forEach(entries => {
        var sorted = entries.slice().sort((a, b) => comparePending(a.order, b.order));
        if (sorted.every((entry, index) => entry === entries[index])) return;
        // Keep headings and other portal content in their original slots.
        var slots = entries.map(({node}) => {
          var slot = form.ownerDocument.createComment('');
          node.before(slot);
          return slot;
        });
        slots.forEach((slot, index) => slot.replaceWith(sorted[index].node));
      });
    });
  }

  function updateMobile() {
    var doc = mainFrameDocument() || document;
    const form = doc.querySelector<HTMLElement>('#enqListForm');
    if (!form) return false;
    var button = form.querySelector<HTMLButtonElement>('#' + mobileButtonId);
    if (!form.querySelector('ul.campussmart-list span.h3')) {
      button?.remove();
      return false;
    }
    if (!button) {
      button = injectedButton(doc, '未提出優先');
      button.id = mobileButtonId;
      button.setAttribute('data-mbg-report-sorter-owned', 'true');
      button.addEventListener('click', () => sortPendingMobile(form));
      form.prepend(button);
    }
    if (initialSort === 'pending') sortPendingMobile(form);
    return true;
  }

  function bodyRows(table: HTMLTableElement) {
    return Array.prototype.slice.call(table.rows, 1) as HTMLTableRowElement[];
  }

  function rewriteRows(table: HTMLTableElement, rows: HTMLTableRowElement[]) {
    var parent = table.tBodies && table.tBodies.length ? table.tBodies[0] : table;
    for (var i = 0; i < rows.length; i += 1) {
      parent.appendChild(rows[i]);
    }
    colorTemporarySaved(table);
  }

  function colorTemporarySaved(table: HTMLTableElement) {
    var rows = bodyRows(table);
    for (var i = 0; i < rows.length; i += 1) {
      var cell = rows[i].cells[2];
      if (!cell) {
        continue;
      }
      if (/一時保存|Temporarily saved/i.test(textOf(cell))) {
        cell.style.color = 'blue';
      }
    }
  }

  function sortByDate() {
    var table = reportTable();
    if (!table) {
      return;
    }
    var rows = bodyRows(table);
    rows.sort(function(a, b) {
      return (descending ? -1 : 1) * (Number(isExpired(a)) - Number(isExpired(b)) ||
        statusRank(a) - statusRank(b) ||
        deadlineValue(a) - deadlineValue(b));
    });
    rewriteRows(table, rows);
  }

  function sortByNumber() {
    var table = reportTable();
    if (!table) {
      return;
    }
    var rows = bodyRows(table);
    rows.sort(function(a, b) {
      return (descending ? -1 : 1) * textOf(a.cells[3]).localeCompare(textOf(b.cells[3]), 'ja', {numeric: true});
    });
    rewriteRows(table, rows);
  }

  function sortByTitle() {
    var table = reportTable();
    if (!table) {
      return;
    }
    var rows = bodyRows(table);
    rows.sort(function(a, b) {
      return (descending ? -1 : 1) * textOf(a.cells[1]).localeCompare(textOf(b.cells[1]), 'ja');
    });
    rewriteRows(table, rows);
  }

  function addButton(id: string, label: string, handler: EventListener) {
    var target = document.getElementById('tabmenutable');
    if (!target || document.getElementById(id)) {
      return;
    }
    var button = injectedButton(document, label);
    button.id = id;
    button.setAttribute('data-mbg-report-sorter-owned', 'true');
    button.style.margin = '2px';
    button.addEventListener('click', event => {
      var table = reportTable();
      if (!table) return;
      var previous = manualSort.get(table);
      descending = previous?.kind === id ? !previous.descending : false;
      manualSort.set(table, {kind: id, descending: descending});
      handler.call(button, event);
    });
    target.appendChild(button);
  }

  function update(nextInitialSort?: string) {
    if (nextInitialSort !== undefined) initialSort = normalizeInitialSort(nextInitialSort);
    var table = reportTable();
    if (!table) {
      ['mbg-report-title-button', 'mbg-report-number-button', 'mbg-report-date-button', pendingButtonId]
        .forEach(function(id) {
          var button = document.getElementById(id);
          if (button && button.getAttribute('data-mbg-report-sorter-owned') === 'true') {
            button.remove();
          }
        });
      return updateMobile();
    }
    addButton('mbg-report-title-button', 'タイトル順', sortByTitle);
    addButton('mbg-report-number-button', '開講番号順', sortByNumber);
    addButton('mbg-report-date-button', '提出期間順', sortByDate);
    addButton(pendingButtonId, '未提出優先', () => {
      var currentTable = reportTable();
      if (currentTable) sortPendingTable(currentTable);
    });
    colorTemporarySaved(table);
    var rows = bodyRows(table);
    var previousRows = sortedTables.get(table);
    if (!previousRows || previousRows.length !== rows.length || rows.some(row => !previousRows!.includes(row))) {
      sortedTables.set(table, rows);
      manualSort.delete(table);
      descending = false;
      switch (initialSort) {
        case 'original': break;
        case 'title': sortByTitle(); break;
        case 'courseNumber': sortByNumber(); break;
        case 'pending': sortPendingTable(table); break;
        default: sortByDate();
      }
    }
    return true;
  }

  window.__MBG_REPORT_SORTER_UPDATE = update;
  update();
  window.clearInterval(window.__MBG_REPORT_SORTER_INTERVAL);
  if (window.__MBG_REPORT_SORTER_WATCH_DISPOSE) window.__MBG_REPORT_SORTER_WATCH_DISPOSE();
  window.__MBG_REPORT_SORTER_WATCH_DISPOSE = watchPage(window, update, { fallbackMs: 5000, legacyIntervalMs: 500 });
}

reportSorter();
