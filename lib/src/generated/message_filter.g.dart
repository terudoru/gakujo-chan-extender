// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/message_filter/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoMessageFilterJs(Map<String, Object?> config) =>
    _gakujoMessageFilterJsPrefix +
    jsonEncode(config) +
    _gakujoMessageFilterJsSuffix;

const String _gakujoMessageFilterJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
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
  function styleInjected(element, doc, kind, primary = false) {
    const classes = kind === "icon" ? "mbg-design-button mbg-design-icon" : "mbg-design-" + kind;
    element.className = [element.className, "mbg-design", classes, primary ? "mbg-design-primary" : ""].filter(Boolean).join(" ");
    installDesignStyles(doc);
  }

  // web_scripts/src/shared/smartphone_message_rows.ts
  function messageOnclickUrl(node) {
    var match = String(node && node.getAttribute("onclick") || "").match(/\blocation\.href\s*=\s*(['"])(.*?)\1/);
    return match ? match[2].replace(/&amp;/g, "&") : "";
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

  // web_scripts/src/shared/main_frame_document.ts
  function mainFrameDocument() {
    try {
      var frame = document.getElementById("main-frame-if");
      return frame && frame.contentWindow && frame.contentWindow.document || null;
    } catch (e) {
      return null;
    }
  }
  function mainFrameFirstDocuments() {
    var frame = mainFrameDocument();
    return frame && frame !== document ? [frame, document] : [document];
  }

  // web_scripts/src/message_filter/main.ts
  function messageFilter() {
    var version = 9;
    var keywords = __mbgConfig.keywords.map(function(keyword) {
      return String(keyword || "").trim().toLowerCase();
    }).filter(Boolean);
    var notificationKeywords = (__mbgConfig.notificationKeywords || []).map(searchText).filter(Boolean);
    var signature = JSON.stringify([keywords, notificationKeywords]);
    if (window.__MBG_MESSAGE_FILTER_VERSION === version && window.__MBG_MESSAGE_FILTER_SIGNATURE === signature) {
      if (window.__MBG_MESSAGE_FILTER_UPDATE) {
        window.__MBG_MESSAGE_FILTER_UPDATE();
      }
      return;
    }
    window.__MBG_MESSAGE_FILTER_VERSION = version;
    window.__MBG_MESSAGE_FILTER_SIGNATURE = signature;
    function compactText(element) {
      return (element && (element.innerText || element.textContent || element.value) || "").replace(/\s+/g, " ").trim();
    }
    function messageTable(doc) {
      function hasMessageRows(table) {
        return Array.from(table.querySelectorAll('a[href*="seqNo="]')).some(function(link) {
          var _a;
          return ((_a = link.closest("tr")) == null ? void 0 : _a.closest("table")) === table;
        });
      }
      var direct = doc.querySelector("table.normal:nth-child(9)");
      if (direct && hasMessageRows(direct)) return direct;
      return Array.from(doc.querySelectorAll("table")).find(function(table) {
        if (table.matches("table.keiji-normal") || table.closest("aside") || table.closest("nav") || table.closest('[id="tabmenutable"]') || !hasMessageRows(table)) return false;
        var heading = table.querySelector("tr");
        if (!heading || heading.closest("table") !== table) return false;
        var headings = Array.from(heading.children, function(cell) {
          return cell.textContent || "";
        }).join(" ");
        var caption = table.querySelector("caption");
        return /連絡通知|掲示/.test(headings) || /掲載日時/.test(headings) && /表題|差出人/.test(headings) || (caption == null ? void 0 : caption.closest("table")) === table && caption.id !== "mbg-message-search" && /連絡通知|掲示/.test(caption.textContent || "");
      }) || null;
    }
    function smartphoneMessageRows(doc) {
      var rows = [];
      var buttons = doc.querySelectorAll('div.button[onclick*="seqNo="]');
      Array.prototype.forEach.call(buttons, function(button) {
        for (var row = button.parentNode; row; row = row.parentNode) {
          if (row.tagName === "TR" && row.querySelector("td.category-frame")) {
            if (rows.indexOf(row) < 0) rows.push(row);
            break;
          }
        }
      });
      return rows;
    }
    function shouldHide(text) {
      var normalized = String(text || "").toLowerCase();
      for (var i = 0; i < keywords.length; i += 1) {
        if (normalized.indexOf(keywords[i]) >= 0) {
          return true;
        }
      }
      return false;
    }
    function updateStatus(doc, hiddenCount, listTable) {
      if (!keywords.length || hiddenCount <= 0) {
        return null;
      }
      var statusDoc = listTable ? doc : document;
      var target = listTable ? listTable.parentNode : statusDoc.getElementById("tabmenutable");
      if (!target) {
        return null;
      }
      var status = statusDoc.getElementById("mbg-message-filter-status");
      if (!status) {
        status = statusDoc.createElement("span");
        status.id = "mbg-message-filter-status";
        styleInjected(status, statusDoc, "text");
        status.style.marginLeft = "8px";
      }
      if (status.parentNode !== target) {
        if (listTable) target.insertBefore(status, listTable);
        else target.appendChild(status);
      }
      var label = "除外中: " + hiddenCount + "件";
      if (status.textContent !== label) status.textContent = label;
      return status;
    }
    function removeStaleStatuses(doc, activeStatuses) {
      ["mbg-message-filter-status", "mbg-message-search"].forEach(function(id) {
        Array.prototype.forEach.call(doc.querySelectorAll('[id="' + id + '"]'), function(status) {
          if (activeStatuses.indexOf(status) < 0) status.remove();
        });
      });
    }
    function searchText(text) {
      return text.normalize("NFKC").toLowerCase().replace(/\s+/g, " ").trim();
    }
    function searchToolbar(doc, table) {
      var _a;
      var toolbar = table.querySelector('caption[id="mbg-message-search"]');
      if (toolbar) return toolbar;
      toolbar = doc.createElement("caption");
      toolbar.id = "mbg-message-search";
      styleInjected(toolbar, doc, "text");
      toolbar.style.textAlign = "start";
      toolbar.style.padding = "6px 0";
      toolbar.style.captionSide = "top";
      var input = doc.createElement("input");
      input.type = "search";
      input.placeholder = "表題・差出人などで検索";
      input.ariaLabel = "連絡通知を検索";
      styleInjected(input, doc, "field");
      input.style.maxWidth = "100%";
      var storageKey = "mbg-message-search-query";
      try {
        input.value = window.sessionStorage.getItem(storageKey) || "";
      } catch (_) {
      }
      input.addEventListener("keydown", function(event) {
        if (event.key === "Enter" && !event.isComposing && event.keyCode !== 229) {
          event.preventDefault();
          event.stopPropagation();
        }
      });
      input.addEventListener("input", function() {
        var _a2;
        try {
          window.sessionStorage.setItem(storageKey, input.value);
        } catch (_) {
        }
        (_a2 = window.__MBG_MESSAGE_FILTER_UPDATE) == null ? void 0 : _a2.call(window);
      });
      toolbar.appendChild(input);
      var count = doc.createElement("span");
      count.ariaLive = "polite";
      count.style.marginInlineStart = "8px";
      toolbar.appendChild(count);
      if (((_a = doc.location) == null ? void 0 : _a.origin) === "https://gakujo.iess.niigata-u.ac.jp") {
        var larger = largerMessageListPage(doc, doc.location.origin + "/campusweb/");
        if (larger) {
          var hint = doc.createElement("div");
          hint.style.fontSize = "12px";
          var link = doc.createElement("a");
          link.href = larger.url;
          link.textContent = larger.count + "件表示して検索";
          hint.appendChild(link);
          toolbar.appendChild(hint);
        }
      }
      table.insertBefore(toolbar, table.firstChild);
      return toolbar;
    }
    function restoreRows(doc) {
      var hiddenRows = doc.querySelectorAll("tr[data-mbg-message-filter-display]");
      Array.prototype.forEach.call(hiddenRows, function(row) {
        var originalDisplay = row.getAttribute("data-mbg-message-filter-display");
        if (row.style.display !== originalDisplay) {
          row.style.display = originalDisplay;
        }
        row.removeAttribute("data-mbg-message-filter-display");
        if (row.getAttribute("data-mbg-message-filtered") !== "false") {
          row.setAttribute("data-mbg-message-filtered", "false");
        }
      });
    }
    function applyDocumentFilter(doc, activeStatuses) {
      var rows = smartphoneMessageRows(doc);
      var table = rows.length ? null : messageTable(doc);
      var terms = [];
      var count = null;
      if (table) {
        rows = Array.from(table.querySelectorAll("tr")).filter(function(row) {
          return row.closest("table") === table && !!row.querySelector('a[href*="seqNo="]');
        });
        var toolbar = searchToolbar(doc, table);
        activeStatuses.push(toolbar);
        var query = searchText(toolbar.querySelector("input").value);
        if (query) terms = query.split(" ");
        count = toolbar.querySelector("span");
      }
      if (!keywords.length && !terms.length) restoreRows(doc);
      if (!rows.length) {
        return false;
      }
      var listTable = table ? null : rows[0].closest("table");
      var hiddenCount = 0;
      var totalCount = 0;
      var visibleCount = 0;
      rows.forEach(function(row) {
        var originalDisplay = row.getAttribute("data-mbg-message-filter-display");
        var pageShowsRow = (originalDisplay != null ? originalDisplay : row.style.display) !== "none" && !row.hidden;
        if (pageShowsRow) totalCount += 1;
        if (!keywords.length && !terms.length) {
          if (pageShowsRow) visibleCount += 1;
          return;
        }
        var cells = row.cells;
        var text = table && (cells == null ? void 0 : cells.length) ? Array.from(cells, function(cell) {
          return (cell.textContent || "").replace(/\s+/g, " ").trim();
        }).join(" ") : compactText(row);
        var searchable = terms.length || notificationKeywords.length ? searchText(text) : "";
        var excluded = shouldHide(text) && !notificationKeywords.some(function(keyword) {
          return searchable.includes(keyword);
        });
        var hide = excluded || terms.some(function(term) {
          return !searchable.includes(term);
        });
        if (pageShowsRow && excluded) hiddenCount += 1;
        if (pageShowsRow && !hide) visibleCount += 1;
        if (hide) {
          if (originalDisplay === null) {
            originalDisplay = row.style.display || "";
            row.setAttribute("data-mbg-message-filter-display", originalDisplay);
          }
          if (row.style.display !== "none") {
            row.style.display = "none";
          }
        } else if (originalDisplay !== null) {
          if (row.style.display !== originalDisplay) {
            row.style.display = originalDisplay;
          }
          row.removeAttribute("data-mbg-message-filter-display");
        }
        var filtered = hide ? "true" : "false";
        if (row.getAttribute("data-mbg-message-filtered") !== filtered) {
          row.setAttribute("data-mbg-message-filtered", filtered);
        }
      });
      var label = totalCount + "件中" + visibleCount + "件";
      if (count && count.textContent !== label) count.textContent = label;
      var status = updateStatus(doc, hiddenCount, listTable);
      if (status) activeStatuses.push(status);
      return true;
    }
    function applyFilter() {
      var applied = false;
      var docs = mainFrameFirstDocuments();
      var activeStatuses = [];
      docs.forEach(function(doc) {
        if (applyDocumentFilter(doc, activeStatuses)) applied = true;
      });
      docs.forEach(function(doc) {
        removeStaleStatuses(doc, activeStatuses);
      });
      return applied;
    }
    window.__MBG_MESSAGE_FILTER_DISPOSE = function() {
      if (window.__MBG_MESSAGE_FILTER_WATCH_DISPOSE) window.__MBG_MESSAGE_FILTER_WATCH_DISPOSE();
      delete window.__MBG_MESSAGE_FILTER_WATCH_DISPOSE;
      window.clearInterval(window.__MBG_MESSAGE_FILTER_INTERVAL);
      mainFrameFirstDocuments().forEach(function(doc) {
        restoreRows(doc);
        removeStaleStatuses(doc, []);
      });
      delete window.__MBG_MESSAGE_FILTER_VERSION;
      delete window.__MBG_MESSAGE_FILTER_SIGNATURE;
      delete window.__MBG_MESSAGE_FILTER_UPDATE;
      delete window.__MBG_MESSAGE_FILTER_INTERVAL;
      delete window.__MBG_MESSAGE_FILTER_DISPOSE;
    };
    window.__MBG_MESSAGE_FILTER_UPDATE = applyFilter;
    applyFilter();
    window.clearInterval(window.__MBG_MESSAGE_FILTER_INTERVAL);
    if (window.__MBG_MESSAGE_FILTER_WATCH_DISPOSE) window.__MBG_MESSAGE_FILTER_WATCH_DISPOSE();
    window.__MBG_MESSAGE_FILTER_WATCH_DISPOSE = watchPage(window, applyFilter, { fallbackMs: 5e3, legacyIntervalMs: 500 });
  }
  messageFilter();
})();
})(''';
const String _gakujoMessageFilterJsSuffix = r''');
''';
