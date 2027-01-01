// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/assignment_list_fetch/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoAssignmentListFetchJs(Map<String, Object?> config) =>
    _gakujoAssignmentListFetchJsPrefix +
    jsonEncode(config) +
    _gakujoAssignmentListFetchJsSuffix;

const String _gakujoAssignmentListFetchJsPrefix = r'''(function(__mbgConfig) {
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
    function text(node) {
      return String(node && (node.innerText || node.textContent) || "").replace(/\s+/g, " ").trim();
    }
    var rows = [];
    var table = doc.querySelector("#enqListForm table:nth-of-type(2)");
    if (table && table.rows) {
      for (var i = 1; i < table.rows.length; i += 1) {
        var cells = table.rows[i].cells;
        if (!cells || cells.length < 8) continue;
        if (!text(cells[1]) || !text(cells[7])) {
          onSkippedRow == null ? void 0 : onSkippedRow();
          continue;
        }
        sources == null ? void 0 : sources.push(table.rows[i]);
        rows.push({
          kind: text(cells[0]),
          title: text(cells[1]),
          status: text(cells[2]),
          code: text(cells[3]),
          course: text(cells[4]),
          period: text(cells[7])
        });
      }
    }
    var groups = doc.querySelectorAll("#enqListForm ul.campussmart-list");
    for (var g = 0; g < groups.length; g += 1) {
      var kind = text(groups[g].querySelector("li.header"));
      var titles = groups[g].querySelectorAll("span.h3");
      for (var t = 0; t < titles.length; t += 1) {
        var block = titles[t].closest("td") || titles[t].parentElement;
        const title = text(titles[t]);
        let info = block;
        if (block == null ? void 0 : block.querySelector("dt," + outsideMetadata)) {
          info = block.cloneNode(true);
          info.querySelectorAll("dt").forEach((label) => {
            if (label.querySelector("span.h3") || /^(実施期間|状態)\s*[：:]$/.test(text(label))) return;
            const value = label.nextElementSibling;
            if (value == null ? void 0 : value.matches("dd")) value.remove();
            label.remove();
          });
          info.querySelectorAll(outsideMetadata).forEach((node) => node.remove());
        }
        const blockText = text(info);
        const start = blockText.indexOf(title);
        const metadata = start < 0 ? "" : blockText.slice(start + title.length);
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
  var contentLabel = /^(課題内容|課題の内容|課題文|課題の説明|出題内容|レポート課題|問題文|設問文)$/;
  function contentText(value, heading = false) {
    if (value.querySelector('table,form,dl,textarea,select,[contenteditable],input:not([type="hidden"])')) return "";
    const text = fieldText(value);
    if (!text || text.length > 1e4 || !heading && /解答/.test(text) || /回答内容|提出済み|採点結果|教員コメント|学生コメント|_flowExecutionKey|https?:\/\//i.test(text)) return "";
    return text;
  }
  function inlineInstructions(row) {
    var _a;
    if (!row || !visible(row) || row.querySelectorAll("span.h3").length > 1) return "";
    const values = /* @__PURE__ */ new Set();
    function add(label, value2) {
      if (!value2 || !visible(label) || !visible(value2) || !isInstructionLabel(label)) return;
      values.add(value2);
    }
    const table = row.closest("table");
    if (row.matches("tr") && table) {
      const headers = (_a = table.rows[0]) == null ? void 0 : _a.cells;
      const cells = row.cells;
      if (headers && cells && headers.length === cells.length && !row.querySelector("[colspan],[rowspan]")) {
        for (let i = 0; i < cells.length; i++) add(headers[i], cells[i]);
      }
    }
    for (const label of Array.from(row.querySelectorAll("dt,h3,h4,th:first-child"))) {
      const value2 = label.nextElementSibling;
      if (label.matches("dt") && (value2 == null ? void 0 : value2.matches("dd")) || label.matches("th") && (value2 == null ? void 0 : value2.matches("td")) || label.matches("h3,h4") && (value2 == null ? void 0 : value2.matches("p,div,section"))) add(label, value2);
    }
    if (values.size !== 1) return "";
    const [value] = Array.from(values);
    if (value.matches("[class],[style],[hidden],[aria-hidden]") || value.querySelector("[class],[style],[hidden],[aria-hidden],input,button,a,script,template,object,iframe") || value.closest('[hidden],[aria-hidden="true"],.hidden,.d-none,.invisible,[style*="display: none"]')) return "";
    return contentText(value, true);
  }
  function isInstructionLabel(label) {
    const name = fieldText(label).replace(/[\s：:]/g, "");
    return name === "見出し" || contentLabel.test(name);
  }
  function visibleReferenceButton(button) {
    return !button.disabled && !button.closest('[hidden],[aria-hidden="true"],[aria-disabled="true"],.hidden,.d-none,.invisible') && !hiddenStyle(button) && !!button.parentElement && visible(button.parentElement);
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

  // web_scripts/src/assignment_list_fetch/main.ts
  function isListPaging(target) {
    const params = target.searchParams;
    if (target.origin !== location.origin || target.username || target.password || target.pathname.replace(/;jsessionid=[^;/]*/gi, "") !== "/campusweb/campussquare.do" || params.getAll("_eventId").length !== 1 || params.get("_eventId") !== "paging") return false;
    let otherAction = false;
    params.forEach((_, name) => {
      if (name.startsWith("_eventId_") || name === "seqNo") otherAction = true;
    });
    return !otherAction;
  }
  function assignmentListFetch() {
    var _a;
    try {
      const instructions = __mbgConfig.instructions === true && location.origin === "https://gakujo.iess.niigata-u.ac.jp";
      const details = [];
      const references = [];
      const pendingReports = [];
      let totalLength = 0;
      var base = location.origin + "/campusweb/campussquare.do";
      var url = "/campusweb/campussquare.do?_flowId=ENW3411100-flow";
      var rows = [];
      const seenRows = /* @__PURE__ */ new Map();
      var visited = /* @__PURE__ */ new Set();
      var total = -1;
      var complete = false;
      var expanded = false;
      for (var page = 0; page < 10 && url && !visited.has(url); page += 1) {
        visited.add(url);
        var xhr = new XMLHttpRequest();
        try {
          xhr.open("GET", url, false);
          xhr.send(null);
        } catch (error) {
          if (!page) throw error;
          break;
        }
        if (xhr.status < 200 || xhr.status >= 400) {
          if (!page) return JSON.stringify({ status: "error", rows: [] });
          break;
        }
        var doc = new DOMParser().parseFromString(xhr.responseText, "text/html");
        var form = doc.querySelector("#enqListForm");
        if (!form) {
          if (!page) return JSON.stringify({ status: "missing", rows: [] });
          break;
        }
        var countForm = form.cloneNode(true);
        var table = countForm.querySelector("table:nth-of-type(2)");
        if (table) Array.from(table.rows).slice(1).forEach(function(row) {
          row.remove();
        });
        countForm.querySelectorAll("ul.campussmart-list span.h3").forEach(function(title) {
          var row = title.closest("tr") || title.closest("td") || title.parentElement;
          if (row) row.remove();
        });
        countForm.querySelectorAll('select[name="_displayCount"]').forEach((select) => select.remove());
        var countText = String(countForm.textContent || "");
        var count = countText.match(/[0-9]+\s*[～〜~]\s*[0-9]+\s*\/\s*([0-9]+)\s*件/) || countText.match(/([0-9]+)\s*件(?!\s*表示)/);
        const pageTotal = count ? parseInt(count[1], 10) : -1;
        if (total < 0) total = pageTotal;
        const sources = instructions ? [] : void 0;
        let skippedRow = false;
        var pageRows = readAssignmentRows(doc, sources, () => {
          skippedRow = true;
        });
        var previousLength = rows.length;
        pageRows.forEach(function(row, index) {
          var _a2;
          const key = JSON.stringify([row.kind, row.title, row.code, row.course, row.period]);
          const previous = seenRows.get(key);
          seenRows.set(key, { page, status: row.status });
          if (!previous) {
            if (sources && row.kind === "レポート" && details.length < 200) {
              const button = !page && ((_a2 = sources[index]) == null ? void 0 : _a2.querySelector(
                'input[type=button][value="確認"][onclick*="callEnqInfoSearch"]'
              ));
              if (button && visibleReferenceButton(button)) references.push(rows.length);
              const pending = !page && pendingReportAction(row, sources[index]);
              if (pending) pendingReports.push({ index: rows.length, id: pending.id });
              try {
                const body = inlineInstructions(sources[index]);
                if (body && totalLength + body.length <= 2e5) {
                  details.push({ index: rows.length, content: body });
                  totalLength += body.length;
                }
              } catch (_) {
              }
            }
            rows.push(row);
          } else if (previous.page === page || previous.status !== row.status) {
            skippedRow = true;
          }
        });
        if (skippedRow || pageTotal >= 0 && pageTotal !== total) break;
        if (total >= 0 && rows.length === total) {
          complete = true;
          break;
        }
        if (page && rows.length === previousLength) break;
        var next = "";
        var pagingLabel = /次へ|前へ/.test(countText);
        var controls = countForm.querySelectorAll('a, button, input[type="submit"], input[type="button"]');
        for (var c = 0; c < controls.length; c += 1) {
          var control = controls[c];
          var label = String(control.textContent || control.value || "");
          if (/次へ|前へ/.test(label)) pagingLabel = true;
          if (!/次へ/.test(label) || control.disabled || control.getAttribute("aria-disabled") === "true") continue;
          var href = control.getAttribute("href") || "";
          var onclick = control.getAttribute("onclick") || "";
          let target = (_a = (onclick || href).match(/['"]([^'"]*[?&]_eventId=[^'"]+)['"]/)) == null ? void 0 : _a[1];
          if (!target && href && !/^(?:javascript:|#)/i.test(href)) target = href;
          if (target) {
            var candidate = new URL(target.replace(/&amp;/g, "&"), base);
            if (isListPaging(candidate)) {
              next = candidate.href;
              break;
            }
          }
        }
        var displayCount = form.querySelector('select[name="_displayCount"], input[name="_displayCount"]');
        var paging = pagingLabel || form.querySelector('[onclick*="paging"], [href*="paging"]') || displayCount;
        if (!next && !expanded && displayCount) {
          const target = new URL(form.getAttribute("action") || url, base);
          var hidden = form.querySelectorAll('input[type="hidden"]');
          for (var h = 0; h < hidden.length; h += 1) {
            if (hidden[h].name === "_flowExecutionKey") target.searchParams.set(hidden[h].name, hidden[h].value);
          }
          var sizes = Array.from(displayCount.options || []).map(function(option) {
            return parseInt(option.value, 10);
          }).filter(function(size2) {
            return size2 > pageRows.length && size2 <= 500;
          });
          var size = displayCount.options ? Math.max.apply(null, sizes) : 500;
          target.searchParams.set("_eventId", "paging");
          target.searchParams.set("_displayCount", String(size));
          if (target.searchParams.get("_flowExecutionKey") && size > pageRows.length && isListPaging(target)) {
            next = target.href;
            expanded = true;
          }
        }
        if (!page && total < 0 && !next && !paging && form.querySelector("ul.campussmart-list")) {
          total = rows.length;
          complete = true;
        }
        url = next;
      }
      return JSON.stringify(__spreadValues(__spreadValues({
        status: "ok",
        total: complete ? total : -1,
        rows
      }, instructions && complete ? { details, references } : {}), complete && pendingReports.length ? { pendingReports } : {}));
    } catch (e) {
      return JSON.stringify({ status: "error", rows: [] });
    }
  }
  __mbgEntryResult = assignmentListFetch();
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoAssignmentListFetchJsSuffix = r''')
''';
