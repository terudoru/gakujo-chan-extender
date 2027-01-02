// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/message_star/open.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoMessageStarOpenJs(Map<String, Object?> config) =>
    _gakujoMessageStarOpenJsPrefix +
    jsonEncode(config) +
    _gakujoMessageStarOpenJsSuffix;

const String _gakujoMessageStarOpenJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
  // web_scripts/src/shared/smartphone_message_rows.ts
  function messageOnclickUrl(node) {
    var match = String(node && node.getAttribute("onclick") || "").match(/\blocation\.href\s*=\s*(['"])(.*?)\1/);
    return match ? match[2].replace(/&amp;/g, "&") : "";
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

  // web_scripts/src/message_star/open.ts
  var batchSize = 500;
  var maxPages = 20;
  function predictedPage(rows, target) {
    const size = rows.length;
    if (size < 2 || size > batchSize || !Number.isSafeInteger(Number(target.seqNo))) return 0;
    const first = Number(rows[0][2]);
    const span = Number(rows[size - 1][2]) - first;
    if (!span) return 0;
    for (let i = 0; i < size; i++) {
      const [type, genre, seq] = rows[i];
      if (type !== target.keijitype || genre !== target.genrecd || !seq || !/^\d+$/.test(seq) || !Number.isSafeInteger(Number(seq)) || i && Math.sign(Number(seq) - Number(rows[i - 1][2])) !== Math.sign(span)) return 0;
    }
    const rank = Math.round((Number(target.seqNo) - first) / span * (size - 1));
    return rank >= size && rank < maxPages * batchSize ? Math.floor(rank / size) + 1 : 0;
  }
  function advertisedPage(doc, base, page, size) {
    const key = messageListFlowKey(doc, base);
    if (!key) return null;
    const endpoint = base + "campussquare.do";
    const controls = doc.querySelectorAll(
      '[href*="_displayOffset="],[onclick*="_displayOffset="],[href*="_pageCount="],[onclick*="_pageCount="]'
    );
    for (const control of Array.from(controls)) {
      if (control.disabled || control.getAttribute("aria-disabled") === "true") continue;
      const raw = messageOnclickUrl(control) || control.getAttribute("href");
      if (!raw) continue;
      let url;
      try {
        url = new URL(raw, endpoint);
      } catch (e) {
        continue;
      }
      const p = url.searchParams;
      const numbered = p.has("_eventId_paging");
      const allowed2 = ["_flowExecutionKey", "_displayCount", ...numbered ? ["_eventId_paging", "_pageCount"] : ["_eventId", "_displayOffset"]];
      if (url.href.split("?")[0] !== endpoint || url.hash || [...p.keys()].some((k) => !allowed2.includes(k) || p.getAll(k).length !== 1) || p.has("_flowExecutionKey") && p.get("_flowExecutionKey") !== key || p.has("_displayCount") && p.get("_displayCount") !== String(size)) continue;
      if (numbered) {
        if (p.get("_pageCount") !== String(page) || !p.has("_displayCount") || !p.has("_flowExecutionKey") || p.get("_eventId_paging").length > 64) continue;
      } else {
        if (p.get("_displayOffset") !== String((page - 1) * size) || p.has("_eventId") && p.get("_eventId") !== "paging") continue;
        p.set("_eventId", "paging");
        p.set("_flowExecutionKey", key);
      }
      return url.href;
    }
    return null;
  }
  function messageStarOpen() {
    var message = __mbgConfig.message;
    var base = location.origin + "/campusweb/";
    function result(status, url2) {
      return JSON.stringify({ status, url: url2 });
    }
    function get(url2) {
      var xhr = new XMLHttpRequest();
      xhr.open("GET", url2, false);
      xhr.send(null);
      if (xhr.status < 200 || xhr.status >= 400) throw new Error("http");
      var doc2 = new DOMParser().parseFromString(xhr.responseText, "text/html");
      var body = String(doc2.body && (doc2.body.innerText || doc2.body.textContent) || "");
      if (/実行権限エラー|SYSTEM ERROR/.test(String(doc2.title)) || /^\s*(実行権限エラー|SYSTEM ERROR)/.test(body)) throw new Error("system");
      if (String(doc2.title || "").indexOf("連絡通知") < 0 && body.indexOf("連絡通知") < 0) throw new Error("missing");
      return doc2;
    }
    function url(flowKey, event) {
      if (!flowKey) throw new Error("key");
      return base + "campussquare.do?_flowExecutionKey=" + encodeURIComponent(flowKey) + "&_eventId=" + event;
    }
    function findMessage(doc2, unread2 = false) {
      var links = Array.from(doc2.querySelectorAll('a[href*="seqNo="]')).concat(
        Array.from(doc2.querySelectorAll('[onclick*="seqNo="]'))
      );
      var identities = [];
      for (var i = 0; i < links.length; i += 1) {
        var href = links[i].getAttribute("href") || messageOnclickUrl(links[i]);
        if (!href) continue;
        var action = unread2 ? messageTarget(href, base + "campussquare.do", "displayMidoku") : null;
        if (unread2 && !(action == null ? void 0 : action.url.searchParams.get("_flowExecutionKey"))) continue;
        var params;
        try {
          params = ((action == null ? void 0 : action.url) || new URL(href, base)).searchParams;
        } catch (e) {
          continue;
        }
        identities.push([params.get("keijitype"), params.get("genrecd"), params.get("seqNo")]);
        if (params.get("seqNo") === message.seqNo && params.get("keijitype") === message.keijitype && params.get("genrecd") === message.genrecd) return { found: links[i], identities, unreadUrl: action == null ? void 0 : action.url.href };
      }
      return { found: void 0, identities };
    }
    function open(found, targetUrl) {
      if (found.getAttribute("onclick") && found.querySelector) found = found.querySelector("p") || found;
      message.title = String(found.innerText || found.textContent || "").replace(/\s+/g, " ").trim().replace(/\s*\[新着\]\s*$/, "");
      try {
        window.top.sessionStorage.setItem("__MBG_MESSAGE_STARS_OPEN_MESSAGE", JSON.stringify(message));
      } catch (e) {
      }
      return result("ok", targetUrl);
    }
    try {
      if (location.origin !== "https://gakujo.iess.niigata-u.ac.jp") return result("missing");
      for (var name of ["keijitype", "genrecd", "seqNo"]) {
        if (!/^[0-9]+$/.test(message[name])) return result("error");
      }
      var genre = "&keijitype=" + encodeURIComponent(message.keijitype) + "&genrecd=" + encodeURIComponent(message.genrecd);
      const confirm = (doc2, found) => open(
        found,
        url(messageListFlowKey(doc2, base), "confirm") + genre + "&seqNo=" + encodeURIComponent(message.seqNo)
      );
      var doc = get(base + "campussquare.do?_flowId=KJW0001100-flow");
      var unread = findMessage(doc, true);
      if (unread.found && unread.unreadUrl) return open(unread.found, unread.unreadUrl);
      doc = get(url(messageListFlowKey(doc, base), "dispKeijiListGenre") + genre);
      let match = findMessage(doc);
      if (match.found) return confirm(doc, match.found);
      const size = match.identities.length;
      const prediction = predictedPage(match.identities, message);
      const probe = prediction && advertisedPage(doc, base, prediction, size);
      if (probe) {
        doc = get(probe);
        match = findMessage(doc);
        if (match.found) return confirm(doc, match.found);
      }
      if (probe || size !== batchSize) {
        doc = get(url(messageListFlowKey(doc, base), "paging") + "&_displayCount=" + batchSize + (probe ? "&_displayOffset=0" : ""));
        match = findMessage(doc);
      }
      const seenPages = /* @__PURE__ */ new Set();
      for (let page = 1; page <= maxPages; page++) {
        if (match.found) return confirm(doc, match.found);
        var next = nextMessageListPage(doc, base);
        if (next === "") return result("gone");
        if (next === null) next = advertisedPage(doc, base, page + 1, match.identities.length);
        if (!next) return result("error");
        var signature = JSON.stringify(match.identities);
        if (seenPages.has(signature) || page === maxPages) return result("error");
        seenPages.add(signature);
        doc = get(next);
        match = findMessage(doc);
      }
      return result("error");
    } catch (e) {
      return result(e.message === "missing" ? "missing" : "error");
    }
  }
  __mbgEntryResult = messageStarOpen();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoMessageStarOpenJsSuffix = r''')
''';
