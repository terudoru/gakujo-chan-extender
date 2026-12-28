// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/report_sorter/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoReportSorterJs(Map<String, Object?> config) =>
    _gakujoReportSorterJsPrefix +
    jsonEncode(config) +
    _gakujoReportSorterJsSuffix;

const String _gakujoReportSorterJsPrefix = r'''(function(__mbgConfig) {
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

  // web_scripts/src/shared/page_watch.ts
  function collectPageDocuments(win) {
    var docs = [];
    function collect(current) {
      try {
        var doc = current.document;
        if (!doc || docs.indexOf(doc) >= 0 || doc.defaultView === null) return;
        docs.push(doc);
        for (var i = 0; i < current.frames.length; i += 1) {
          try {
            collect(current.frames[i]);
          } catch (_) {
          }
        }
      } catch (_) {
      }
    }
    collect(win);
    return docs;
  }
  function watchPage(win, callback, options) {
    var Observer = win.MutationObserver;
    if (typeof Observer !== "function") {
      var legacyTimer = win.setInterval(callback, options.legacyIntervalMs);
      return function() {
        win.clearInterval(legacyTimer);
      };
    }
    var entries = /* @__PURE__ */ new Map();
    var state = win.__MBG_PAGE_WATCH_STATE || { running: 0, observers: [] };
    win.__MBG_PAGE_WATCH_STATE = state;
    var fallbacks = state.fallbacks || (state.fallbacks = {});
    var pending = state.pending || (state.pending = /* @__PURE__ */ new Set());
    var disposed = false;
    var running = false;
    function runBatch(runs) {
      var docs;
      runs.forEach(function(registeredRun) {
        if (!docs) docs = collectPageDocuments(win);
        if (registeredRun(docs)) docs = void 0;
      });
    }
    function schedule() {
      if (disposed || running || state.running) return;
      pending.add(run);
      if (state.timer !== void 0) return;
      state.timer = win.setTimeout(function() {
        state.timer = void 0;
        var runs = Array.from(pending);
        pending.clear();
        runBatch(runs);
      }, 100);
    }
    function unschedule() {
      pending.delete(run);
      if (!pending.size && state.timer !== void 0) {
        win.clearTimeout(state.timer);
        state.timer = void 0;
      }
    }
    function sync(docs) {
      const current = new Set(docs);
      entries.forEach(function(entry, doc) {
        if (!current.has(doc) || entry.root !== doc.documentElement) {
          remove(entry);
          entries.delete(doc);
        }
      });
      docs.forEach(function(doc) {
        if (!doc.documentElement || entries.has(doc)) return;
        try {
          var observer = new Observer(function() {
            if (options.onMutation) options.onMutation(doc);
            schedule();
          });
          observer.observe(doc.documentElement, { childList: true, subtree: true, characterData: true, attributes: true });
          doc.addEventListener("load", schedule, true);
          doc.addEventListener("input", schedule, true);
          doc.addEventListener("change", schedule, true);
          entries.set(doc, { doc, root: doc.documentElement, observer });
          state.observers.push(observer);
        } catch (_) {
        }
      });
    }
    function remove(entry) {
      entry.observer.disconnect();
      var index = state.observers.indexOf(entry.observer);
      if (index >= 0) state.observers.splice(index, 1);
      entry.doc.removeEventListener("load", schedule, true);
      entry.doc.removeEventListener("input", schedule, true);
      entry.doc.removeEventListener("change", schedule, true);
    }
    function run(docs) {
      if (disposed) return false;
      unschedule();
      sync(docs || collectPageDocuments(win));
      running = true;
      state.running += 1;
      var changed = false;
      try {
        callback();
      } catch (_) {
      } finally {
        state.observers.forEach(function(observer) {
          if (observer.takeRecords().length) changed = true;
        });
        state.running -= 1;
        running = false;
      }
      return changed;
    }
    sync(collectPageDocuments(win));
    var fallbackKey = String(options.fallbackMs);
    var fallback = fallbacks[fallbackKey];
    if (!fallback) {
      fallback = { timer: win.setInterval(function() {
        runBatch(fallback.runs.slice());
      }, options.fallbackMs), runs: [] };
      fallbacks[fallbackKey] = fallback;
    }
    fallback.runs.push(run);
    return function() {
      if (disposed) return;
      disposed = true;
      unschedule();
      var index = fallback.runs.indexOf(run);
      if (index >= 0) fallback.runs.splice(index, 1);
      if (!fallback.runs.length) {
        win.clearInterval(fallback.timer);
        delete fallbacks[fallbackKey];
      }
      entries.forEach(remove);
      entries.clear();
      if (!state.observers.length && !Object.keys(fallbacks).length) delete win.__MBG_PAGE_WATCH_STATE;
    };
  }

  // web_scripts/src/shared/main_frame_document.ts
  function mainFrameDocument() {
    try {
      var frame = document.getElementById("main-frame-if");
      return frame && frame.contentWindow && frame.contentWindow.document || null;
    } catch (e) {
      return null;
    }
  }

  // web_scripts/src/shared/report_layout.ts
  function installReportLayout(doc) {
    if (!doc.head || doc.getElementById("mbg-report-layout")) return;
    const style = doc.createElement("style");
    style.id = "mbg-report-layout";
    style.media = "screen";
    const row = "#enqListForm table:nth-of-type(2) > tbody > tr:is(thead ~ tbody > tr, :not(:first-child)):has(> td:nth-child(8))";
    const list = "#enqListForm ul.campussmart-list li:not(.header)";
    style.textContent = `
    ${row} { height: 52px !important; }
    ${row} > td {
      padding-block: 6px !important;
      line-height: 1.4 !important;
      vertical-align: middle !important;
    }
    ${list}:has(span.h3):not(:has(tr)),
    ${list} tr:has(span.h3) > td {
      box-sizing: border-box;
      min-height: 52px;
      padding-block: 10px !important;
    }
    ${list} tr:has(span.h3) { height: 52px !important; }
    ${row} :is(button, input[type=button], input[type=submit]),
    ${list}:has(span.h3) :is(button, input[type=button], input[type=submit]) {
      min-height: 30px !important;
    }
  `;
    doc.head.appendChild(style);
  }

  // web_scripts/node_modules/lucide/dist/esm/defaultAttributes.mjs
  var defaultAttributes = {
    xmlns: "http://www.w3.org/2000/svg",
    width: 24,
    height: 24,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "currentColor",
    "stroke-width": 2,
    "stroke-linecap": "round",
    "stroke-linejoin": "round"
  };

  // web_scripts/node_modules/lucide/dist/esm/createElement.mjs
  var createSVGElement = ([tag, attrs, children]) => {
    const element = document.createElementNS("http://www.w3.org/2000/svg", tag);
    Object.keys(attrs).forEach((name) => {
      element.setAttribute(name, String(attrs[name]));
    });
    if (children == null ? void 0 : children.length) {
      children.forEach((child) => {
        const childElement = createSVGElement(child);
        element.appendChild(childElement);
      });
    }
    return element;
  };
  var createElement = (iconNode, customAttrs = {}) => {
    const tag = "svg";
    const attrs = __spreadValues(__spreadValues({}, defaultAttributes), customAttrs);
    return createSVGElement([tag, attrs, iconNode]);
  };

  // web_scripts/src/shared/design.ts
  var designPalette = `
  --mbg-preview-surface-rgb: 249, 249, 249;
  --mbg-preview-surface: rgb(var(--mbg-preview-surface-rgb));
  --mbg-preview-background: #fff;
  --mbg-preview-container: #eee;
  --mbg-preview-on-surface: #1b1b1b;
  --mbg-preview-divider-rgb: 198, 198, 198;
  --mbg-preview-divider: rgb(var(--mbg-preview-divider-rgb));
  --mbg-preview-primary: #276749;
  --mbg-preview-on-primary: #fff;
  --mbg-preview-hover: rgba(27, 27, 27, .08);
  --mbg-preview-error: #b00020;
  --mbg-preview-font: "Segoe UI", "Yu Gothic UI", "Meiryo UI", "Hiragino Sans", "Noto Sans CJK JP", sans-serif;
`;
  var controls = `
  /* Lucide Icons (ISC) and icons derived from Feather (MIT)

  Copyright (c) 2026 Lucide Icons and Contributors

  Permission to use, copy, modify, and/or distribute this software for any
  purpose with or without fee is hereby granted, provided that the above
  copyright notice and this permission notice appear in all copies.

  THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
  WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
  MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
  ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
  WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
  ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
  OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

  Copyright (c) 2013-present Cole Bemis

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE. */

  .mbg-design {
    ${designPalette}
    color: var(--mbg-preview-on-surface);
    font: 13px/1.4 var(--mbg-preview-font);
  }
  :is(.mbg-design-surface, .mbg-design-glass) {
    box-sizing: border-box;
    background: var(--mbg-preview-surface);
    border: 1px solid var(--mbg-preview-divider);
    border-radius: 8px;
  }
  .mbg-design-surface[data-mbg-upload-compression-owned]:empty { display: none; }
  :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button) {
    box-sizing: border-box;
    flex: none;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    border-radius: 8px;
    color: var(--mbg-preview-on-surface);
    font: 13px/1.4 var(--mbg-preview-font);
    cursor: pointer;
  }
  .mbg-design-button {
    min-height: 30px;
    gap: 6px;
    padding: 3px 10px;
    border: 1px solid var(--mbg-preview-divider);
    background: var(--mbg-preview-background);
    vertical-align: middle;
  }
  :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button.mbg-design-icon) {
    width: 36px;
    height: 36px;
    padding: 0;
    border: 0;
    background: transparent;
  }
  :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button)[hidden] { display: none; }
  :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button):disabled { opacity: .38; cursor: default; }
  :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button):enabled:hover { background: var(--mbg-preview-hover); }
  :is(.mbg-preview-dialog .mbg-preview-button--primary, .mbg-design-button.mbg-design-primary) {
    background: var(--mbg-preview-primary);
    color: var(--mbg-preview-on-primary);
    border-color: var(--mbg-preview-primary);
  }
  :is(.mbg-preview-dialog .mbg-preview-button--primary, .mbg-design-button.mbg-design-primary):enabled:hover {
    background: linear-gradient(var(--mbg-preview-hover), var(--mbg-preview-hover)) var(--mbg-preview-primary);
  }
  @media (prefers-reduced-motion: no-preference) {
    :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button) {
      transition: background-color .15s ease-out, border-color .15s ease-out,
        color .15s ease-out, opacity .15s ease-out, transform .15s ease-out;
    }
    :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button):enabled:active {
      transform: scale(.97);
      transition-duration: .05s;
    }
    :is(.mbg-preview-dialog .mbg-preview-button, .mbg-design-button) svg {
      transition: fill .15s ease-out;
    }
    :is(.mbg-preview-dialog .mbg-preview-field, .mbg-design-field) {
      transition: border-color .15s ease-out;
    }
    .mbg-preview-dialog::before { animation: mbg-design-fade .18s ease-out; }
    .mbg-design-popup,
    .mbg-preview-dialog > .mbg-preview-bar { animation: mbg-design-enter .2s cubic-bezier(.2, 0, 0, 1); }
  }
  @keyframes mbg-design-fade { from { opacity: 0; } }
  @keyframes mbg-design-enter { from { opacity: 0; transform: translateY(-6px); } }
  .mbg-design-button[aria-pressed="true"] {
    color: var(--mbg-preview-primary);
  }
  .mbg-design-button[aria-pressed="true"] svg { fill: currentColor; }
  :is(.mbg-preview-dialog .mbg-preview-field, .mbg-design-field) {
    box-sizing: border-box;
    min-width: 0;
    height: 32px;
    padding: 0 8px;
    font: inherit;
    border: 1px solid var(--mbg-preview-divider);
    border-radius: 8px;
    background: var(--mbg-preview-background);
    color: var(--mbg-preview-on-surface);
  }
  :is(.mbg-preview-dialog .mbg-preview-button, .mbg-preview-dialog .mbg-preview-field,
      .mbg-design-button, .mbg-design-field):focus-visible {
    outline: 2px solid var(--mbg-preview-primary);
    outline-offset: 1px;
  }
  .mbg-design-glass {
    --mbg-preview-glass-active: #e5efe8;
    border-color: rgba(255, 255, 255, .6);
    box-shadow: 0 0 0 1px rgba(var(--mbg-preview-divider-rgb), .55),
      0 3px 12px rgba(27, 27, 27, .11);
  }
  .mbg-preview-dialog { --mbg-preview-dialog-background: transparent; }
  .mbg-preview-dialog::before {
    content: "";
    position: absolute;
    inset: 0;
    z-index: -1;
    pointer-events: none;
    background: rgba(0, 0, 0, .22);
    -webkit-backdrop-filter: blur(4px);
    backdrop-filter: blur(4px);
  }
  .mbg-preview-dialog > .mbg-preview-content {
    background: var(--mbg-preview-background);
  }
  .mbg-preview-dialog > .mbg-preview-bar {
    position: relative;
    z-index: 1;
    border-radius: 0;
  }
  .mbg-preview-dialog .mbg-preview-button.mbg-design-glass {
    border: 1px solid rgba(255, 255, 255, .6);
    background: var(--mbg-preview-surface);
    vertical-align: middle;
  }
  @supports ((backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px))) {
    .mbg-design-glass,
    .mbg-preview-dialog .mbg-preview-button.mbg-design-glass {
      --mbg-preview-glass-active: rgba(225, 239, 230, .88);
      background: rgba(var(--mbg-preview-surface-rgb), .86);
      -webkit-backdrop-filter: blur(16px) saturate(1.4);
      backdrop-filter: blur(16px) saturate(1.4);
    }
  }
  @supports not ((backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px))) {
    .mbg-design-glass { background: var(--mbg-preview-surface); }
  }
  .mbg-preview-dialog .mbg-preview-button.mbg-design-glass:enabled:hover {
    background: var(--mbg-preview-surface);
  }
  @media (prefers-reduced-transparency: reduce), (prefers-contrast: more) {
    .mbg-design-glass,
    .mbg-preview-dialog .mbg-preview-button.mbg-design-glass {
      --mbg-preview-glass-active: #e5efe8;
      background: var(--mbg-preview-surface);
      border-color: var(--mbg-preview-divider);
    }
    .mbg-design-glass,
    .mbg-preview-dialog .mbg-preview-button.mbg-design-glass,
    .mbg-preview-dialog::before {
      -webkit-backdrop-filter: none;
      backdrop-filter: none;
    }
  }
`;
  var styleKey = /* @__PURE__ */ Symbol.for("mbg.injected-design.styles");
  function installDesignStyles(doc) {
    var _a;
    const target = doc;
    if (target[styleKey]) return;
    const Sheet = (_a = doc.defaultView) == null ? void 0 : _a.CSSStyleSheet;
    if (Sheet && "adoptedStyleSheets" in doc && "replaceSync" in Sheet.prototype) {
      const sheet = new Sheet();
      sheet.replaceSync(controls);
      doc.adoptedStyleSheets = [...doc.adoptedStyleSheets, sheet];
    } else if (doc.head) {
      const style = doc.createElement("style");
      style.textContent = controls;
      doc.head.appendChild(style);
    }
    target[styleKey] = true;
  }
  function lucideIcon(icon, size = 20) {
    return createElement(icon, {
      width: size,
      height: size,
      "aria-hidden": "true",
      focusable: "false"
    });
  }
  function styleInjected(element, doc, kind, primary = false) {
    const classes = kind === "icon" ? "mbg-design-button mbg-design-icon" : "mbg-design-" + kind;
    element.className = [element.className, "mbg-design", classes, primary ? "mbg-design-primary" : ""].filter(Boolean).join(" ");
    installDesignStyles(doc);
  }
  function injectedButton(doc, label, options = {}) {
    const button = doc.createElement("button");
    button.type = "button";
    if (options.icon) {
      button.title = label;
      button.setAttribute("aria-label", label);
      button.appendChild(lucideIcon(options.icon));
    } else {
      button.textContent = label;
    }
    styleInjected(button, doc, options.icon ? "icon" : "button", options.primary);
    return button;
  }

  // web_scripts/src/report_sorter/main.ts
  function reportSorter() {
    var version = 10;
    var pendingButtonId = "mbg-report-pending-button";
    var mobileButtonId = "mbg-report-mobile-pending-button";
    function normalizeInitialSort(value) {
      return value === "original" || value === "title" || value === "courseNumber" || value === "pending" ? value : "deadline";
    }
    var initialSort = normalizeInitialSort(typeof __mbgConfig === "object" && __mbgConfig ? __mbgConfig.initialSort : void 0);
    if (window.__MBG_REPORT_SORTER_VERSION === version) {
      if (window.__MBG_REPORT_SORTER_UPDATE) {
        window.__MBG_REPORT_SORTER_UPDATE(initialSort);
      }
      return;
    }
    window.__MBG_REPORT_SORTER_VERSION = version;
    var sortedTables = /* @__PURE__ */ new WeakMap();
    var manualSort = /* @__PURE__ */ new WeakMap();
    var descending = false;
    function reportTable() {
      var doc = mainFrameDocument() || document;
      return doc.querySelector("#enqListForm table:nth-of-type(2)") || document.querySelector("#enqListForm table:nth-of-type(2)");
    }
    function textOf(element) {
      return (element && (element.innerText || element.textContent) || "").replace(/\s+/g, " ").trim();
    }
    var reportDate = /(?:^|[^\d/.年-])(?:(\d{4})[/.年-])?(\d{1,2})[/.月-](\d{1,2})(?!\d)日?\s*(?:[（(][月火水木金土日][）)]\s*)?/;
    var reportTime = /^(\d{1,2})(?::(\d{2})(?::(\d{2}))?|時(?:(\d{1,2})分)?)(?![\d:時分])/;
    function reportPeriod(text, includeOpening = false) {
      var _a;
      var normalized = text.replace(/[０-９／：．－　−]/g, function(character) {
        if (character === "−") return "-";
        return character === "　" ? " " : String.fromCharCode(character.charCodeAt(0) - 65248);
      });
      var parts = normalized.split(/[～〜~–]|から|\s+-\s+|[-\s](?=\s*(?:\d{4}[/.年-]|\d{1,2}[/月]))/);
      var end = parts.pop() || "";
      var start = (_a = parts[0]) == null ? void 0 : _a.match(reportDate);
      function timestamp(match, closing) {
        if (!match) return Infinity;
        var year = +(match[1] || (start == null ? void 0 : start[1]) || 0);
        var month = +match[2], day = +match[3];
        if (!year || month < 1 || month > 12 || day < 1) return Infinity;
        if (!match[1] && start && month < +start[2]) year++;
        var tail = match.input.slice(match.index + match[0].length);
        var time = tail.match(reportTime);
        if (!time && tail && tail !== "まで") return Infinity;
        var hour = time ? +time[1] : closing ? 23 : 0;
        var minute = time ? +(time[2] || time[4] || 0) : closing ? 59 : 0;
        var second = +((time == null ? void 0 : time[3]) || 0);
        if (hour > 24 || minute > 59 || second > 59 || hour === 24 && (minute || second)) return Infinity;
        var date = new Date(Date.UTC(year, month - 1, day));
        if (date.getUTCDate() !== day) return Infinity;
        if (closing && !(time == null ? void 0 : time[3])) second = 59;
        return date.getTime() + ((hour * 60 + minute) * 60 + second) * 1e3;
      }
      return {
        opening: includeOpening ? timestamp(start, false) : Infinity,
        deadline: timestamp(end.match(reportDate), true)
      };
    }
    function statusRank(row) {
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
    function japanNowValue() {
      return Math.floor(Date.now() / 1e3) * 1e3 + 9 * 60 * 60 * 1e3;
    }
    function pendingOrder(status, period, now) {
      if (!/未提出|未回答|未解答|一時保存|not\s+(?:submitted|answered)|temporarily saved/i.test(status)) {
        return { rank: 2, time: Infinity, deadline: Infinity };
      }
      var { opening, deadline } = reportPeriod(period, true);
      if (deadline < now) return { rank: 3, time: Infinity, deadline: Infinity };
      if (Number.isFinite(opening) && opening > now) return { rank: 1, time: opening, deadline };
      return { rank: 0, time: deadline, deadline };
    }
    function comparePending(a, b) {
      return a.rank - b.rank || a.time - b.time || a.deadline - b.deadline || 0;
    }
    function sortPendingTable(table) {
      var rows = bodyRows(table);
      var now = japanNowValue();
      var sorted = rows.map((row) => ({
        row,
        order: pendingOrder(textOf(row.cells[2]), textOf(row.cells[7]), now)
      })).sort((a, b) => comparePending(a.order, b.order)).map((entry) => entry.row);
      if (sorted.some((row, index) => row !== rows[index])) rewriteRows(table, sorted);
    }
    function sortPendingMobile(form) {
      var now = japanNowValue();
      form.querySelectorAll("ul.campussmart-list").forEach((group) => {
        var siblings = /* @__PURE__ */ new Map();
        group.querySelectorAll("span.h3").forEach((title) => {
          var item = title.closest("li");
          var node = (item == null ? void 0 : item.querySelectorAll("span.h3").length) === 1 ? item : title.closest("tr");
          if (!(node == null ? void 0 : node.parentElement) || !group.contains(node) || node.matches("li.header") || node.querySelectorAll("span.h3").length !== 1) return;
          var text = textOf(title.closest("td") || node);
          var status = (text.match(/状態[：:]\s*(.+)$/) || [])[1] || "";
          var period = (text.match(/実施期間[：:]\s*(.+?)(?:\s*状態[：:]|$)/) || [])[1] || "";
          var entries = siblings.get(node.parentElement) || [];
          entries.push({ node, order: pendingOrder(status, period, now) });
          siblings.set(node.parentElement, entries);
        });
        siblings.forEach((entries) => {
          var sorted = entries.slice().sort((a, b) => comparePending(a.order, b.order));
          if (sorted.every((entry, index) => entry === entries[index])) return;
          var slots = entries.map(({ node }) => {
            var slot = form.ownerDocument.createComment("");
            node.before(slot);
            return slot;
          });
          slots.forEach((slot, index) => slot.replaceWith(sorted[index].node));
        });
      });
    }
    function updateMobile() {
      var doc = mainFrameDocument() || document;
      const form = doc.querySelector("#enqListForm");
      if (!form) return false;
      var button = form.querySelector("#" + mobileButtonId);
      if (!form.querySelector("ul.campussmart-list span.h3")) {
        button == null ? void 0 : button.remove();
        return false;
      }
      installReportLayout(doc);
      if (!button) {
        button = injectedButton(doc, "未提出優先");
        button.id = mobileButtonId;
        button.setAttribute("data-mbg-report-sorter-owned", "true");
        button.addEventListener("click", () => sortPendingMobile(form));
        form.prepend(button);
      }
      if (initialSort === "pending") sortPendingMobile(form);
      return true;
    }
    function bodyRows(table) {
      return Array.prototype.slice.call(table.rows, 1);
    }
    function rewriteRows(table, rows) {
      var parent = table.tBodies && table.tBodies.length ? table.tBodies[0] : table;
      for (var i = 0; i < rows.length; i += 1) {
        parent.appendChild(rows[i]);
      }
      colorTemporarySaved(table);
    }
    function colorTemporarySaved(table) {
      var rows = bodyRows(table);
      for (var i = 0; i < rows.length; i += 1) {
        var cell = rows[i].cells[2];
        if (!cell) {
          continue;
        }
        if (/一時保存|Temporarily saved/i.test(textOf(cell))) {
          cell.style.color = "blue";
        }
      }
    }
    function sortByDate() {
      var table = reportTable();
      if (!table) {
        return;
      }
      var now = japanNowValue();
      var rows = bodyRows(table).map((row) => {
        var { deadline } = reportPeriod(textOf(row.cells[7]));
        return { row, deadline, expired: Number(deadline > 0 && deadline < now), rank: statusRank(row) };
      });
      rows.sort((a, b) => (descending ? -1 : 1) * (a.expired - b.expired || a.rank - b.rank || a.deadline - b.deadline));
      rewriteRows(table, rows.map((entry) => entry.row));
    }
    function sortByText(column, numeric) {
      var table = reportTable();
      if (!table) return;
      var collator = new Intl.Collator("ja", { numeric });
      var rows = bodyRows(table).map((row) => ({ row, value: textOf(row.cells[column]) }));
      rows.sort((a, b) => (descending ? -1 : 1) * collator.compare(a.value, b.value));
      rewriteRows(table, rows.map((entry) => entry.row));
    }
    function sortByNumber() {
      sortByText(3, true);
    }
    function sortByTitle() {
      sortByText(1, false);
    }
    function addButton(id, label, handler) {
      var target = document.getElementById("tabmenutable");
      if (!target || document.getElementById(id)) {
        return;
      }
      var button = injectedButton(document, label);
      button.id = id;
      button.setAttribute("data-mbg-report-sorter-owned", "true");
      button.style.margin = "2px";
      button.addEventListener("click", (event) => {
        var table = reportTable();
        if (!table) return;
        var previous = manualSort.get(table);
        descending = (previous == null ? void 0 : previous.kind) === id ? !previous.descending : false;
        manualSort.set(table, { kind: id, descending });
        handler.call(button, event);
      });
      target.appendChild(button);
    }
    function update(nextInitialSort) {
      if (nextInitialSort !== void 0) initialSort = normalizeInitialSort(nextInitialSort);
      var table = reportTable();
      if (!table) {
        ["mbg-report-title-button", "mbg-report-number-button", "mbg-report-date-button", pendingButtonId].forEach(function(id) {
          var button = document.getElementById(id);
          if (button && button.getAttribute("data-mbg-report-sorter-owned") === "true") {
            button.remove();
          }
        });
        return updateMobile();
      }
      installReportLayout(table.ownerDocument || document);
      addButton("mbg-report-title-button", "タイトル順", sortByTitle);
      addButton("mbg-report-number-button", "開講番号順", sortByNumber);
      addButton("mbg-report-date-button", "提出期間順", sortByDate);
      addButton(pendingButtonId, "未提出優先", () => {
        var currentTable = reportTable();
        if (currentTable) sortPendingTable(currentTable);
      });
      colorTemporarySaved(table);
      var rows = bodyRows(table);
      var previousRows = sortedTables.get(table);
      if (!previousRows || previousRows.size !== rows.length || rows.some((row) => !previousRows.has(row))) {
        sortedTables.set(table, new Set(rows));
        manualSort.delete(table);
        descending = false;
        switch (initialSort) {
          case "original":
            break;
          case "title":
            sortByTitle();
            break;
          case "courseNumber":
            sortByNumber();
            break;
          case "pending":
            sortPendingTable(table);
            break;
          default:
            sortByDate();
        }
      }
      return true;
    }
    window.__MBG_REPORT_SORTER_UPDATE = update;
    update();
    window.clearInterval(window.__MBG_REPORT_SORTER_INTERVAL);
    if (window.__MBG_REPORT_SORTER_WATCH_DISPOSE) window.__MBG_REPORT_SORTER_WATCH_DISPOSE();
    window.__MBG_REPORT_SORTER_WATCH_DISPOSE = watchPage(window, update, { fallbackMs: 5e3, legacyIntervalMs: 500 });
  }
  reportSorter();
})();
})(''';
const String _gakujoReportSorterJsSuffix = r''');
''';
