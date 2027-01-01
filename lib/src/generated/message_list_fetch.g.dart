// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/message_list_fetch/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoMessageListFetchJs = r'''
(function() {
"use strict";
(() => {
  // web_scripts/src/shared/smartphone_message_rows.ts
  function messageOnclickUrl(node) {
    var match = String(node && node.getAttribute("onclick") || "").match(/\blocation\.href\s*=\s*(['"])(.*?)\1/);
    return match ? match[2].replace(/&amp;/g, "&") : "";
  }
  function readSmartphoneMessageRow(button, base) {
    function text(node2) {
      return String(node2 && (node2.innerText || node2.textContent) || "").replace(/\s+/g, " ").trim();
    }
    var heading = button.querySelector("p");
    var href = messageOnclickUrl(button);
    if (!heading || !text(heading) || !href) return null;
    var row = button.closest("tr");
    var table = button.closest("table.bgnone");
    var dateCell = row && row.cells && row.cells[0];
    var dateRows = dateCell ? dateCell.querySelectorAll("tr") : [];
    var month = text(dateRows[0]).match(/([0-9]{4})\s*\/\s*([0-9]{1,2})/);
    var day = text(dateCell && dateCell.querySelector("b")).match(/^[0-9]{1,2}$/);
    var time = text(dateRows[1]).match(/[0-9]{1,2}:[0-9]{2}:[0-9]{2}/);
    var postedAt = month && day && time ? month[1] + "/" + month[2].padStart(2, "0") + "/" + day[0].padStart(2, "0") + " " + time[0] : "";
    var genre = text(table && table.querySelector("td.category-frame"));
    var sender = "";
    for (var node = heading.nextSibling; node; node = node.nextSibling) {
      if (node.nodeName === "BR") break;
      sender += node.textContent || "";
    }
    sender = sender.replace(/\s+/g, " ").trim();
    var period = (text(button).match(/掲示期間[：:]\s*(.*)/) || [])[1] || "";
    period = period.replace(/\s*[～〜~]\s*/, "から ") + (period ? "まで" : "");
    var label = text(heading);
    return {
      title: label,
      url: new URL(href, base).href,
      text: [postedAt, label, "-", genre, sender, period].filter(Boolean).join(" "),
      genre,
      sender,
      period,
      postedAt
    };
  }

  // web_scripts/src/shared/message_list.ts
  var messageIdentity = ["keijitype", "genrecd", "seqNo"];
  var allowed = /* @__PURE__ */ new Set(["_flowExecutionKey", "_eventId", ...messageIdentity]);
  function messageTarget(raw, endpoint, event) {
    let url;
    try {
      url = new URL(raw, endpoint);
    } catch (e) {
      return null;
    }
    const params = url.searchParams;
    const id = messageIdentity.map((k) => params.get(k));
    if (url.href.split("?")[0] !== endpoint || url.hash || [...params.keys()].some((k) => !allowed.has(k) || params.getAll(k).length !== 1) || params.get("_eventId") !== event || id.some((value) => !value || !/^\d{1,24}$/.test(value))) return null;
    return { url, id: id.join("/") };
  }
  function messageListText(doc) {
    const skip = 'script,style,noscript,template,[hidden],[aria-hidden="true"],.hidden,.d-none,.invisible';
    let body = doc.body;
    if (body.querySelector(skip)) {
      body = body.cloneNode(true);
      for (const el of Array.from(body.querySelectorAll(skip))) el.remove();
    }
    return (body.textContent || "").replace(/\s+/g, " ").trim();
  }
  var unreadCounts = /未読(?:一覧|(?:の連絡通知)?[がは])\s*[（(:：]?\s*(?:全\s*)?\d+\s*件/g;
  function unreadMessageTotal(body) {
    const counts = (body.replace(/返信\s*未読/g, "返信").match(unreadCounts) || []).map((label) => Number(label.match(/\d+/)[0]));
    return counts.some((n) => n !== counts[0]) ? NaN : counts[0];
  }
  function matchesUnreadTotal(total, count) {
    return total === void 0 ? count > 0 : count === total;
  }
  function messageControls(doc) {
    return new Set(Array.from(doc.querySelectorAll(
      '[href*="seqNo="],[onclick*="seqNo="],table.bgnone div.button'
    )));
  }
  function messageDay(value) {
    const match = /^(\d{4})\/(\d{1,2})\/(\d{1,2})(?!\d)/.exec(value);
    if (!match) return "";
    const [, year, month, day] = match.map(Number);
    const date = new Date(Date.UTC(year, month - 1, day));
    return date.getUTCMonth() === month - 1 && date.getUTCDate() === day ? [year, month, day].join("/") : "";
  }
  function mobileMessage(button, base) {
    try {
      return readSmartphoneMessageRow(button, base);
    } catch (e) {
      return null;
    }
  }
  function messageTable(doc, header) {
    const text = (el) => (el.textContent || "").replace(/\s+/g, " ").trim();
    const headers = Array.from(doc.querySelectorAll("th")).filter((th) => text(th) === header);
    if (!headers.length) return null;
    const table = headers[0].closest("table");
    const row = headers[0].closest("tr");
    if (headers.length !== 1 || !table || !row) throw Error();
    const labels = Array.from(row.cells, text);
    const subjects = labels.filter((label) => label === "表題" || header === "未読" && label === "件名");
    if (subjects.length !== 1 || ["掲載日時", "ジャンル"].some((name) => labels.filter((label) => label === name).length !== 1)) throw Error();
    return { table, labels, subjectIndex: labels.indexOf(subjects[0]) };
  }

  // web_scripts/src/shared/message_list_paging.ts
  function messageListFlowKey(doc, base) {
    var link = doc.querySelector('a[href*="_flowExecutionKey="]');
    if (link) {
      var value = new URL(link.getAttribute("href"), base).searchParams.get("_flowExecutionKey");
      if (value) return value;
    }
    var input = doc.querySelector('input[name="_flowExecutionKey"]');
    if (input && input.value) return input.value;
    var actions = doc.querySelectorAll('[onclick*="_flowExecutionKey="]');
    for (var i = 0; i < actions.length; i += 1) {
      var href = messageOnclickUrl(actions[i]);
      if (!href) continue;
      var value = new URL(href, base).searchParams.get("_flowExecutionKey");
      if (value) return value;
    }
    return "";
  }
  function nextMessageListPage(doc, base) {
    var controls = doc.querySelectorAll('a,button,input[type="button"],input[type="submit"]');
    var hasNextControl = false;
    for (var i = 0; i < controls.length; i += 1) {
      var control = controls[i];
      var label = String(control.textContent || control.value || "") + " " + (control.getAttribute("aria-label") || control.getAttribute("title") || "");
      if (!/次へ|次のページ|次ページ|next/i.test(label) && control.getAttribute("rel") !== "next" || control.disabled || control.getAttribute("aria-disabled") === "true") continue;
      hasNextControl = true;
      var href = control.getAttribute("href") || "";
      if (!href || /^(?:javascript:|#)/i.test(href)) {
        href = messageOnclickUrl(control) || ((control.getAttribute("onclick") || href).match(
          /['"]([^'"]*[?&](?:_eventId=paging|_displayOffset=)[^'"]*)['"]/
        ) || [])[1];
      }
      if (!href) continue;
      var target = new URL(href.replace(/&amp;/g, "&"), base + "campussquare.do");
      if (target.origin !== new URL(base).origin || target.pathname !== "/campusweb/campussquare.do" || target.searchParams.get("_eventId") !== "paging" && !target.searchParams.has("_displayOffset")) continue;
      const flowKey = messageListFlowKey(doc, base);
      if (!flowKey || target.searchParams.has("seqNo") || target.username || target.password) continue;
      target.searchParams.set("_flowExecutionKey", flowKey);
      target.searchParams.set("_eventId", "paging");
      return target.href;
    }
    return hasNextControl ? null : "";
  }
  function largerMessageListPage(doc, base) {
    const control = doc.querySelector('select[name="_displayCount"]');
    if (!control || control.disabled) return null;
    const sizes = Array.from(control.options, (option) => Number(option.value)).filter((size) => Number.isInteger(size) && size > 0 && size <= 500);
    const largest = Math.max(...sizes);
    if (!Number.isFinite(largest) || !(largest > Number(control.value))) return null;
    const flowKey = messageListFlowKey(doc, base);
    if (!flowKey) return null;
    const url = new URL("campussquare.do", base);
    url.searchParams.set("_flowExecutionKey", flowKey);
    url.searchParams.set("_eventId", "paging");
    url.searchParams.set("_displayCount", String(largest));
    url.searchParams.set("_displayOffset", "0");
    return { url: url.href, count: largest };
  }

  // web_scripts/src/message_list_fetch/main.ts
  function messageListFetch() {
    var _a;
    var expanded = typeof __mbgExpandMessageList !== "undefined" && __mbgExpandMessageList;
    var complete = false;
    function result(status, items2) {
      return JSON.stringify({ status, items: items2, complete });
    }
    function text(node) {
      return String(node && (node.innerText || node.textContent) || "").replace(/\s+/g, " ").trim();
    }
    function fetchList(url) {
      var xhr = new XMLHttpRequest();
      xhr.open("GET", url, false);
      xhr.send(null);
      if (xhr.status < 200 || xhr.status >= 400) throw new Error("http");
      var doc = new DOMParser().parseFromString(xhr.responseText, "text/html");
      var body = messageListText(doc);
      var total2 = unreadMessageTotal(body);
      var desktop = messageTable(doc, "表題");
      var mobile = doc.querySelectorAll('div.button[onclick*="seqNo="]');
      var smartphone = !desktop && mobile.length > 0 && body.includes("連絡通知");
      var emptyMobile = total2 === 0 && body.includes("連絡通知") && body.includes("未読一覧");
      if (!String(doc.title || "").includes("連絡通知") && !smartphone && !emptyMobile) return null;
      return { doc, desktop, mobile, smartphone, total: total2 };
    }
    try {
      let add2 = function(id, item2) {
        if (seen.has(id)) {
          if (!replay.delete(id)) rowsComplete = false;
          return;
        }
        seen.add(id);
        items.push(item2);
      };
      var add = add2;
      var base = location.origin + "/campusweb/";
      var endpoint = base + "campussquare.do";
      var page = fetchList("/campusweb/campussquare.do?_flowId=KJW0001100-flow");
      if (!page) return result("missing", []);
      var items = [];
      var seen = /* @__PURE__ */ new Set();
      var replay = /* @__PURE__ */ new Set();
      var limit = expanded ? 500 : 60;
      var partial = false;
      var total = page.total;
      var rowsComplete = true;
      for (var index = 0; page && index < 4; index += 1) {
        var previousCount = items.length;
        var unparsed = messageControls(page.doc);
        if (page.smartphone) {
          var unread = page.doc.querySelector('div.button[onclick*="_eventId=displayMidoku"]');
          if (!unread) rowsComplete = false;
          for (var m = 0; m < page.mobile.length && items.length < limit; m += 1) {
            var item = mobileMessage(page.mobile[m], endpoint);
            if (!item) continue;
            var action = messageTarget(item.url, endpoint, unread ? "displayMidoku" : "confirm");
            if (!action) continue;
            var heading = { title: item.title, url: item.url, text: item.text };
            if (messageDay(item.postedAt)) unparsed.delete(page.mobile[m]);
            else heading.postedAt = "";
            add2(action.id, heading);
          }
        } else if (page.desktop) {
          var { table, labels, subjectIndex } = page.desktop;
          var dateIndex = labels.indexOf("掲載日時");
          var rows = table.querySelectorAll("tr");
          for (var i = 0; i < rows.length; i += 1) {
            if (rows[i].closest("table") !== table || rows[i].querySelector("th")) continue;
            var cells = rows[i].cells;
            if (items.length >= limit) {
              rowsComplete = false;
              break;
            }
            var links = (_a = cells[subjectIndex]) == null ? void 0 : _a.querySelectorAll("a[href]");
            var link = (links == null ? void 0 : links.length) === 1 ? links[0] : null;
            var title = text(link);
            var target = link && messageTarget(link.getAttribute("href"), endpoint, "displayMidoku");
            var postedAt = text(cells[dateIndex]);
            if (cells.length !== labels.length || rows[i].querySelector("tr") || !messageDay(postedAt) || !link || !title || !target) {
              if (text(rows[i])) rowsComplete = false;
              continue;
            }
            unparsed.delete(link);
            add2(target.id, {
              title,
              url: target.url.href,
              postedAt: dateIndex === 0 ? void 0 : postedAt,
              // In a detached document, textContent does not separate cells.
              text: expanded ? Array.from(cells, text).filter(Boolean).join(" ") : text(rows[i])
            });
          }
        }
        if (unparsed.size) rowsComplete = false;
        if (!expanded || total === 0 && !items.length) {
          complete = nextMessageListPage(page.doc, base) === "";
          break;
        }
        if (items.length >= limit || index === 3 || location.origin !== "https://gakujo.iess.niigata-u.ac.jp") break;
        if (items.length === previousCount && index > 0) break;
        try {
          var larger = index === 0 ? largerMessageListPage(page.doc, base) : null;
          replay = larger ? new Set(seen) : /* @__PURE__ */ new Set();
          var next = (larger == null ? void 0 : larger.url) || nextMessageListPage(page.doc, base);
          if (!next) {
            complete = next === "";
            break;
          }
          page = fetchList(next);
          if (!page) partial = true;
        } catch (_) {
          partial = true;
          break;
        }
      }
      complete = complete && rowsComplete && matchesUnreadTotal(total, items.length);
      if (!items.length && !complete) return result("missing", []);
      return result(partial ? "partial" : "ok", items);
    } catch (e) {
      return result("error", []);
    }
  }
  __mbgEntryResult = messageListFetch();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})()
''';
