// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/message_reader/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoMessageReaderJs = r'''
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

  // web_scripts/src/message_reader/main.ts
  function messageReader() {
    var version = 9;
    if (window.__MBG_MESSAGE_READER_VERSION === version) {
      if (window.__MBG_MESSAGE_READER_UPDATE) {
        window.__MBG_MESSAGE_READER_UPDATE();
      }
      return;
    }
    if (window.__MBG_MESSAGE_READER_DISPOSE) {
      window.__MBG_MESSAGE_READER_DISPOSE();
    }
    window.__MBG_MESSAGE_READER_VERSION = version;
    var disposed = false;
    var reading = false;
    var reloadTimeout;
    var cancelPendingFrame;
    var controlsDocument = document;
    var boundButtons = /* @__PURE__ */ new WeakSet();
    window.__MBG_MESSAGE_READER_DISPOSE = function() {
      disposed = true;
      window.clearTimeout(reloadTimeout);
      window.clearTimeout(confirmTimer);
      if (cancelPendingFrame) {
        cancelPendingFrame();
      }
    };
    function messageTable(doc) {
      doc = doc || mainFrameDocument() || document;
      return doc.querySelector("table.normal:nth-child(9)");
    }
    function smartphoneUnreadList() {
      var docs = mainFrameFirstDocuments();
      for (var i = 0; i < docs.length; i += 1) {
        var doc = docs[i];
        var text = doc.body && (doc.body.innerText || doc.body.textContent) || "";
        if (text.indexOf("未読一覧") < 0) continue;
        var items = doc.querySelectorAll('div.button[onclick*="seqNo="]');
        var table = items.length && items[0].closest("table");
        table = table && table.parentNode && table.parentNode.closest("table");
        while (table) {
          var containsAll = true;
          for (var j = 0; j < items.length; j += 1) {
            if (!table.contains(items[j])) {
              containsAll = false;
              break;
            }
          }
          if (containsAll) break;
          table = table.parentNode && table.parentNode.closest("table");
        }
        if (table && table.parentNode) {
          return { document: doc, table, items };
        }
      }
      return null;
    }
    function absoluteCampusUrl(url, doc) {
      var value = String(url || "").trim();
      if (!value || value.charAt(0) === "#") {
        return "";
      }
      var bases = [];
      try {
        bases.push(doc && doc.baseURI);
      } catch (e) {
      }
      try {
        bases.push(doc && doc.location && doc.location.href);
      } catch (e) {
      }
      bases.push("https://gakujo.iess.niigata-u.ac.jp/campusweb/");
      var parsed;
      for (var i = 0; i < bases.length; i += 1) {
        if (!bases[i]) {
          continue;
        }
        try {
          parsed = new URL(value, bases[i]);
          break;
        } catch (e) {
        }
      }
      if (!parsed || parsed.protocol !== "https:" || parsed.hostname !== "gakujo.iess.niigata-u.ac.jp" || parsed.port !== "" && parsed.port !== "443" || parsed.username !== "" || parsed.password !== "") {
        return "";
      }
      return parsed.href;
    }
    function isHiddenMessageItem(item) {
      var owningWindow = item.ownerDocument.defaultView || window;
      for (var node = item; node; node = node.parentElement) {
        if (node.getAttribute("data-mbg-message-filtered") === "true" || node.style.display === "none" || owningWindow.getComputedStyle(node).display === "none") {
          return true;
        }
      }
      return false;
    }
    function unreadUrls(limit) {
      var doc = mainFrameDocument() || document;
      var table = messageTable(doc);
      if (!table) {
        var list = smartphoneUnreadList();
        var mobileUrls = [];
        if (list) {
          for (var m = 0; m < list.items.length && mobileUrls.length < limit; m += 1) {
            var item = list.items[m];
            if (isHiddenMessageItem(item)) continue;
            var match = String(item.getAttribute("onclick") || "").match(/\blocation\.href\s*=\s*(['"])(.*?)\1/);
            var mobileUrl = match && absoluteCampusUrl(
              match[2].replace(/&amp;/g, "&"),
              item.ownerDocument || list.document
            );
            if (mobileUrl) mobileUrls.push(mobileUrl);
          }
        }
        return mobileUrls;
      }
      var owningDocument = table.ownerDocument || doc;
      var owningWindow = owningDocument.defaultView || window;
      var urls = [];
      for (var i = 1; i < table.rows.length && urls.length < limit; i += 1) {
        var row = table.rows[i];
        if (row.getAttribute("data-mbg-message-filtered") === "true" || row.style.display === "none" || owningWindow.getComputedStyle(row).display === "none") {
          continue;
        }
        var link = row.querySelector("a[href]");
        if (link) {
          var url = absoluteCampusUrl(link.getAttribute("href"), owningDocument);
          if (url) {
            urls.push(url);
          }
        }
      }
      return urls;
    }
    function inputValue() {
      var input = controlsDocument.getElementById("mbg-read-num-input");
      var value = input ? Number(input.value) : 0;
      return isFinite(value) && value > 0 ? Math.floor(value) : 0;
    }
    function markReadWithFrame(url) {
      return new Promise(function(resolve) {
        var frame = document.createElement("iframe");
        var settled = false;
        var timeoutId;
        function finish(success) {
          if (settled) {
            return;
          }
          settled = true;
          cancelPendingFrame = null;
          window.clearTimeout(timeoutId);
          frame.remove();
          resolve(success);
        }
        frame.setAttribute("data-mbg-message-reader-owned", "true");
        cancelPendingFrame = function() {
          finish(false);
        };
        frame.style.display = "none";
        frame.onload = function() {
          var html = "";
          try {
            html = frame.contentDocument.documentElement.outerHTML;
          } catch (e) {
            finish(false);
            return;
          }
          finish(!isSessionLostPage(html));
        };
        frame.onerror = function() {
          finish(false);
        };
        timeoutId = window.setTimeout(function() {
          finish(false);
        }, 5e3);
        frame.src = url;
        document.body.appendChild(frame);
      });
    }
    function isSessionLostPage(text) {
      return /ページの有効期限|有効期限が過ぎています|type=["']?password|name=["']?password/i.test(String(text || ""));
    }
    async function markRead(url) {
      var controller = typeof AbortController === "function" ? new AbortController() : null;
      var timeoutId;
      try {
        return await Promise.race([
          (async function() {
            var response = await fetch(url, {
              credentials: "include",
              signal: controller ? controller.signal : void 0
            });
            if (response.ok) {
              return !isSessionLostPage(await response.text());
            }
            return false;
          })(),
          new Promise(function(resolve) {
            timeoutId = window.setTimeout(function() {
              resolve(false);
              if (controller) controller.abort();
            }, 15e3);
          })
        ]);
      } catch (e) {
      } finally {
        window.clearTimeout(timeoutId);
      }
      if (disposed) {
        return false;
      }
      try {
        return await markReadWithFrame(url);
      } catch (e) {
        return false;
      }
    }
    function statusElement(target) {
      var status = controlsDocument.getElementById("mbg-read-status");
      if (status) {
        return status;
      }
      target = target || controlsDocument.getElementById("tabmenutable");
      if (!target) {
        return null;
      }
      status = controlsDocument.createElement("span");
      status.id = "mbg-read-status";
      status.setAttribute("data-mbg-message-reader-owned", "true");
      status.setAttribute("aria-live", "polite");
      styleInjected(status, controlsDocument, "text");
      status.style.marginInlineStart = "6px";
      target.appendChild(status);
      return status;
    }
    function showStatus(successCount, failureCount) {
      var status = statusElement();
      if (status) {
        status.textContent = successCount + "件を既読にしました（失敗" + failureCount + "件）";
      }
    }
    var confirmTimer = null;
    var confirmUrls = null;
    function disarm(button) {
      window.clearTimeout(confirmTimer);
      confirmTimer = null;
      confirmUrls = null;
      if (button) {
        button.textContent = "既読にする";
      }
    }
    async function readerCall() {
      if (disposed || reading || reloadTimeout) {
        return;
      }
      var urls = unreadUrls(inputValue());
      if (!urls.length) {
        return;
      }
      var confirmButton = controlsDocument.getElementById("mbg-read-button");
      if (!confirmTimer || !confirmUrls || confirmUrls.length !== urls.length || confirmUrls.some(function(url, index) {
        return url !== urls[index];
      })) {
        disarm(confirmButton);
        confirmUrls = urls;
        if (confirmButton) {
          confirmButton.textContent = urls.length + "件を既読（もう一度押す）";
        }
        confirmTimer = window.setTimeout(function() {
          disarm(controlsDocument.getElementById("mbg-read-button"));
        }, 5e3);
        return;
      }
      disarm(confirmButton);
      var table = messageTable();
      var list = table ? null : smartphoneUnreadList();
      var listTable = table || list && list.table;
      var listDocument = listTable && listTable.ownerDocument;
      reading = true;
      var button = controlsDocument.getElementById("mbg-read-button");
      if (button) {
        button.disabled = true;
      }
      var successCount = 0;
      var failureCount = 0;
      try {
        for (var i = 0; i < urls.length && !disposed; i += 1) {
          if (await markRead(urls[i])) {
            successCount += 1;
          } else {
            failureCount += 1;
          }
        }
        if (disposed) {
          return;
        }
        showStatus(successCount, failureCount);
        if (failureCount > 0) {
          return;
        }
        reloadTimeout = window.setTimeout(function() {
          reloadTimeout = null;
          if (!disposed && listTable && listTable.isConnected && (listDocument === document || mainFrameDocument() === listDocument)) {
            location.reload();
          } else if (button && !disposed) {
            button.disabled = false;
          }
        }, 1e3);
      } finally {
        reading = false;
        if (button && !disposed && !reloadTimeout) {
          button.disabled = false;
        }
      }
    }
    function addControls() {
      if (disposed) {
        return false;
      }
      var table = messageTable();
      var list = table ? null : smartphoneUnreadList();
      if (!table && !list) {
        return false;
      }
      controlsDocument = list ? list.document : document;
      var target = controlsDocument.getElementById(
        list ? "mbg-read-controls" : "tabmenutable"
      );
      if (list && !target) {
        target = controlsDocument.createElement("div");
        target.id = "mbg-read-controls";
        target.setAttribute("data-mbg-message-reader-owned", "true");
        list.table.parentNode.insertBefore(target, list.table);
      }
      if (!target) {
        return false;
      }
      if (!controlsDocument.getElementById("mbg-read-button")) {
        var button = injectedButton(controlsDocument, "既読にする", { primary: true });
        button.id = "mbg-read-button";
        button.setAttribute("data-mbg-message-reader-owned", "true");
        button.style.margin = "2px 6px 2px 2px";
        target.appendChild(button);
      }
      var readButton = controlsDocument.getElementById("mbg-read-button");
      if (readButton && readButton.getAttribute("data-mbg-message-reader-owned") === "true" && !boundButtons.has(readButton)) {
        boundButtons.add(readButton);
        readButton.disabled = false;
        readButton.addEventListener("click", readerCall);
      }
      if (!controlsDocument.getElementById("mbg-read-num-input")) {
        var input = controlsDocument.createElement("input");
        input.id = "mbg-read-num-input";
        input.type = "number";
        input.setAttribute("data-mbg-message-reader-owned", "true");
        input.defaultValue = "5";
        input.pattern = "\\d*";
        input.placeholder = "既読にする数(半角数字)";
        input.setAttribute("aria-label", "既読にする件数");
        styleInjected(input, controlsDocument, "field");
        input.style.width = "5em";
        target.appendChild(input);
      }
      statusElement(target);
      return true;
    }
    window.__MBG_MESSAGE_READER_UPDATE = addControls;
    addControls();
    window.clearInterval(window.__MBG_MESSAGE_READER_INTERVAL);
    if (window.__MBG_MESSAGE_READER_WATCH_DISPOSE) window.__MBG_MESSAGE_READER_WATCH_DISPOSE();
    window.__MBG_MESSAGE_READER_WATCH_DISPOSE = watchPage(window, addControls, { fallbackMs: 5e3, legacyIntervalMs: 500 });
  }
  messageReader();
})();
''';
