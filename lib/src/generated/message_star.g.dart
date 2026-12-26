// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/message_star/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoMessageStarJs(Map<String, Object?> config) =>
    _gakujoMessageStarJsPrefix +
    jsonEncode(config) +
    _gakujoMessageStarJsSuffix;

const String _gakujoMessageStarJsPrefix = r'''(function(__mbgConfig) {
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

  // web_scripts/node_modules/lucide/dist/esm/icons/star.mjs
  var Star = [
    [
      "path",
      {
        d: "M11.525 2.295a.53.53 0 0 1 .95 0l2.31 4.679a2.12 2.12 0 0 0 1.595 1.16l5.166.756a.53.53 0 0 1 .294.904l-3.736 3.638a2.12 2.12 0 0 0-.611 1.878l.882 5.14a.53.53 0 0 1-.771.56l-4.618-2.428a2.12 2.12 0 0 0-1.973 0L6.396 21.01a.53.53 0 0 1-.77-.56l.881-5.139a2.12 2.12 0 0 0-.611-1.879L2.16 9.795a.53.53 0 0 1 .294-.906l5.165-.755a2.12 2.12 0 0 0 1.597-1.16z"
      }
    ]
  ];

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

  // web_scripts/src/message_star/main.ts
  function messageStar() {
    var initialIds = __mbgConfig.initialIds;
    var version = 8;
    if (window.__MBG_MESSAGE_STARS_VERSION === version) {
      window.__MBG_MESSAGE_STARS_REFRESH(initialIds);
      return;
    }
    if (window.__MBG_MESSAGE_STARS_DISPOSE) window.__MBG_MESSAGE_STARS_DISPOSE();
    window.__MBG_MESSAGE_STARS_VERSION = version;
    var disposed = false;
    var ids = new Set(initialIds);
    var buttons = [];
    var buttonTargets = /* @__PURE__ */ new WeakSet();
    var styles = [];
    var lastDetailSignatures = /* @__PURE__ */ new WeakMap();
    var listDocuments = [];
    var openedMessageKey = "__MBG_MESSAGE_STARS_OPEN_MESSAGE";
    function text(node) {
      return String(node && (node.innerText || node.textContent) || "").replace(/\s+/g, " ").trim();
    }
    function title(node) {
      return text(node).replace(/\s*\[新着\]\s*$/, "");
    }
    function remember(data) {
      try {
        window.top.sessionStorage.setItem(openedMessageKey, JSON.stringify({
          keijitype: data.keijitype,
          genrecd: data.genrecd,
          seqNo: data.seqNo,
          title: data.title
        }));
      } catch (e) {
      }
    }
    function messageUrl(href, doc) {
      if (!href) return null;
      try {
        return new URL(href, doc.baseURI || "https://gakujo.iess.niigata-u.ac.jp/campusweb/");
      } catch (e) {
        return null;
      }
    }
    function identity(href, doc) {
      var url = messageUrl(href, doc);
      if (!url) return null;
      var result = {};
      for (var key of ["keijitype", "genrecd", "seqNo"]) {
        var value = url.searchParams.get(key) || "";
        if (!/^[0-9]+$/.test(value)) return null;
        result[key] = value;
      }
      return result;
    }
    function id(data) {
      return data.keijitype + "|" + data.genrecd + "|" + data.seqNo;
    }
    function send(action, data) {
      if (disposed) return;
      var channel = window.GakujoMessageStars;
      if (channel && channel.postMessage) {
        channel.postMessage(JSON.stringify(Object.assign({ action }, data)));
      }
    }
    function paint(entry, message) {
      var source = entry.target.getAttribute("href") || entry.target.getAttribute("onclick") || "";
      if (source) source += "\n" + title(entry.target);
      if (message === void 0 && (!source || source !== entry.source)) message = entry.data();
      if (message !== void 0) {
        entry.source = source;
        entry.id = message ? id(message) : null;
        if (entry.button.disabled !== !message) entry.button.disabled = !message;
        var label = "スター: " + (message ? message.title : title(entry.target));
        if (entry.button.getAttribute("aria-label") !== label) entry.button.setAttribute("aria-label", label);
        if (entry.button.title !== label) entry.button.title = label;
      }
      var starred = ids.has(entry.id);
      var pressed = String(starred);
      if (entry.button.getAttribute("aria-pressed") !== pressed) entry.button.setAttribute("aria-pressed", pressed);
    }
    function ensureStyle(doc) {
      if (doc.getElementById("mbg-message-star-style")) return;
      var style = doc.createElement("style");
      style.id = "mbg-message-star-style";
      style.textContent = 'button[data-mbg-message-star] svg { pointer-events: none; } button[data-mbg-message-star][aria-pressed="true"] svg { fill: #F5B700; stroke: #926C00; }';
      (doc.head || doc.documentElement).appendChild(style);
      styles.push(style);
    }
    function addButton(target, data, doc, initialData, inside) {
      if (buttonTargets.has(target)) return;
      ensureStyle(doc);
      var message = initialData || data();
      var label = "スター: " + message.title;
      var button = injectedButton(doc, label, { icon: Star });
      button.setAttribute("data-mbg-message-star", "true");
      button.style.cssText = "vertical-align:middle;margin:2px 10px 2px 6px;touch-action:manipulation;";
      button.addEventListener("click", function(event) {
        event.preventDefault();
        event.stopPropagation();
        if (disposed) return;
        var message2 = data();
        paint(entry, message2);
        if (message2) send("toggle", message2);
      });
      if (inside) target.insertBefore(button, target.firstChild);
      else target.parentNode.insertBefore(button, target);
      var entry = { button, target, data };
      buttons.push(entry);
      buttonTargets.add(target);
      paint(entry, message);
    }
    function rowData(link, doc, headersByTable) {
      var data = identity(link.getAttribute("href"), doc);
      var row = link.closest("tr");
      if (!data || !row || !row.cells) return null;
      var cells = row.cells;
      var table = row.closest("table");
      var headers = [];
      if (table) {
        headers = headersByTable && headersByTable.get(table);
        if (!headers) {
          headers = Array.from(table.querySelectorAll("th")).map(text);
          if (headersByTable) headersByTable.set(table, headers);
        }
      }
      function field(label) {
        var index = headers.indexOf(label);
        return index >= 0 ? text(cells[index]) : "";
      }
      data.genre = field("ジャンル");
      data.sender = [field("所属"), field("氏名") || field("担当者")].filter(Boolean).join(" ／ ");
      data.period = field("連絡通知期間");
      data.postedAt = field("掲載日時");
      data.title = title(link);
      data.body = "";
      return data;
    }
    function rememberClickedMessage(event) {
      var _a;
      var link = event.target && event.target.closest && event.target.closest('a[href*="seqNo="]');
      var mobile = !link && event.target && event.target.closest && event.target.closest('div.button[onclick*="seqNo="]');
      if (mobile) link = mobile;
      if (!link) return;
      var doc = link.ownerDocument;
      var href = mobile ? messageOnclickUrl(link) : link.getAttribute("href");
      var eventId = (_a = messageUrl(href, doc)) == null ? void 0 : _a.searchParams.get("_eventId");
      if (eventId !== "displayMidoku" && eventId !== "confirm") return;
      var data = identity(href, doc);
      if (data) {
        data.title = title(mobile ? link.querySelector("p") : link);
        remember(data);
      }
    }
    function smartphoneRowData(button, doc) {
      var data = identity(messageOnclickUrl(button), doc);
      if (!data) return null;
      var row = readSmartphoneMessageRow(button, doc.baseURI);
      if (!row) return null;
      data.title = title(button.querySelector("p"));
      data.genre = row.genre;
      data.sender = row.sender;
      data.period = row.period;
      data.postedAt = row.postedAt;
      data.body = "";
      return data;
    }
    function smartphoneDetailFields(doc) {
      var fields = {};
      var headers = doc.querySelectorAll("#main-portlet-body ul.campussmart-list li.header");
      for (var i = 0; i < headers.length; i += 1) {
        fields[text(headers[i])] = headers[i].nextElementSibling;
      }
      return fields;
    }
    function detailData(doc, heading, mobileFields) {
      var detailDoc = doc;
      var data = identity(doc.location && doc.location.href || doc.URL || "", doc);
      if (!data) {
        var attachments = doc.querySelectorAll('a[href*="_eventId=download"]');
        for (var i = 0; i < attachments.length && !data; i += 1) {
          data = identity(attachments[i].getAttribute("href"), doc);
        }
      }
      if (!data) data = detailDoc.__MBG_MESSAGE_STARS_IDENTITY || null;
      if (!data) {
        try {
          var remembered = JSON.parse(window.top.sessionStorage.getItem(openedMessageKey));
          if (remembered && typeof remembered.title === "string" && title({ textContent: remembered.title }) === title(heading) && ["keijitype", "genrecd", "seqNo"].every(function(key) {
            return typeof remembered[key] === "string" && /^[0-9]+$/.test(remembered[key]);
          })) {
            data = { keijitype: remembered.keijitype, genrecd: remembered.genrecd, seqNo: remembered.seqNo };
            detailDoc.__MBG_MESSAGE_STARS_IDENTITY = data;
            window.top.sessionStorage.removeItem(openedMessageKey);
          }
        } catch (e) {
        }
      }
      if (!data) return null;
      data.title = title(heading);
      if (mobileFields) {
        data.genre = "";
        var body = mobileFields["内容"];
        data.body = String(body && (body.innerText || body.textContent) || "").trim().slice(0, 4e3);
        data.sender = [text(mobileFields["所属"]), text(mobileFields["氏名"])].filter(Boolean).join(" ／ ");
        data.period = "";
        data.postedAt = text(mobileFields["掲載日時"]);
        return data;
      }
      var genre = text(doc.querySelector("span.keiji-t-genre")).replace(/^\[|\]$/g, "").trim();
      var genres = genre.split(/\s+/);
      data.genre = genres.length === 2 && genres[0] === genres[1] ? genres[0] : genre;
      data.body = String((doc.querySelector("div.keiji-naiyo") || {}).innerText || (doc.querySelector("div.keiji-naiyo") || {}).textContent || "").trim().slice(0, 4e3);
      data.sender = "";
      data.period = "";
      data.postedAt = "";
      var fields = { "連絡通知元": "sender", "連絡通知期間": "period", "送信日時": "postedAt" };
      var tables = doc.querySelectorAll("table.keiji-normal");
      for (var j = 0; j < tables.length; j += 1) {
        var th = tables[j].querySelector("th");
        var field = fields[text(th)];
        var row = th && th.closest("tr");
        var next = row && row.nextElementSibling;
        if (field && next) data[field] = text(next.querySelector("td"));
      }
      return data;
    }
    function updateDocument(doc) {
      var _a, _b;
      var links = doc.querySelectorAll('a[href*="seqNo="]');
      var headersByTable = /* @__PURE__ */ new Map();
      for (var i = 0; i < links.length; i += 1) {
        if (buttonTargets.has(links[i])) continue;
        var event = (_a = messageUrl(links[i].getAttribute("href"), doc)) == null ? void 0 : _a.searchParams.get("_eventId");
        if (event !== "displayMidoku" && event !== "confirm") continue;
        var data = rowData(links[i], doc, headersByTable);
        if (data) {
          (function(link) {
            addButton(link, function() {
              return rowData(link, doc);
            }, doc, data);
          })(links[i]);
        }
      }
      var mobile = doc.querySelectorAll('div.button[onclick*="seqNo="]');
      for (var m = 0; m < mobile.length; m += 1) {
        if (buttonTargets.has(mobile[m])) continue;
        var event = (_b = messageUrl(messageOnclickUrl(mobile[m]), doc)) == null ? void 0 : _b.searchParams.get("_eventId");
        if (event !== "displayMidoku" && event !== "confirm") continue;
        var data = smartphoneRowData(mobile[m], doc);
        if (data) {
          (function(button) {
            addButton(button, function() {
              return smartphoneRowData(button, doc);
            }, doc, data, true);
          })(mobile[m]);
        }
      }
      var heading = doc.querySelector("span.keiji-title");
      var mobileFields = !heading && smartphoneDetailFields(doc);
      if (mobileFields) heading = mobileFields["表題"];
      var detail = heading && detailData(doc, heading, mobileFields);
      if (detail) {
        addButton(heading, function() {
          return detailData(doc, heading, mobileFields && smartphoneDetailFields(doc));
        }, doc, mobileFields ? detail : null, !!mobileFields);
        var signature = JSON.stringify(detail);
        if (!ids.has(id(detail))) {
          lastDetailSignatures.delete(doc);
        } else if (signature !== lastDetailSignatures.get(doc)) {
          lastDetailSignatures.set(doc, signature);
          send("detail", detail);
        }
      }
    }
    function update() {
      if (disposed) return;
      var docs = mainFrameFirstDocuments();
      listDocuments.forEach(function(doc) {
        if (docs.indexOf(doc) < 0) doc.removeEventListener("click", rememberClickedMessage, true);
      });
      docs.forEach(function(doc) {
        if (listDocuments.indexOf(doc) < 0) doc.addEventListener("click", rememberClickedMessage, true);
      });
      listDocuments = docs;
      styles = styles.filter(function(style) {
        if (docs.indexOf(style.ownerDocument) >= 0) return true;
        style.remove();
        return false;
      });
      buttons = buttons.filter(function(entry) {
        if (docs.indexOf(entry.target.ownerDocument) >= 0 && entry.target.isConnected !== false) return true;
        entry.button.remove();
        buttonTargets.delete(entry.target);
        return false;
      });
      docs.forEach(updateDocument);
      buttons.forEach(function(entry) {
        paint(entry);
      });
    }
    window.__MBG_MESSAGE_STARS_REFRESH = function(nextIds) {
      ids = new Set(nextIds);
      update();
    };
    var disposeWatch = watchPage(window, update, { fallbackMs: 5e3, legacyIntervalMs: 700 });
    window.__MBG_MESSAGE_STARS_DISPOSE = function() {
      disposed = true;
      disposeWatch();
      listDocuments.forEach(function(doc) {
        doc.removeEventListener("click", rememberClickedMessage, true);
      });
      listDocuments = [];
      buttons.forEach(function(entry) {
        entry.button.remove();
      });
      buttons = [];
      buttonTargets = /* @__PURE__ */ new WeakSet();
      styles.forEach(function(style) {
        style.remove();
      });
      styles = [];
      delete window.__MBG_MESSAGE_STARS_VERSION;
      delete window.__MBG_MESSAGE_STARS_REFRESH;
      delete window.__MBG_MESSAGE_STARS_DISPOSE;
    };
    update();
  }
  messageStar();
})();
})(''';
const String _gakujoMessageStarJsSuffix = r''');
''';
