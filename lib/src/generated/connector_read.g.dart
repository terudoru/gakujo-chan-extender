// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/connector_read/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoConnectorReadJs(Map<String, Object?> config) =>
    _gakujoConnectorReadJsPrefix +
    jsonEncode(config) +
    _gakujoConnectorReadJsSuffix;

const String _gakujoConnectorReadJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
  var __defProp = Object.defineProperty;
  var __getOwnPropSymbols = Object.getOwnPropertySymbols;
  var __hasOwnProp = Object.prototype.hasOwnProperty;
  var __propIsEnum = Object.prototype.propertyIsEnumerable;
  var __defNormalProp = (obj, key, value) => key in obj ? __defProp(obj, key, { enumerable: true, configurable: true, writable: true, value }) : obj[key] = value;
  var __spreadValues = (a, b) => {
    for (var prop in b || (b = {}))
      if (__hasOwnProp.call(b, prop))
        __defNormalProp(a, prop, b[prop]);
    if (__getOwnPropSymbols)
      for (var prop of __getOwnPropSymbols(b)) {
        if (__propIsEnum.call(b, prop))
          __defNormalProp(a, prop, b[prop]);
      }
    return a;
  };

  // web_scripts/src/shared/assignment_rows.ts
  var assignmentCode = /^\d{3}[A-Z][A-Z0-9]{4,5}$/;
  var outsideMetadata = 'h3 + *,h4 + *,h3,h4,table,input,textarea,button,select,[contenteditable],[hidden],[aria-hidden="true"],.answer,.response,.comment,.grade,.feedback';
  function readAssignmentRows(doc, sources, onSkippedRow) {
    function text2(node) {
      return String(node && (node.innerText || node.textContent) || "").replace(/\s+/g, " ").trim();
    }
    var rows = [];
    var table = doc.querySelector("#enqListForm table:nth-of-type(2)");
    if (table && table.rows) {
      for (var i = 1; i < table.rows.length; i += 1) {
        var cells = table.rows[i].cells;
        if (!cells || cells.length < 8) continue;
        if (!text2(cells[1]) || !text2(cells[7])) {
          onSkippedRow == null ? void 0 : onSkippedRow();
          continue;
        }
        sources == null ? void 0 : sources.push(table.rows[i]);
        rows.push({
          kind: text2(cells[0]),
          title: text2(cells[1]),
          status: text2(cells[2]),
          code: text2(cells[3]),
          course: text2(cells[4]),
          period: text2(cells[7])
        });
      }
    }
    var groups = doc.querySelectorAll("#enqListForm ul.campussmart-list");
    for (var g = 0; g < groups.length; g += 1) {
      var kind = text2(groups[g].querySelector("li.header"));
      var titles = groups[g].querySelectorAll("span.h3");
      for (var t = 0; t < titles.length; t += 1) {
        var block = titles[t].closest("td") || titles[t].parentElement;
        const title = text2(titles[t]);
        let info = block;
        if (block == null ? void 0 : block.querySelector("dt," + outsideMetadata)) {
          info = block.cloneNode(true);
          info.querySelectorAll("dt").forEach((label) => {
            if (label.querySelector("span.h3") || /^(実施期間|状態)\s*[：:]$/.test(text2(label))) return;
            const value = label.nextElementSibling;
            if (value == null ? void 0 : value.matches("dd")) value.remove();
            label.remove();
          });
          info.querySelectorAll(outsideMetadata).forEach((node) => node.remove());
        }
        const blockText = text2(info);
        const start2 = blockText.indexOf(title);
        const metadata = start2 < 0 ? "" : blockText.slice(start2 + title.length);
        var beforePeriod = metadata.split(/実施期間\s*[：:]/)[0];
        var courses = beforePeriod.match(/\([^()]* \/ [^()]*\)/g) || [];
        var course = courses.length ? courses[courses.length - 1].slice(1, -1) : (beforePeriod.match(/\(([^()]*)\)\s*$/) || [])[1] || "";
        const fields = metadata.match(/実施期間\s*[：:](.*?)(?:状態\s*[：:]\s*(\S*)|$)/);
        var period = (fields == null ? void 0 : fields[1].trim()) || "";
        var row = titles[t].closest("tr") || block;
        var action = row.querySelector('[onclick*="callEnqInfoSearch"]');
        var code = (String(action && action.getAttribute("onclick") || "").match(/'([A-Z0-9]+)'\s*\)\s*;?\s*$/) || [])[1] || "";
        if (!title || !period) {
          onSkippedRow == null ? void 0 : onSkippedRow();
          continue;
        }
        sources == null ? void 0 : sources.push(row);
        rows.push({
          kind,
          title,
          status: (fields == null ? void 0 : fields[2]) || "",
          code: assignmentCode.test(code) ? code : "",
          course: course.split(" / ")[0].trim(),
          period
        });
      }
    }
    return rows;
  }

  // web_scripts/src/report_instructions/fields.ts
  var portal = "https://gakujo.iess.niigata-u.ac.jp";
  var excluded = 'input,textarea,select,button,form[hidden],script,style,template,noscript,iframe,object,[hidden],[aria-hidden="true"],[contenteditable],.answer,.response,.comment,.grade,.feedback,#mbg-report-draft-status';
  function hiddenStyle(el) {
    var _a, _b, _c;
    const style = (_c = (_b = (_a = el.ownerDocument.defaultView) == null ? void 0 : _a.getComputedStyle) == null ? void 0 : _b.call(_a, el)) != null ? _c : el.style;
    return style && (style.display === "none" || style.visibility === "hidden" || style.opacity === "0");
  }
  function visible(el) {
    for (let parent = el; parent; parent = parent.parentElement) {
      if (parent.matches(excluded) || hiddenStyle(parent)) return false;
    }
    return true;
  }
  function fieldText(el) {
    if (!visible(el)) return "";
    let result = "";
    function read(node) {
      if (node.nodeType === 3) result += node.textContent;
      if (node.nodeType !== 1) return;
      const child = node;
      if (child !== el && !visible(child)) return;
      if (/^(BR|P|DIV|LI)$/.test(child.tagName) && result && !result.endsWith("\n")) result += "\n";
      for (const sub of Array.from(child.childNodes)) read(sub);
      if (/^(P|DIV|LI)$/.test(child.tagName)) result += "\n";
    }
    read(el);
    return result.trim();
  }
  function contentText(value, heading = false) {
    if (value.querySelector('table,form,dl,textarea,select,[contenteditable],input:not([type="hidden"])')) return "";
    const text2 = fieldText(value);
    if (!text2 || text2.length > 1e4 || !heading && /解答/.test(text2) || /回答内容|提出済み|採点結果|教員コメント|学生コメント|_flowExecutionKey|https?:\/\//i.test(text2)) return "";
    return text2;
  }
  function visibleReferenceButton(button) {
    return !button.disabled && !button.closest('[hidden],[aria-hidden="true"],[aria-disabled="true"],.hidden,.d-none,.invisible') && !hiddenStyle(button) && !!button.parentElement && visible(button.parentElement);
  }
  function hasSubmissionForm(doc) {
    return !!doc.querySelector('form#enqueteAnsewerInputForm,#gakuComment,form[name="InputForm"] input[type="hidden"][name="questionSort"]');
  }
  function hasResponseControls(doc) {
    return !!doc.querySelector('#gakuComment,textarea,select,button,[contenteditable],input:not([type="hidden"]):not([type="button"][value="戻る"])');
  }
  var periodLabel = /^(提出期間|実施期間|受付期間)$/;
  function submissionFields(doc, view = "displayed") {
    const heading = doc.getElementById("main-portlet-title");
    if (!heading || heading.closest("form") || !/レポート\s*提出$/.test(fieldText(heading))) return null;
    const submission = doc.querySelector("form#enqueteAnsewerInputForm");
    const reference = view === "reference" || !(submission == null ? void 0 : submission.querySelector("textarea#gakuComment"));
    if (view === "pending" && (reference || doc.querySelectorAll("form#enqueteAnsewerInputForm").length !== 1)) return null;
    if (reference) {
      const inputs = doc.querySelectorAll('form[name="InputForm"]');
      if (inputs.length !== 1 || submission && inputs[0] !== submission || !inputs[0].querySelector('input[type="hidden"][name="questionSort"]') || doc.querySelectorAll('form[name="commandForm"]').length !== 1 || hasResponseControls(doc)) return null;
    }
    const labels = Array.from(doc.querySelectorAll("table tr > th:first-child")).filter((th) => !th.closest("form") && fieldText(th) === "見出し");
    if (labels.length !== 1) return null;
    const table = labels[0].closest("table");
    const fields = /* @__PURE__ */ new Map();
    for (const th of Array.from(table.querySelectorAll("tr > th:first-child"))) {
      if (th.closest("form") || th.closest("table") !== table) continue;
      const name = fieldText(th);
      const label = periodLabel.test(name.replace(/[\s：:]/g, "")) ? "提出期間" : name;
      if (!["科目名", "タイトル", "見出し", "提出期間"].includes(label)) continue;
      const td = th.nextElementSibling;
      if (fields.has(label) || !(td == null ? void 0 : td.matches("td")) || td.nextElementSibling || !visible(td) || td.querySelector("input,textarea,select,form,button,[contenteditable],table,iframe,object")) return null;
      fields.set(label, td);
    }
    if (!fields.has("科目名") || !fields.has("タイトル") || !fields.has("見出し")) return null;
    const value = fields.get("見出し");
    if ((reference || view === "pending") && (value.matches("[class],[style]") || value.querySelector(":not(br)"))) return null;
    return { course: fields.get("科目名"), title: fields.get("タイトル"), heading: value, period: fields.get("提出期間") };
  }
  function submissionHeading(doc, view = "displayed") {
    const fields = submissionFields(doc, view);
    if (!fields) return null;
    const code = fieldText(fields.course).split(/\s/, 1)[0];
    const title = fieldText(fields.title).replace(/\s+/g, " ");
    const period = fields.period && fieldText(fields.period).replace(/\s+/g, " ");
    if (fields.period && !period) return null;
    const content = contentText(fields.heading, true);
    return assignmentCode.test(code) && title && content ? { kind: "レポート", code, title, content, source: "heading", period } : null;
  }

  // web_scripts/src/shared/direct_frame_documents.ts
  function directFrameDocuments() {
    var docs = [document];
    var frames = document.querySelectorAll("iframe,frame");
    for (var i = 0; i < frames.length; i += 1) {
      try {
        if (frames[i].contentWindow && frames[i].contentWindow.document) {
          docs.push(frames[i].contentWindow.document);
        }
      } catch (e) {
      }
    }
    return docs;
  }

  // web_scripts/src/shared/smartphone_message_rows.ts
  function messageOnclickUrl(node) {
    var match = String(node && node.getAttribute("onclick") || "").match(/\blocation\.href\s*=\s*(['"])(.*?)\1/);
    return match ? match[2].replace(/&amp;/g, "&") : "";
  }
  function readSmartphoneMessageRow(button, base2) {
    function text2(node2) {
      return String(node2 && (node2.innerText || node2.textContent) || "").replace(/\s+/g, " ").trim();
    }
    var heading = button.querySelector("p");
    var href = messageOnclickUrl(button);
    if (!heading || !text2(heading) || !href) return null;
    var row = button.closest("tr");
    var table = button.closest("table.bgnone");
    var dateCell = row && row.cells && row.cells[0];
    var dateRows = dateCell ? dateCell.querySelectorAll("tr") : [];
    var month = text2(dateRows[0]).match(/([0-9]{4})\s*\/\s*([0-9]{1,2})/);
    var day = text2(dateCell && dateCell.querySelector("b")).match(/^[0-9]{1,2}$/);
    var time = text2(dateRows[1]).match(/[0-9]{1,2}:[0-9]{2}:[0-9]{2}/);
    var postedAt = month && day && time ? month[1] + "/" + month[2].padStart(2, "0") + "/" + day[0].padStart(2, "0") + " " + time[0] : "";
    var genre = text2(table && table.querySelector("td.category-frame"));
    var sender = "";
    for (var node = heading.nextSibling; node; node = node.nextSibling) {
      if (node.nodeName === "BR") break;
      sender += node.textContent || "";
    }
    sender = sender.replace(/\s+/g, " ").trim();
    var period = (text2(button).match(/掲示期間[：:]\s*(.*)/) || [])[1] || "";
    period = period.replace(/\s*[～〜~]\s*/, "から ") + (period ? "まで" : "");
    var label = text2(heading);
    return {
      title: label,
      url: new URL(href, base2).href,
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
  function messageTarget(raw, endpoint5, event) {
    let url;
    try {
      url = new URL(raw, endpoint5);
    } catch (e) {
      return null;
    }
    const params = url.searchParams;
    const id = messageIdentity.map((k) => params.get(k));
    if (url.href.split("?")[0] !== endpoint5 || url.hash || [...params.keys()].some((k) => !allowed.has(k) || params.getAll(k).length !== 1) || params.get("_eventId") !== event || id.some((value) => !value || !/^\d{1,24}$/.test(value))) return null;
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
  function emptyReadList(body) {
    const rest = body.replace(unreadCounts, "").replace(/未読\s*[：:]?\s*\d+\s*件/g, "");
    return /(?:^|\D)0\s*件/.test(rest) && !/[1-9]\d*\s*件/.test(rest);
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
  function mobileMessage(button, base2) {
    try {
      return readSmartphoneMessageRow(button, base2);
    } catch (e) {
      return null;
    }
  }
  function messageTable(doc, header) {
    const text2 = (el) => (el.textContent || "").replace(/\s+/g, " ").trim();
    const headers = Array.from(doc.querySelectorAll("th")).filter((th) => text2(th) === header);
    if (!headers.length) return null;
    const table = headers[0].closest("table");
    const row = headers[0].closest("tr");
    if (headers.length !== 1 || !table || !row) throw Error();
    const labels = Array.from(row.cells, text2);
    const subjects = labels.filter((label) => label === "表題" || header === "未読" && label === "件名");
    if (subjects.length !== 1 || ["掲載日時", "ジャンル"].some((name) => labels.filter((label) => label === name).length !== 1)) throw Error();
    return { table, labels, subjectIndex: labels.indexOf(subjects[0]) };
  }

  // web_scripts/src/shared/pending_report.ts
  function pendingReportAction(row, source) {
    var _a;
    if (row.kind !== "レポート" || row.status !== "未提出" || !assignmentCode.test(row.code) || !source.matches("tr") || source.querySelector('input[value="確認"]')) return;
    const buttons = source.querySelectorAll('input[type=button][value="提出"]');
    if (buttons.length !== 1 || buttons[0].hasAttribute("formaction") || !visibleReferenceButton(buttons[0])) return;
    const args = (_a = buttons[0].getAttribute("onclick")) == null ? void 0 : _a.trim().match(
      /^return\s+callEnqInfoSearch\('answer',\s*'(01)',\s*'(\d{1,12})',\s*'(\d{4})',\s*'(\d{1,8})',\s*'([A-Z0-9]+)'\);$/
    );
    if (args && args[5] === row.code) return { id: args.slice(1, 5).join("/"), args };
  }

  // web_scripts/src/shared/message_list_paging.ts
  function messageListFlowKey(doc, base2) {
    var link = doc.querySelector('a[href*="_flowExecutionKey="]');
    if (link) {
      var value = new URL(link.getAttribute("href"), base2).searchParams.get("_flowExecutionKey");
      if (value) return value;
    }
    var input = doc.querySelector('input[name="_flowExecutionKey"]');
    if (input && input.value) return input.value;
    var actions = doc.querySelectorAll('[onclick*="_flowExecutionKey="]');
    for (var i = 0; i < actions.length; i += 1) {
      var href = messageOnclickUrl(actions[i]);
      if (!href) continue;
      var value = new URL(href, base2).searchParams.get("_flowExecutionKey");
      if (value) return value;
    }
    return "";
  }

  // web_scripts/src/connector_read/paging.ts
  var base = portal + "/campusweb/";
  var endpoint = base + "campussquare.do";
  var positive = (value) => !!value && /^[1-9]\d*$/.test(value) && Number.isSafeInteger(Number(value));
  function nextNoticePage(doc, page2, offset) {
    let next;
    let key;
    for (const control of Array.from(doc.querySelectorAll(
      'a,button,input[type="button"],input[type="submit"]'
    ))) {
      if (control.disabled || control.getAttribute("aria-disabled") === "true" || control.closest("tr") && control.matches('[href*="seqNo="],[onclick*="seqNo="]')) continue;
      const label = control.textContent || control.value || "";
      if (control.getAttribute("rel") !== "next" && ![label, control.title, control.getAttribute("aria-label")].some((s) => s && /次へ|次のページ|次ページ|\bnext\b/i.test(s))) continue;
      let href = control.getAttribute("href");
      if (!href || /^(?:javascript:|#)/i.test(href)) href = messageOnclickUrl(control);
      if (!href) return null;
      const url = new URL(href, endpoint);
      const p = url.searchParams;
      key != null ? key : key = messageListFlowKey(doc, base);
      if (url.href.split("?")[0] !== endpoint || url.hash || !/^[\w-]{1,256}$/.test(key) || p.has("_flowExecutionKey") && p.get("_flowExecutionKey") !== key) return null;
      const numbered = p.has("_eventId_paging");
      const allowed2 = ["_flowExecutionKey", "_displayCount", ...numbered ? ["_eventId_paging", "_pageCount"] : ["_eventId", "_displayOffset"]];
      if ([...p.keys()].some((k) => !allowed2.includes(k) || p.getAll(k).length !== 1) || p.has("_displayCount") && !positive(p.get("_displayCount"))) return null;
      if (numbered) {
        if (!p.has("_displayCount") || p.get("_pageCount") !== String(page2 + 1) || !p.has("_flowExecutionKey") || p.get("_eventId_paging").length > 64) return null;
      } else {
        const start2 = p.get("_displayOffset");
        if (!positive(start2) || Number(start2) <= offset || p.has("_eventId") && p.get("_eventId") !== "paging") return null;
        p.set("_flowExecutionKey", key);
        p.set("_eventId", "paging");
      }
      if (next) {
        for (const name of allowed2) if (next.get(name) !== p.get(name)) return null;
      } else next = p;
    }
    return next;
  }

  // web_scripts/src/connector_read/files.ts
  var endpoint2 = portal + "/campusweb/campussquare.do";
  var keys = /* @__PURE__ */ new Set(["_flowExecutionKey", "_eventId", ...messageIdentity, "index"]);
  var maxBytes = 5 * 1024 * 1024;
  function targets() {
    if (window.__mbgConnectorFiles) return window.__mbgConnectorFiles;
    const links = /* @__PURE__ */ new Map();
    const clear = () => {
      links.clear();
      window.clearTimeout(expiry);
      window.removeEventListener("pagehide", clear);
      delete window.__mbgConnectorFiles;
    };
    const expiry = window.setTimeout(clear, 10 * 60 * 1e3);
    window.addEventListener("pagehide", clear, { once: true });
    return window.__mbgConnectorFiles = {
      add(handle, target) {
        if (links.size >= 400 || links.has(handle)) return false;
        links.set(handle, target);
        return true;
      },
      take(handle) {
        const href = links.get(handle);
        links.delete(handle);
        if (!links.size) clear();
        return href;
      },
      clear
    };
  }
  function valid(url, id) {
    const p = url.searchParams;
    return url.href.split("?")[0] === endpoint2 && !url.hash && p.get("_eventId") === "download" && [...p.keys()].every((k) => keys.has(k) && p.getAll(k).length === 1) && messageIdentity.every((k) => /^\d{1,24}$/.test(p.get(k) || "")) && messageIdentity.map((k) => p.get(k)).join("/") === id && /^[\w-]{1,256}$/.test(p.get("_flowExecutionKey") || "") && /^\d{1,8}$/.test(p.get("index") || "");
  }
  function noticeFiles(field, body, id, attempt) {
    const files = [];
    const indexed = /* @__PURE__ */ new Map();
    let unindexed = 0;
    for (const el of Array.from((field || body.ownerDocument).querySelectorAll('a[href*="_eventId=download"]'))) {
      if (body.contains(el) || !visible(el) || el.closest(".hidden,.d-none,.invisible")) continue;
      let url;
      try {
        url = new URL(el.getAttribute("href"), endpoint2);
      } catch (e) {
        continue;
      }
      const p = url.searchParams;
      if (url.href.split("?")[0] !== endpoint2 || p.get("_eventId") !== "download") continue;
      if (messageIdentity.every((k) => p.has(k)) && messageIdentity.map((k) => p.get(k)).join("/") !== id) return null;
      const index = p.get("index");
      if (!index || !/^\d{1,8}$/.test(index)) {
        unindexed++;
        continue;
      }
      indexed.set(index, indexed.has(index) ? null : { el, url });
    }
    const attachmentCount = indexed.size + unindexed;
    if (!attempt || !field || field.contains(body) || body.contains(field) || field.closest("form")) {
      return { attachmentCount, files };
    }
    for (const candidate of indexed.values()) {
      if (files.length >= 20) break;
      if (!candidate) continue;
      const { el, url } = candidate;
      if (el.closest("form,[onclick]") || !valid(url, id)) continue;
      const name = fieldText(el).replace(/\s+/g, " ").trim();
      const match = /^(.+\.(pdf|docx|xlsx|pptx|txt|csv|md))(?:\s*[（(][\d.,\s]+[kmgt]?b[）)])?$/i.exec(name);
      if (!match || name.length > 300 || /[\\/]|_flowExecutionKey|_eventId/i.test(name)) continue;
      const handle = attempt + "-" + files.length;
      if (!targets().add(handle, { href: url.href, id })) continue;
      files.push({ handle, name: match[1], format: match[2].toLowerCase() });
    }
    return { attachmentCount, files };
  }
  async function getFile(handle, signal, resume) {
    var _a;
    const target = (_a = window.__mbgConnectorFiles) == null ? void 0 : _a.take(handle);
    if (!target) return null;
    await resume();
    if (signal.aborted || location.origin !== portal || directFrameDocuments().some((d) => d.querySelector("form#enqueteAnsewerInputForm,#gakuComment,input[type=password]"))) return null;
    const { href, id } = target;
    if (!valid(new URL(href), id)) return null;
    const response = await fetch(href, {
      method: "GET",
      mode: "same-origin",
      credentials: "same-origin",
      cache: "no-store",
      redirect: "error",
      signal
    });
    if (response.status !== 200 || response.redirected || response.url !== href || !response.body || /html|xml(?!formats)|json/i.test((response.headers.get("content-type") || "").split(";")[0])) return null;
    if (Number(response.headers.get("content-length")) > maxBytes) return { tooLarge: true };
    const reader = response.body.getReader();
    const bytes = new Uint8Array(maxBytes);
    let used = 0;
    try {
      while (!signal.aborted) {
        const { done, value } = await reader.read();
        if (done) break;
        if (used + value.length > maxBytes) return { tooLarge: true };
        bytes.set(value, used);
        used += value.length;
      }
    } finally {
      await reader.cancel();
    }
    if (signal.aborted || !used || /<(?:!doctype\s+html|html|head|body|form|script|input)\b/i.test(
      new TextDecoder().decode(bytes.subarray(0, Math.min(2048, used)))
    )) return null;
    const chunks = [];
    for (let i = 0; i < used; i += 98304) {
      let binary = "";
      const end = Math.min(used, i + 98304);
      for (let j = i; j < end; j += 8192) {
        binary += String.fromCharCode(...bytes.subarray(j, Math.min(end, j + 8192)));
      }
      chunks.push(btoa(binary));
    }
    return { chunks };
  }

  // web_scripts/src/connector_read/messages.ts
  var sessionLost = /* @__PURE__ */ Symbol();
  var endpoint3 = portal + "/campusweb/campussquare.do";
  var text = (el) => ((el == null ? void 0 : el.textContent) || "").replace(/\s+/g, " ").trim();
  var shown = (el) => visible(el) && !el.closest(".hidden,.d-none,.invisible");
  var labelText = (el) => el && shown(el) ? fieldText(el).replace(/\s+/g, " ").trim() : "";
  var internal = /_flowExecutionKey|_eventId|jsessionid|gakujo\.iess\.niigata-u\.ac\.jp\/campusweb|\/campusweb\//i;
  var normalize = (s) => s.replace(/\s*\[新着\]\s*$/, "").replace(/\s+/g, " ").trim();
  var editing = () => directFrameDocuments().some((doc) => doc.querySelector("form#enqueteAnsewerInputForm,#gakuComment"));
  function entry(source, raw, title, flag, postedAt, genre, course, period, sender) {
    const target = messageTarget(raw, endpoint3, source === "unread" ? "displayMidoku" : "confirm");
    if (!target || !title || flag !== "-" && flag !== "○") return null;
    return {
      row: { source, id: target.id, title, postedAt: messageDay(postedAt) ? postedAt : "", genre, course, period, sender },
      read: flag === "-",
      params: target.url.searchParams
    };
  }
  async function list(source, request, signal, resume, target) {
    var _a, _b, _c;
    const root = await request(signal, new URLSearchParams({ _flowId: "KJW0001100-flow" }));
    let doc = root;
    if (source !== "unread") {
      const keys2 = /* @__PURE__ */ new Set();
      for (const link of Array.from(root.querySelectorAll("a[href], [onclick]"))) {
        const raw = link.getAttribute("href") || ((_b = (_a = link.getAttribute("onclick")) == null ? void 0 : _a.match(/['"]([^'"]+)['"]/)) == null ? void 0 : _b[1]);
        if (!raw || !raw.includes("_eventId=" + source)) continue;
        const url = new URL(raw, endpoint3);
        const key = url.searchParams.get("_flowExecutionKey");
        if (url.href.split("?")[0] === endpoint3 && url.searchParams.get("_eventId") === source && key && !url.searchParams.has("seqNo")) keys2.add(key);
      }
      if (keys2.size !== 1) throw Error();
      doc = await request(signal, new URLSearchParams({ _eventId: source, _flowExecutionKey: [...keys2][0] }));
    }
    const entries = [];
    const seen = /* @__PURE__ */ new Set();
    const ambiguous = /* @__PURE__ */ new Set();
    let total;
    let complete = true;
    let offset = 0;
    for (let page2 = 1; ; page2++) {
      try {
        const part = parsePage(doc, source);
        if (page2 > 1 && !part.entries.length) {
          complete = false;
          break;
        }
        const before = seen.size;
        for (const entry2 of part.entries) {
          if (seen.has(entry2.row.id)) complete = false;
          seen.add(entry2.row.id);
          if (!target || entry2.row.id === target) entries.push(entry2);
        }
        for (const id of part.ambiguous) ambiguous.add(id);
        if (!part.complete) complete = false;
        if (part.total !== void 0) {
          if (total !== void 0 && total !== part.total) complete = false;
          total = part.total;
        }
        if (target && (seen.has(target) || ambiguous.has(target))) break;
        const next = nextNoticePage(doc, page2, offset);
        if (next === void 0) break;
        if (!next || seen.size === before) {
          complete = false;
          break;
        }
        offset = Number((_c = next.get("_displayOffset")) != null ? _c : offset);
        await resume();
        if (signal.aborted || target && editing()) throw Error();
        doc = await request(signal, next);
      } catch (error) {
        if (error === sessionLost || signal.aborted || !entries.length) throw error;
        complete = false;
        break;
      }
    }
    if (source === "unread" && !matchesUnreadTotal(total, seen.size)) complete = false;
    if (!entries.length && !complete) throw Error();
    return { entries, complete, ambiguous };
  }
  function parsePage(doc, source) {
    let complete = true;
    const unread = source === "unread";
    const body = messageListText(doc);
    const total = unread ? unreadMessageTotal(body) : void 0;
    const unparsed = messageControls(doc);
    const entries = [];
    function add(control, item) {
      if (!item) {
        complete = false;
        return;
      }
      if (!item.row.postedAt) complete = false;
      unparsed.delete(control);
      entries.push(item);
    }
    const mobile = doc.querySelectorAll('div.button[onclick*="seqNo="]');
    const desktop = messageTable(doc, unread ? "表題" : "未読");
    if (unread && !desktop && mobile.length && body.includes("未読一覧")) {
      for (const button of Array.from(mobile)) {
        const heading = button.querySelector("p");
        const row = heading && shown(heading) ? mobileMessage(button, endpoint3) : null;
        add(button, row ? entry(source, row.url, row.title, "○", row.postedAt, row.genre, "", row.period, row.sender) : null);
      }
    } else if (desktop) {
      const { table, labels, subjectIndex } = desktop;
      const status = labels.indexOf("未読");
      if (status !== labels.lastIndexOf("未読")) throw Error();
      for (const row of Array.from(table.rows)) {
        if (row.querySelector("th")) continue;
        const links = row.querySelectorAll('a[href*="seqNo="]');
        if (links.length !== 1 || row.cells.length !== labels.length || row.querySelector("tr") || links[0].closest("td") !== row.cells[subjectIndex]) {
          if (text(row)) complete = false;
          continue;
        }
        const field = (label) => labelText(row.cells[labels.indexOf(label)]);
        const flag = status < 0 && unread ? "○" : field("未読");
        if (status >= 0 && flag !== text(row.cells[status]) || unread && flag !== "○") continue;
        add(links[0], entry(
          source,
          links[0].getAttribute("href"),
          labelText(links[0]),
          flag,
          field("掲載日時"),
          field("ジャンル"),
          field("科目名"),
          field("連絡通知期間"),
          [field("所属"), field("氏名") || field("担当者")].filter(Boolean).join(" ／ ")
        ));
      }
    } else if (!body.includes(unread ? "未読一覧" : "連絡通知") || doc.querySelector('[href*="seqNo="],[onclick*="seqNo="]')) {
      throw Error();
    }
    const ambiguous = /* @__PURE__ */ new Set();
    for (const control of unparsed) {
      for (const raw of [control.getAttribute("href"), messageOnclickUrl(control)]) {
        if (!raw) continue;
        try {
          const params = new URL(raw, endpoint3).searchParams;
          ambiguous.add(messageIdentity.map((k) => params.get(k)).join("/"));
        } catch (e) {
        }
      }
    }
    if (!entries.length && (unread ? total !== 0 : !emptyReadList(body))) throw Error();
    return { entries, complete: complete && !unparsed.size, ambiguous, total };
  }
  async function messageList(config, request, signal, resume) {
    const read = !!config.readMessages;
    const sources = read ? ["displayJugyo", "displayOshirase"] : ["unread"];
    const rows = /* @__PURE__ */ new Map();
    const blocked = /* @__PURE__ */ new Set();
    let complete = true;
    for (const source of sources) {
      const page2 = await list(source, request, signal, resume);
      if (!page2.complete) complete = false;
      for (const id of page2.ambiguous) {
        rows.delete(id);
        blocked.add(id);
      }
      for (const item of page2.entries) {
        const { row } = item;
        const old = rows.get(row.id);
        if ((old == null ? void 0 : old.source) === source || item.read === read && blocked.has(row.id)) complete = false;
        const conflict = old && (old.title !== row.title || old.postedAt !== row.postedAt || ["genre", "course", "sender", "period"].some((k) => old[k] && row[k] && old[k] !== row[k]));
        if (item.read !== read || conflict) {
          if (old) complete = false;
          rows.delete(row.id);
          blocked.add(row.id);
        } else if (!blocked.has(row.id)) rows.set(row.id, row);
      }
      if (!read && rows.size !== page2.entries.length) complete = false;
    }
    const items = [...rows.values()];
    if (read) items.sort((a, b) => b.postedAt.localeCompare(a.postedAt));
    return {
      status: "ok",
      complete,
      items: items.map(({ id, source, title, postedAt, genre, course, period, sender }) => __spreadValues(__spreadValues(__spreadValues(__spreadValues({
        title,
        postedAt
      }, read || config.messageDetails ? { genre } : {}), config.messageDetails && { course, period }), config.messageSender && { sender }), (config.messageContent || config.listAttachments) && { id, source }))
    };
  }
  function bodyText(root) {
    const parts = [];
    function walk(node) {
      if (node.nodeType === 3) {
        parts.push(node.textContent || "");
        return;
      }
      if (node.nodeType !== 1) return;
      const el = node;
      if (el.matches("script,style,form,input,textarea,select,button,template,noscript,iframe,object,svg,[contenteditable],[hidden],[aria-hidden=true],.hidden,.d-none,.invisible") || el.style.display === "none" || el.style.visibility === "hidden" || el.style.opacity === "0") return;
      if (/^(BR|DIV|P|LI|TR)$/.test(el.tagName)) parts.push("\n");
      if (/^(TD|TH)$/.test(el.tagName) && el.previousElementSibling) parts.push(" ");
      for (const child of Array.from(el.childNodes)) walk(child);
      if (/^(DIV|P|LI|TR)$/.test(el.tagName)) parts.push("\n");
    }
    walk(root);
    const body = parts.join("").replace(/\r\n?/g, "\n").replace(/[\x00-\x09\x0b-\x1f\x7f]/g, " ").replace(/[ \u00a0]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
    return body.split("\n").map((line) => internal.test(line) ? "［学情の内部リンクを省略］" : line).join("\n");
  }
  function detail(doc, target, config) {
    const fields = /* @__PURE__ */ new Map();
    let attachmentHeaders = 0;
    const mobile = doc.querySelectorAll("#main-portlet-body ul.campussmart-list li.header");
    for (const th of Array.from(doc.querySelectorAll("table.keiji-normal th")).concat(Array.from(mobile))) {
      const name = text(th);
      if (name === "添付ファイル" && ++attachmentHeaders > 1) {
        fields.delete(name);
        continue;
      }
      if (!["表題", "内容", "掲載日時", "科目名", "開講番号", "連絡通知期間", "連絡通知元", "所属", "氏名", "添付ファイル"].includes(name)) continue;
      let value = th.nextElementSibling;
      if (th.matches("th")) {
        const table = th.closest("table");
        const row = th.closest("tr");
        const next = table.rows[Array.from(table.rows).indexOf(row) + 1];
        if (!next || next.cells.length !== row.cells.length) continue;
        value = next.cells[Array.from(row.cells).indexOf(th)];
        if (!(value == null ? void 0 : value.matches("td"))) continue;
      } else if (!(value == null ? void 0 : value.matches("li:not(.header)"))) continue;
      if (!shown(value)) continue;
      if (fields.has(name)) return null;
      fields.set(name, value);
    }
    const titles = doc.querySelectorAll("span.keiji-title");
    const bodies = doc.querySelectorAll("div.keiji-naiyo");
    const title = titles.length ? titles[0] : fields.get("表題");
    const body = bodies.length ? bodies[0] : fields.get("内容");
    if (!body || !title || titles.length > 1 || bodies.length > 1 || !normalize(target.title) || !shown(body) || !shown(title)) return null;
    if (fields.has("表題") && !fields.get("表題").contains(title) || fields.has("内容") && !fields.get("内容").contains(body)) return null;
    const field = (label) => labelText(fields.get(label));
    const postedAt = field("掲載日時");
    if (postedAt) {
      if (messageDay(postedAt) !== messageDay(target.postedAt)) return null;
      const time = /\s(\d{1,2}):(\d{2})(?::(\d{2}))?/;
      const a = time.exec(postedAt), b = time.exec(target.postedAt);
      if (a && b && (+a[1] !== +b[1] || a[2] !== b[2] || a[3] && b[3] && a[3] !== b[3])) return null;
    }
    if (normalize(text(title)) !== normalize(target.title)) {
      if (!titles.length || title.children.length !== 1 || !title.children[0].matches("span") || Array.from(title.childNodes).find((n) => {
        var _a;
        return n.nodeType === 1 || ((_a = n.textContent) == null ? void 0 : _a.trim());
      }) !== title.children[0]) return null;
      const subject = Array.from(title.childNodes).filter((n) => n.nodeType === 3).map((n) => n.textContent).join("");
      if (normalize(subject) !== normalize(target.title)) return null;
    }
    const content = config.messageContent ? bodyText(body) : "";
    const includeText = content.length > 0 && content.length <= 1e4;
    if (!includeText && !config.listAttachments) return null;
    const attachments = fields.get("添付ファイル");
    const listed = attachmentHeaders && !attachments ? { files: [] } : noticeFiles(attachments, body, target.id, config.listAttachments ? config.attempt : void 0);
    if (!listed) return null;
    const code = field("開講番号");
    return __spreadValues(__spreadValues(__spreadValues(__spreadValues(__spreadValues({}, includeText && { content }), "attachmentCount" in listed && { attachmentCount: listed.attachmentCount }), config.listAttachments && { files: listed.files }), config.messageDetails && __spreadValues({
      course: field("科目名"),
      period: field("連絡通知期間")
    }, /^\d{3}[A-Z][A-Z0-9]{4,5}$/.test(code) && { courseCode: code })), config.messageSender && { sender: field("連絡通知元") || [field("所属"), field("氏名")].filter(Boolean).join(" ／ ") });
  }
  async function openNotice(config, request, signal, resume) {
    const target = config.notice;
    const unread = target.source === "unread";
    if (!config.messageContent && !config.listAttachments || !["displayJugyo", "displayOshirase", "unread"].includes(target.source) || unread !== (config.openUnread === true) || editing()) return null;
    const fresh = await list(target.source, request, signal, resume, target.id);
    const matches = fresh.entries.filter((e) => e.row.id === target.id);
    if (matches.length !== 1 || fresh.ambiguous.has(target.id)) return null;
    const { row, params, read } = matches[0];
    const key = params.get("_flowExecutionKey");
    if (read === unread || row.title !== target.title || !row.postedAt || row.postedAt !== target.postedAt || !key || !/^[\w-]{1,256}$/.test(key)) return null;
    await resume();
    if (signal.aborted || editing()) return null;
    const doc = await request(signal, params);
    return detail(doc, target, config);
  }

  // web_scripts/src/connector_read/main.ts
  var endpoint4 = portal + "/campusweb/campussquare.do";
  var login = (doc) => !!doc.querySelector("input[type=password],input[name=ninshoCode],input#ninshoCode");
  function pageContext() {
    const original = directFrameDocuments();
    const documents = new WeakSet(original);
    const count = original.length;
    const href = location.href;
    return () => {
      const docs = directFrameDocuments();
      return location.origin === portal && location.href === href && docs.length === count && docs.every((doc) => documents.has(doc) && !login(doc));
    };
  }
  async function page(signal, params, post = false) {
    const response = await fetch(post ? endpoint4 : endpoint4 + "?" + params, {
      method: post ? "POST" : "GET",
      body: post ? params : void 0,
      // CampusSquare redirects a flow to its display URL on the same endpoint.
      credentials: "same-origin",
      mode: "same-origin",
      redirect: "follow",
      cache: "no-store",
      signal
    });
    if (response.status === 401 || response.status === 403 || response.url.split("?")[0] !== endpoint4) throw sessionLost;
    if (!response.ok) throw Error();
    if (__mbgConfig.notice && params.has("seqNo")) {
      const final = new URL(response.url).searchParams;
      for (const name of messageIdentity) {
        if (final.has(name) && (final.getAll(name).length !== 1 || final.get(name) !== params.get(name))) throw Error();
      }
    }
    const html = await response.text();
    if (html.length > 4 * 1024 * 1024) throw Error();
    const notices = __mbgConfig.notice || __mbgConfig.unreadMessages || __mbgConfig.readMessages;
    const detached = notices || post && __mbgConfig.pendingReport !== void 0;
    const doc = detached ? document.implementation.createHTMLDocument("") : new DOMParser().parseFromString(html, "text/html");
    if (detached) {
      doc.documentElement.innerHTML = html;
      for (const el of Array.from(doc.querySelectorAll(".hidden,.d-none,.invisible"))) {
        el.setAttribute("hidden", "");
      }
    }
    if (signal.aborted || login(doc)) throw sessionLost;
    if (notices && !doc.querySelector('.keiji-title,.keiji-naiyo,ul.campussmart-list,[href*="seqNo="],[onclick*="seqNo="]') && (/ページの有効期限(ぎれ|切れ)/.test(doc.title) || /^\s*ページの有効期限が過ぎています/.test(doc.body.textContent || ""))) throw sessionLost;
    return doc;
  }
  async function readReference(signal, waitForHost, current) {
    const { code, title, period, pendingReport } = __mbgConfig;
    const pending = pendingReport !== void 0;
    const reportOpen = () => directFrameDocuments().some(hasSubmissionForm);
    if (!current() || reportOpen() || !code || !title || !period || !assignmentCode.test(code)) return null;
    const doc = await page(signal, new URLSearchParams({ _flowId: "ENW3411100-flow" }));
    const sources = [];
    let skippedRow = false;
    const rows = readAssignmentRows(doc, sources, () => {
      skippedRow = true;
    });
    const matches = rows.filter((row) => row.kind === "レポート" && row.code === code && row.title === title);
    if (skippedRow || matches.length !== 1) return null;
    const windowText = matches[0].period.replace(/\s/g, "");
    if (!windowText || period.replace(/\s/g, "") !== windowText) return null;
    const source = sources[rows.indexOf(matches[0])];
    if (!source.matches("tr")) return null;
    let args;
    if (pending) {
      const action = pendingReportAction(matches[0], source);
      if (!action || action.id !== pendingReport) return null;
      args = action.args;
    } else {
      const buttons = source.querySelectorAll('input[type=button][value="確認"]');
      if (buttons.length !== 1 || !visibleReferenceButton(buttons[0])) return null;
      args = (buttons[0].getAttribute("onclick") || "").trim().match(
        /^return\s+callEnqInfoSearch\('refer',\s*'(\d{2})',\s*'(\d{1,12})',\s*'(\d{4})',\s*'(\d{1,8})',\s*'([A-Z0-9]+)'\);$/
      );
    }
    if (!args || args[5] !== code) return null;
    const forms = doc.querySelectorAll('form[name="EnqKeyForm"]');
    const form = forms[0];
    if (forms.length !== 1 || form.method !== "post" || !form.getAttribute("action") || new URL(form.getAttribute("action"), endpoint4).href !== endpoint4) return null;
    const names = ["enqType", "seqNo", "jikanwariNendo", "jikanwariShozokucd", "jikanwaricd"];
    const fields = ["_flowExecutionKey", "_eventId", ...names];
    if (form.elements.length !== fields.length || fields.some((name) => form.querySelectorAll('input[type=hidden][name="' + name + '"]').length !== 1)) return null;
    const value = (name) => form.querySelector('input[name="' + name + '"]').value;
    const key = value("_flowExecutionKey");
    if (!/^[\w-]{1,256}$/.test(key) || fields.slice(1).some((name) => value(name)) || reportOpen()) return null;
    const data = new URLSearchParams({ _flowExecutionKey: key, _eventId: pending ? "answer" : "refer" });
    for (const [i, name] of names.entries()) data.set(name, args[i + 1]);
    if (pending) {
      await waitForHost();
      if (!current() || reportOpen()) throw sessionLost;
    }
    const detail2 = await page(signal, data, true);
    if (!current() || reportOpen()) throw sessionLost;
    if (pending) {
      if (detail2.querySelectorAll("form#enqueteAnsewerInputForm textarea#gakuComment").length !== 1) return { stop: true };
    } else if (hasResponseControls(detail2)) return { stop: true };
    const result = submissionHeading(detail2, pending ? "pending" : "reference");
    if ((result == null ? void 0 : result.code) !== code || result.title !== title) return null;
    if (result.period && result.period.replace(/\s/g, "") !== windowText) return null;
    return result;
  }
  function start() {
    var _a;
    if (location.origin !== portal || window !== window.top) return null;
    (_a = window.__mbgConnectorRead) == null ? void 0 : _a.cancel();
    const { attempt } = __mbgConfig;
    const controller = new AbortController();
    const listing = __mbgConfig.readMessages || __mbgConfig.unreadMessages;
    const stopBatch = listing || __mbgConfig.attachment ? "null" : '{"stop":true}';
    const samePage = listing || __mbgConfig.notice || __mbgConfig.pendingReport !== void 0 ? pageContext() : null;
    const current = () => !controller.signal.aborted && (!samePage || samePage());
    const noticePage = async (signal, params) => {
      if (!current()) throw sessionLost;
      const doc = await page(signal, params);
      if (!current()) throw sessionLost;
      return doc;
    };
    let result = "pending";
    let sent = 0;
    let chunks = [];
    let resume;
    const waitForHost = () => new Promise((resolve) => {
      resume = resolve;
    });
    const leave = () => cancel();
    const cancel = (id) => {
      if (controller.signal.aborted || id !== void 0 && id !== attempt) return;
      window.clearTimeout(timer);
      controller.abort();
      resume == null ? void 0 : resume();
      window.removeEventListener("pagehide", leave);
      delete window.__mbgConnectorRead;
    };
    const timer = window.setTimeout(leave, listing ? 12e4 : __mbgConfig.attachment || __mbgConfig.notice ? 45e3 : 15e3);
    window.addEventListener("pagehide", leave, { once: true });
    window.__mbgConnectorRead = {
      take(id) {
        if (id !== attempt) return null;
        if (!current()) {
          cancel();
          return stopBatch;
        }
        resume == null ? void 0 : resume();
        resume = void 0;
        if (chunks.length) return JSON.stringify({ chunk: chunks.shift() });
        if (listing && result.length - sent > 65536) {
          const start2 = sent;
          sent += 65536;
          if (/[\uD800-\uDBFF]/.test(result[sent - 1])) sent--;
          return JSON.stringify({ messageChunk: result.slice(start2, sent) });
        }
        if (result !== "pending") cancel(id);
        return sent ? JSON.stringify({ messageEnd: result.slice(sent) }) : result;
      },
      cancel
    };
    const operation = __mbgConfig.attachment ? getFile(__mbgConfig.attachment, controller.signal, waitForHost) : __mbgConfig.notice ? openNotice(__mbgConfig, noticePage, controller.signal, waitForHost) : listing ? messageList(__mbgConfig, noticePage, controller.signal, waitForHost) : readReference(controller.signal, waitForHost, current);
    void operation.then((value) => {
      if (value && "chunks" in value && value.chunks) {
        chunks = value.chunks;
        result = JSON.stringify({ complete: true });
      } else result = JSON.stringify(value);
    }, (error) => {
      result = error === sessionLost ? stopBatch : "null";
    });
    return result;
  }
  __mbgEntryResult = start();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoConnectorReadJsSuffix = r''')
''';
