// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/gpa_display/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoGpaDisplayJs = r'''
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

  // web_scripts/src/shared/frame_documents.ts
  function collectFrameDocuments() {
    var documents = [];
    function collect(win) {
      try {
        if (win.document) {
          documents.push(win.document);
        }
        for (var i = 0; i < win.frames.length; i += 1) {
          collect(win.frames[i]);
        }
      } catch (e) {
      }
    }
    collect(window);
    return documents;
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

  // web_scripts/src/gpa_display/main.ts
  function gpaDisplay() {
    var version = 12;
    if (window.__MBG_GPA_DISPLAY_VERSION === version) {
      if (window.__MBG_UPDATE_GPA_DISPLAY) {
        window.__MBG_UPDATE_GPA_DISPLAY();
      }
      return;
    }
    window.__MBG_GPA_DISPLAY_VERSION = version;
    window.clearTimeout(window.__MBG_GPA_DISPLAY_TIMER);
    var previousStartupTimers = window.__MBG_GPA_DISPLAY_STARTUP_TIMERS || [];
    for (var timerIndex = 0; timerIndex < previousStartupTimers.length; timerIndex += 1) {
      window.clearTimeout(previousStartupTimers[timerIndex]);
    }
    window.__MBG_GPA_DISPLAY_STARTUP_TIMERS = [];
    if (window.__MBG_GPA_DISPLAY_WATCH_DISPOSE) window.__MBG_GPA_DISPLAY_WATCH_DISPOSE();
    window.clearInterval(window.__MBG_GPA_DISPLAY_INTERVAL);
    if (window.__MBG_GPA_DISPLAY_OBSERVERS) {
      for (var observerIndex = 0; observerIndex < window.__MBG_GPA_DISPLAY_OBSERVERS.length; observerIndex += 1) {
        window.__MBG_GPA_DISPLAY_OBSERVERS[observerIndex].disconnect();
      }
    }
    window.__MBG_GPA_DISPLAY_OBSERVERS = [];
    window.__MBG_GPA_DISPLAY_OBSERVED_DOCUMENTS = [];
    var gradeTableSearchCache = /* @__PURE__ */ new WeakMap();
    function textOf(element) {
      return (element && (element.innerText || element.textContent) || "").replace(/\s+/g, "").trim();
    }
    function labelOf(element) {
      if (!element) {
        return "";
      }
      var clone = element.cloneNode(true);
      var displays = clone.querySelectorAll(".mbg-gpa-display");
      for (var i = 0; i < displays.length; i += 1) {
        displays[i].remove();
      }
      var text = textOf(clone).replace(/[Ａ-Ｚａ-ｚ０-９]/g, function(ch) {
        return String.fromCharCode(ch.charCodeAt(0) - 65248);
      }).replace(/．/g, ".").toUpperCase();
      return text.replace(/GPA:?\d*(?:\.\d+)?/g, "");
    }
    function toAsciiNumber(text) {
      return (text || "").replace(/[０-９]/g, function(ch) {
        return String.fromCharCode(ch.charCodeAt(0) - 65248);
      }).replace(/[．]/g, ".").replace(/,/g, "").trim();
    }
    function numberFromCell(cell) {
      var match = toAsciiNumber(textOf(cell)).match(/-?\d+(?:\.\d+)?/);
      if (!match) {
        return NaN;
      }
      return Number(match[0]);
    }
    function collectDocuments() {
      var documents = collectFrameDocuments();
      try {
        var mainFrame = window.document.getElementById("main-frame-if");
        if (mainFrame && mainFrame.contentWindow && mainFrame.contentWindow.document) {
          documents.push(mainFrame.contentWindow.document);
        }
      } catch (e) {
      }
      return documents;
    }
    function expandedCells(row) {
      var slots = [];
      var cells = row ? row.children : [];
      for (var i = 0; i < cells.length; i += 1) {
        var span = Number(cells[i].getAttribute("colspan") || "1");
        if (!isFinite(span) || span < 1 || span > 100 || Math.floor(span) !== span) {
          span = 1;
        }
        for (var j = 0; j < span; j += 1) {
          slots.push(cells[i]);
        }
      }
      return slots;
    }
    function findGradeTable(documentRef) {
      var tableCount = documentRef.getElementsByTagName("table").length;
      var rowCount = documentRef.getElementsByTagName("tr").length;
      var previous = gradeTableSearchCache.get(documentRef);
      if (previous && !previous.found && previous.tableCount === tableCount && previous.rowCount === rowCount) {
        return null;
      }
      var gradeTable = searchGradeTable(documentRef);
      gradeTableSearchCache.set(documentRef, {
        tableCount,
        rowCount,
        found: !!gradeTable
      });
      return gradeTable;
    }
    function searchGradeTable(documentRef) {
      var directTable = directGradeTable(documentRef);
      if (directTable) {
        return directTable;
      }
      var tables = documentRef.querySelectorAll("table");
      for (var tableIndex = 0; tableIndex < tables.length; tableIndex += 1) {
        var rows = tables[tableIndex].querySelectorAll("tr");
        for (var rowIndex = 0; rowIndex < rows.length; rowIndex += 1) {
          var cells = expandedCells(rows[rowIndex]);
          var unitIndex = -1;
          var gpIndex = -1;
          var numberIndex = -1;
          var openNumberIndex = -1;
          var scoreIndex = -1;
          var labels = [];
          for (var cellIndex = 0; cellIndex < cells.length; cellIndex += 1) {
            var label = labelOf(cells[cellIndex]);
            labels.push(label);
            if (isNumberLabel(label)) {
              numberIndex = cellIndex;
            } else if (label.indexOf("開講番号") >= 0) {
              openNumberIndex = cellIndex;
            } else if (isScoreLabel(label)) {
              scoreIndex = cellIndex;
            } else if (label.indexOf("単位数") >= 0) {
              unitIndex = cellIndex;
            } else if (label === "GP") {
              gpIndex = cellIndex;
            }
          }
          if (unitIndex >= 0 && gpIndex >= 0 && labels.join("|").indexOf("科目") >= 0 && labels.join("|").indexOf("得点") >= 0 && labels.join("|").indexOf("評価") >= 0) {
            return {
              table: tables[tableIndex],
              headerCell: cells[gpIndex],
              headerRowIndex: rowIndex,
              numberIndex,
              openNumberIndex,
              scoreIndex,
              unitIndex,
              gpIndex
            };
          }
        }
      }
      return null;
    }
    function directGradeTable(documentRef) {
      try {
        var table = documentRef.querySelector("#taniReferListForm+table");
        if (!table || !table.rows || !table.rows.length) {
          return null;
        }
        var headerCells = table.rows[0].cells;
        if (!headerCells || headerCells.length <= 12) {
          return null;
        }
        if (labelOf(headerCells[12]) !== "GP") {
          return null;
        }
        return {
          table,
          headerCell: headerCells[12],
          headerRowIndex: 0,
          numberIndex: 0,
          openNumberIndex: 3,
          scoreIndex: 9,
          unitIndex: 8,
          gpIndex: 12,
          useDirectCells: true
        };
      } catch (e) {
        return null;
      }
    }
    function isNumberLabel(label) {
      return label === "NO." || label === "NO" || label === "番号";
    }
    function isScoreLabel(label) {
      return label === "得点" || label === "評点" || label === "点" || label.indexOf("得点") >= 0 || label.indexOf("評点") >= 0;
    }
    function removeGpaDisplay(headerCell) {
      if (!headerCell) {
        return;
      }
      var displays = headerCell.querySelectorAll(".mbg-gpa-display");
      for (var i = 0; i < displays.length; i += 1) {
        displays[i].remove();
      }
    }
    function renderGpaDisplay(headerCell, gpa, credits) {
      var text = "GPA:" + gpa.toFixed(4);
      var title = "GPがある科目の加重平均 GPA: " + gpa.toFixed(4) + " / 対象単位数: " + credits.toFixed(1);
      var display = headerCell.querySelector(".mbg-gpa-display");
      if (display) {
        display.setAttribute("data-mbg-gpa-display-owned", "true");
      }
      if (display && display.textContent === text && display.title === title) {
        return;
      }
      if (display) {
        display.textContent = text;
        display.title = title;
        return;
      }
      display = headerCell.ownerDocument.createElement("div");
      display.className = "mbg-gpa-display";
      display.setAttribute("data-mbg-gpa-display-owned", "true");
      styleInjected(display, headerCell.ownerDocument, "text");
      display.textContent = text;
      display.title = title;
      display.style.marginTop = "1px";
      display.style.padding = "0";
      display.style.fontSize = "10px";
      display.style.fontWeight = "700";
      display.style.lineHeight = "1.1";
      display.style.whiteSpace = "nowrap";
      display.style.display = "block";
      headerCell.appendChild(display);
    }
    function rewriteRows(table, rows) {
      var parent = table.tBodies && table.tBodies.length ? table.tBodies[0] : table;
      for (var i = 0; i < rows.length; i += 1) {
        parent.appendChild(rows[i]);
      }
    }
    function cellsForGradeRow(row, gradeTable) {
      return gradeTable.useDirectCells ? row.cells : expandedCells(row);
    }
    function compareNumbers(left, right) {
      var leftFinite = isFinite(left);
      var rightFinite = isFinite(right);
      if (leftFinite && rightFinite) {
        return left - right;
      }
      if (leftFinite) {
        return -1;
      }
      if (rightFinite) {
        return 1;
      }
      return 0;
    }
    function sortGradeRows(column, valueOf, compare) {
      var documents = collectDocuments();
      for (var i = 0; i < documents.length; i += 1) {
        const gradeTable = findGradeTable(documents[i]);
        if (!gradeTable) continue;
        const index = column(gradeTable);
        if (index < 0) return;
        var rows = Array.prototype.slice.call(
          gradeTable.table.rows,
          gradeTable.headerRowIndex + 1
        );
        var keyed = rows.map((row) => ({
          row,
          value: valueOf(cellsForGradeRow(row, gradeTable)[index])
        }));
        keyed.sort((a, b) => compare(a.value, b.value));
        rewriteRows(gradeTable.table, keyed.map((entry) => entry.row));
        updateDocument(documents[i]);
        return;
      }
    }
    function sortByNumber() {
      sortGradeRows((gradeTable) => gradeTable.numberIndex, numberFromCell, compareNumbers);
    }
    function sortByOpenNumber() {
      sortGradeRows((gradeTable) => gradeTable.openNumberIndex, textOf, new Intl.Collator("ja").compare);
    }
    function sortByScore() {
      sortGradeRows((gradeTable) => gradeTable.scoreIndex, numberFromCell, compareNumbers);
    }
    function addGradeSortButton(id, label, handler) {
      var target = document.getElementById("tabmenutable");
      if (!target || document.getElementById(id)) {
        return;
      }
      var button = injectedButton(document, label);
      button.id = id;
      button.setAttribute("data-mbg-gpa-display-owned", "true");
      button.style.margin = "2px";
      button.addEventListener("click", handler);
      target.appendChild(button);
    }
    function addGradeSortButtons() {
      var documents = collectDocuments();
      var hasGradeTable = false;
      for (var i = 0; i < documents.length; i += 1) {
        if (findGradeTable(documents[i])) {
          hasGradeTable = true;
          break;
        }
      }
      if (!hasGradeTable) {
        [
          "mbg-grade-no-button",
          "mbg-grade-open-number-button",
          "mbg-grade-score-button"
        ].forEach(function(id) {
          var button = document.getElementById(id);
          if (button && button.getAttribute("data-mbg-gpa-display-owned") === "true") {
            button.remove();
          }
        });
        return;
      }
      addGradeSortButton("mbg-grade-no-button", "No.でソート", sortByNumber);
      addGradeSortButton(
        "mbg-grade-open-number-button",
        "開講番号でソート",
        sortByOpenNumber
      );
      addGradeSortButton("mbg-grade-score-button", "得点でソート", sortByScore);
    }
    function isOutsideGpa(cells) {
      for (var i = 0; i < cells.length; i += 1) {
        var text = String(cells[i] && (cells[i].innerText || cells[i].textContent) || "").replace(/\s+/g, "");
        if (/^(認定|取消|履修取消|履修中|保留)$/.test(text)) {
          return true;
        }
      }
      return false;
    }
    function isHiddenRow(row) {
      var _a;
      if (row.hasAttribute("hidden")) return true;
      var style = (_a = row.ownerDocument.defaultView) == null ? void 0 : _a.getComputedStyle(row);
      return (style == null ? void 0 : style.display) === "none" || (style == null ? void 0 : style.visibility) === "hidden" || (style == null ? void 0 : style.visibility) === "collapse";
    }
    function updateDocument(documentRef) {
      var gradeTable = findGradeTable(documentRef);
      if (!gradeTable) {
        return;
      }
      var weightedGp = 0;
      var totalCredits = 0;
      var rows = gradeTable.table.querySelectorAll("tr");
      for (var rowIndex = gradeTable.headerRowIndex + 1; rowIndex < rows.length; rowIndex += 1) {
        var row = rows[rowIndex];
        if (isHiddenRow(row)) continue;
        var cells = gradeTable.useDirectCells ? row.cells : expandedCells(row);
        var unitCell = cells[gradeTable.unitIndex];
        var gpCell = cells[gradeTable.gpIndex];
        var credits = numberFromCell(unitCell);
        var gp = numberFromCell(gpCell);
        if (!isFinite(credits) || credits <= 0 || !isFinite(gp) || isOutsideGpa(cells)) {
          continue;
        }
        weightedGp += credits * gp;
        totalCredits += credits;
      }
      if (totalCredits <= 0) {
        removeGpaDisplay(gradeTable.headerCell);
        return;
      }
      var gpa = weightedGp / totalCredits;
      renderGpaDisplay(gradeTable.headerCell, gpa, totalCredits);
      try {
        if (window.GakujoGpaReport && window.GakujoGpaReport.postMessage && window.__MBG_GPA_LAST_REPORTED !== gpa) {
          window.GakujoGpaReport.postMessage(JSON.stringify({ gpa }));
          window.__MBG_GPA_LAST_REPORTED = gpa;
        }
      } catch (e) {
      }
    }
    function updateAll() {
      var documents = collectDocuments();
      for (var i = 0; i < documents.length; i += 1) {
        updateDocument(documents[i]);
      }
      addGradeSortButtons();
    }
    window.__MBG_UPDATE_GPA_DISPLAY = updateAll;
    updateAll();
    window.__MBG_GPA_DISPLAY_STARTUP_TIMERS = [
      window.setTimeout(updateAll, 500),
      window.setTimeout(updateAll, 1500),
      window.setTimeout(updateAll, 3e3)
    ];
    window.__MBG_GPA_DISPLAY_WATCH_DISPOSE = watchPage(window, updateAll, {
      fallbackMs: 5e3,
      legacyIntervalMs: 500,
      onMutation: function(doc) {
        gradeTableSearchCache.delete(doc);
      }
    });
  }
  gpaDisplay();
})();
''';
