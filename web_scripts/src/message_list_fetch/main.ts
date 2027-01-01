import {
  matchesUnreadTotal, messageControls, messageDay, messageListText, messageTable,
  messageTarget, mobileMessage, unreadMessageTotal,
} from '../shared/message_list.js';
import { largerMessageListPage, nextMessageListPage } from '../shared/message_list_paging.js';

declare const __mbgExpandMessageList: boolean | undefined;
type Heading = {title: string; url: string; text: string; postedAt?: string};

function messageListFetch() {
  var expanded = typeof __mbgExpandMessageList !== 'undefined' && __mbgExpandMessageList;
  var complete = false;
  function result(status: string, items: Heading[]) {
    return JSON.stringify({status, items, complete});
  }

  function text(node: Element | null) {
    return String(node && ((node as HTMLElement).innerText || node.textContent) || '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  function fetchList(url: string) {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', url, false);
    xhr.send(null);
    if (xhr.status < 200 || xhr.status >= 400) throw new Error('http');
    var doc = new DOMParser().parseFromString(xhr.responseText, 'text/html');
    var body = messageListText(doc);
    var total = unreadMessageTotal(body);
    var desktop = messageTable(doc, '表題');
    var mobile = doc.querySelectorAll<HTMLElement>('div.button[onclick*="seqNo="]');
    var smartphone = !desktop && mobile.length > 0 && body.includes('連絡通知');
    var emptyMobile = total === 0 && body.includes('連絡通知') && body.includes('未読一覧');
    if (!String(doc.title || '').includes('連絡通知') && !smartphone && !emptyMobile) return null;
    return {doc, desktop, mobile, smartphone, total};
  }

  try {
    var base = location.origin + '/campusweb/';
    var endpoint = base + 'campussquare.do';
    var page = fetchList('/campusweb/campussquare.do?_flowId=KJW0001100-flow');
    if (!page) return result('missing', []);

    var items: Heading[] = [];
    var seen = new Set<string>();
    var replay = new Set<string>();
    var limit = expanded ? 500 : 60;
    var partial = false;
    var total = page.total;
    var rowsComplete = true;
    function add(id: string, item: Heading) {
      if (seen.has(id)) {
        // A larger page can repeat rows already seen on the first page.
        if (!replay.delete(id)) rowsComplete = false;
        return;
      }
      seen.add(id);
      items.push(item);
    }

    // A bounded scan keeps the synchronous WebView fetch short. Pagination
    // only reads the existing list, using the flow key from the last response.
    for (var index = 0; page && index < 4; index += 1) {
      var previousCount = items.length;
      // Track controls independently of row parsing and keyword deduplication.
      // A skipped row or an entry beyond the cap leaves its control behind.
      var unparsed = messageControls(page.doc);
      if (page.smartphone) {
        // Preserve standalone genre lists for notifications. Their confirm
        // actions cannot establish which notices are still unread.
        var unread = page.doc.querySelector('div.button[onclick*="_eventId=displayMidoku"]');
        if (!unread) rowsComplete = false;
        for (var m = 0; m < page.mobile.length && items.length < limit; m += 1) {
          var item = mobileMessage(page.mobile[m], endpoint);
          if (!item) continue;
          var action = messageTarget(item.url, endpoint, unread ? 'displayMidoku' : 'confirm');
          if (!action) continue;
          var heading: Heading = {title: item.title, url: item.url, text: item.text};
          // Suppress the connector's date fallback if text starts with the subject.
          if (messageDay(item.postedAt)) unparsed.delete(page.mobile[m]);
          else heading.postedAt = '';
          add(action.id, heading);
        }
      } else if (page.desktop) {
        var { table, labels, subjectIndex } = page.desktop;
        var dateIndex = labels.indexOf('掲載日時');
        var rows = table.querySelectorAll('tr');
        for (var i = 0; i < rows.length; i += 1) {
          if (rows[i].closest('table') !== table || rows[i].querySelector('th')) continue;
          var cells = rows[i].cells;
          // A row may itself be missing its link, even just past the cap.
          if (items.length >= limit) {
            rowsComplete = false;
            break;
          }
          var links = cells[subjectIndex]?.querySelectorAll('a[href]');
          var link = links?.length === 1 ? links[0] : null;
          var title = text(link);
          var target = link && messageTarget(link.getAttribute('href')!, endpoint, 'displayMidoku');
          var postedAt = text(cells[dateIndex]);
          if (cells.length !== labels.length || rows[i].querySelector('tr') ||
              !messageDay(postedAt) ||
              !link || !title || !target) {
            if (text(rows[i])) rowsComplete = false;
            continue;
          }
          unparsed.delete(link);
          add(target.id, {
            title,
            url: target.url.href,
            postedAt: dateIndex === 0 ? undefined : postedAt,
            // In a detached document, textContent does not separate cells.
            text: expanded
              ? Array.from(cells, text).filter(Boolean).join(' ')
              : text(rows[i])
          });
        }
      }
      if (unparsed.size) rowsComplete = false;

      if (!expanded || (total === 0 && !items.length)) {
        // Rows on later pages are unread too, only not listed here.
        complete = nextMessageListPage(page.doc, base) === '';
        break;
      }
      if (items.length >= limit || index === 3 ||
          location.origin !== 'https://gakujo.iess.niigata-u.ac.jp') break;
      if (items.length === previousCount && index > 0) break;
      try {
        var larger = index === 0 ? largerMessageListPage(page.doc, base) : null;
        replay = larger ? new Set(seen) : new Set();
        var next = larger?.url || nextMessageListPage(page.doc, base);
        if (!next) {
          complete = next === '';
          break;
        }
        page = fetchList(next);
        if (!page) partial = true;
      } catch (_) {
        partial = true;
        break;
      }
    }

    // Only an explicit unread count can distinguish an empty list from an
    // unrecognized page. A partial list still supplies usable headings.
    complete = complete && rowsComplete && matchesUnreadTotal(total, items.length);
    if (!items.length && !complete) return result('missing', []);
    return result(partial ? 'partial' : 'ok', items);
  } catch (e) {
    return result('error', []);
  }
}
__mbgEntryResult = messageListFetch();
