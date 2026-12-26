// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/report_draft/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoReportDraftJs = r'''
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

  // web_scripts/src/report_draft/storage_helpers.ts
  var retentionMs = 14 * 24 * 60 * 60 * 1e3;
  function readStoredDraft(store, key) {
    var raw = store.getItem(key);
    if (raw === null) return void 0;
    try {
      return JSON.parse(raw);
    } catch (_) {
      return null;
    }
  }
  function isRetainedDraft(draft, now) {
    return !!draft && typeof draft === "object" && !Array.isArray(draft) && typeof draft.savedAt === "number" && isFinite(draft.savedAt) && !!draft.savedAt && Array.isArray(draft.fields) && now - draft.savedAt <= retentionMs;
  }
  function isDraftKey(key) {
    return typeof key === "string" && /^mbg-report-draft:v[12]:/.test(key);
  }
  var migrationPrefix = "mbg-report-draft:migration:";
  function migrationSources(store, key) {
    var raw = store.getItem(migrationPrefix + key);
    if (!raw) return [];
    var sources = JSON.parse(raw);
    return Array.isArray(sources) ? sources.filter(function(source) {
      return isDraftKey(source) && source !== key;
    }) : [];
  }
  function rememberMigration(store, key, source) {
    if (!store) return false;
    try {
      var sources = migrationSources(store, key);
      if (sources.indexOf(source) < 0) sources.push(source);
      store.setItem(migrationPrefix + key, JSON.stringify(sources));
      return true;
    } catch (_) {
      return false;
    }
  }
  function cleanupMigrationSources(store, key) {
    migrationSources(store, key).forEach(function(source) {
      store.removeItem(source);
    });
    store.removeItem(migrationPrefix + key);
  }

  // web_scripts/src/report_draft/main.ts
  function reportDraft() {
    var version = 13;
    var prefix = "mbg-report-draft:v2:";
    const cleanupChecks = /* @__PURE__ */ new WeakMap();
    if (window.__MBG_REPORT_DRAFT_VERSION === version) {
      if (window.__MBG_REPORT_DRAFT_UPDATE) {
        window.__MBG_REPORT_DRAFT_UPDATE();
      }
      return;
    }
    window.__MBG_REPORT_DRAFT_VERSION = version;
    function compactText(text) {
      return String(text || "").replace(/\s+/g, " ").trim();
    }
    function storageFor(doc) {
      try {
        return doc.defaultView.localStorage || window.localStorage;
      } catch (e) {
        try {
          return window.localStorage;
        } catch (_) {
          return null;
        }
      }
    }
    function visible(element) {
      if (!element || element.disabled || element.readOnly) {
        return false;
      }
      var style = element.ownerDocument.defaultView.getComputedStyle(element);
      if (style.display === "none" || style.visibility === "hidden") {
        return false;
      }
      return element.getClientRects().length > 0;
    }
    function isIgnoredInput(input, legacy) {
      var type = (input.getAttribute("type") || "text").toLowerCase();
      if (legacy && (type === "checkbox" || type === "radio") || [
        "button",
        "color",
        "file",
        "hidden",
        "image",
        "password",
        "range",
        "reset",
        "submit"
      ].indexOf(type) >= 0) {
        return true;
      }
      var metadata = [
        input.getAttribute("name"),
        input.getAttribute("id"),
        input.getAttribute("autocomplete"),
        input.getAttribute("aria-label")
      ].join(" ").toLowerCase();
      return metadata.indexOf("password") >= 0 || metadata.indexOf("login") >= 0 || metadata.indexOf("userid") >= 0 || metadata.indexOf("username") >= 0 || metadata.indexOf("ninshocode") >= 0;
    }
    function saveableFields(doc, legacy = false) {
      var candidates = legacy ? doc.querySelectorAll("textarea,input,[contenteditable]") : doc.querySelectorAll("textarea,input,select,[contenteditable]");
      var fields = Array.prototype.slice.call(candidates).filter(function(field) {
        if (!visible(field)) {
          return false;
        }
        if (field.matches("[contenteditable]")) {
          return field.getAttribute("contenteditable") !== "false";
        }
        if (legacy && field.tagName.toLowerCase() === "textarea") return true;
        if (!legacy && /^_/.test(field.getAttribute("name") || "")) {
          return false;
        }
        return !isIgnoredInput(field, legacy);
      });
      return fields;
    }
    function stripCounters(text) {
      return compactText(String(text || "").replace(/入力文字数[:：]?\s*[0-9０-９]+\s*\/\s*[0-9０-９]+\s*文字?/g, "").replace(/[0-9０-９]+\s*\/\s*[0-9０-９]+\s*文字/g, ""));
    }
    function removeCounterElements(root) {
      Array.prototype.slice.call(root.querySelectorAll("[id],[class]")).forEach(function(node) {
        if (/count/i.test((node.getAttribute("id") || "") + " " + (node.getAttribute("class") || ""))) node.remove();
      });
    }
    function textWithoutFields(root, legacy) {
      var clone = root.cloneNode(true);
      Array.prototype.slice.call(
        clone.querySelectorAll(
          "textarea,input,select,button,[contenteditable],#mbg-report-draft-status"
        )
      ).forEach(function(node) {
        node.remove();
      });
      if (!legacy) removeCounterElements(clone);
      return clone.innerText || clone.textContent || "";
    }
    function pageTextWithoutFields(doc, legacy = false) {
      return doc.body ? compactText(textWithoutFields(doc.body, legacy)) : "";
    }
    function stablePageTextForKey(doc, legacy = false) {
      var text = pageTextWithoutFields(doc, legacy);
      return (legacy ? text : stripCounters(text)).replace(/残り約\s*[0-9０-９]+\s*分/g, "").replace(/前回ログイン日時[:：]?\s*[0-9０-９]{4}年[0-9０-９]{1,2}月[0-9０-９]{1,2}日\s*[0-9０-９]{1,2}時[0-9０-９]{1,2}分/g, "").replace(/[0-9０-９]{4}年[0-9０-９]{1,2}月[0-9０-９]{1,2}日\s*[0-9０-９]{1,2}時[0-9０-９]{1,2}分/g, "").replace(/\s+/g, " ").trim();
    }
    function looksLikeReportSubmission(doc, fields) {
      if (!fields.length) {
        return false;
      }
      var url = "";
      try {
        url = doc.location.href || "";
      } catch (e) {
        url = "";
      }
      var hasDraftWorthyField = fields.some(function(field) {
        if (field.matches("[contenteditable]")) {
          return true;
        }
        var tagName = field.tagName.toLowerCase();
        if (tagName === "textarea" || fieldKind(field) !== "text") {
          return true;
        }
        if (tagName !== "input") {
          return false;
        }
        return /本文|コメント|回答|解答|内容|理由|備考/.test(labelFor(field));
      });
      if (!hasDraftWorthyField) {
        return false;
      }
      var text = compactText((doc.title || "") + " " + pageTextWithoutFields(doc));
      var reportContext = text.indexOf("レポート・小テスト・アンケート提出") >= 0 || /レポート提出(?!日)/.test(text) || /小テスト(?:提出(?!日)|回答|解答)/.test(text) || /アンケート(?:提出(?!期限)|回答)/.test(text) || /report|enq|questionnaire/i.test(url);
      var submissionContext = /提出(?!日|期限)/.test(text) || text.indexOf("回答") >= 0 || text.indexOf("解答") >= 0 || text.indexOf("入力") >= 0 || text.indexOf("本文") >= 0 || text.indexOf("コメント") >= 0;
      return reportContext && submissionContext;
    }
    function labelFor(field, legacy = false) {
      var _a;
      var doc = field.ownerDocument;
      var labels = [
        field.getAttribute("name"),
        field.getAttribute("id"),
        field.getAttribute("aria-label"),
        field.getAttribute("title"),
        field.getAttribute("placeholder")
      ];
      if (field.id && doc.defaultView.CSS && doc.defaultView.CSS.escape) {
        var label = doc.querySelector(
          'label[for="' + doc.defaultView.CSS.escape(field.id) + '"]'
        );
        if (label) {
          labels.push(label.innerText || label.textContent || "");
        }
      }
      var row = (_a = legacy ? field : field.parentElement) == null ? void 0 : _a.closest("tr,div,p,li,section");
      if (row) {
        labels.push(textWithoutFields(row, legacy));
      }
      var text = labels.filter(Boolean).join(" ");
      return (legacy ? compactText(text) : stripCounters(text)).substring(0, 120);
    }
    function fieldKind(field) {
      if (field.tagName.toLowerCase() === "select") return "select";
      var type = (field.getAttribute("type") || "").toLowerCase();
      return type === "radio" || type === "checkbox" ? type : "text";
    }
    function fieldIdentity(field) {
      var identity = field.getAttribute("name") || field.id || labelFor(field);
      return fieldKind(field) === "checkbox" ? identity + "=" + field.value : identity;
    }
    function fieldKey(field, index, fields) {
      var identity = fieldIdentity(field);
      var occurrence = fields.slice(0, index).filter(function(other) {
        return fieldIdentity(other) === identity;
      }).length;
      return [
        field.tagName.toLowerCase(),
        (field.getAttribute("type") || "").toLowerCase(),
        identity,
        occurrence
      ].join("|");
    }
    function radioGroup(field, fields) {
      var name = field.getAttribute("name");
      return name ? fields.filter(function(other) {
        return fieldKind(other) === "radio" && other.getAttribute("name") === name && other.form === field.form;
      }) : [field];
    }
    function fieldValue(field) {
      if (field.matches("[contenteditable]")) {
        return typeof field.innerText === "string" ? field.innerText : field.textContent || "";
      }
      if (fieldKind(field) === "checkbox") return field.checked;
      if (fieldKind(field) === "select") {
        return Array.prototype.slice.call(field.options).filter(function(option) {
          return option.selected;
        }).map(function(option) {
          return option.value;
        });
      }
      return field.value || "";
    }
    function isDefaultChoice(field) {
      if (fieldKind(field) === "checkbox") {
        return field.checked === field.defaultChecked;
      }
      var options = Array.prototype.slice.call(field.options);
      var defaults = options.filter(function(option) {
        return option.defaultSelected;
      });
      if (!field.multiple) {
        defaults = defaults.length ? defaults.slice(-1) : options.filter(function(option) {
          return !option.disabled && !(option.parentNode && option.parentNode.disabled);
        }).slice(0, field.size > 1 ? 0 : 1);
      }
      return options.every(function(option) {
        return option.selected === defaults.indexOf(option) >= 0;
      });
    }
    function observedFieldValue(field) {
      return JSON.stringify(fieldKind(field) === "radio" ? field.checked : fieldValue(field));
    }
    function setContentEditableText(field, value) {
      var doc = field.ownerDocument;
      var lines = String(value || "").split(/\r\n?|\n/);
      field.textContent = "";
      for (var i = 0; i < lines.length; i += 1) {
        if (i > 0) {
          field.appendChild(doc.createElement("br"));
        }
        if (lines[i]) {
          field.appendChild(doc.createTextNode(lines[i]));
        }
      }
    }
    function setFieldValue(field, value) {
      var win = field.ownerDocument.defaultView || window;
      if (field.matches("[contenteditable]")) {
        setContentEditableText(field, value);
      } else if (fieldKind(field) === "checkbox" || fieldKind(field) === "radio") {
        field.checked = value;
      } else if (fieldKind(field) === "select") {
        Array.prototype.slice.call(field.options).forEach(function(option) {
          option.selected = value.indexOf(option.value) >= 0;
        });
        if (!value.length) field.selectedIndex = -1;
      } else {
        var proto = field.tagName.toLowerCase() === "textarea" ? win.HTMLTextAreaElement.prototype : win.HTMLInputElement.prototype;
        var descriptor = Object.getOwnPropertyDescriptor(proto, "value");
        if (descriptor && descriptor.set) {
          descriptor.set.call(field, value);
        } else {
          field.value = value;
        }
      }
      try {
        field.dispatchEvent(new win.InputEvent("input", {
          bubbles: true,
          inputType: "insertReplacementText",
          data: typeof value === "string" ? value : null
        }));
      } catch (e) {
        field.dispatchEvent(new win.Event("input", { bubbles: true }));
      }
      field.dispatchEvent(new win.Event("change", { bubbles: true }));
      field.__MBG_REPORT_DRAFT_LAST_VALUE = observedFieldValue(field);
    }
    function hashString(text) {
      var hash = 2166136261;
      for (var i = 0; i < text.length; i += 1) {
        hash ^= text.charCodeAt(i);
        hash += (hash << 1) + (hash << 4) + (hash << 7) + (hash << 8) + (hash << 24);
      }
      return (hash >>> 0).toString(36);
    }
    function draftKey(doc, fields, rawPath) {
      var identities = fields.map(function(field, index) {
        return fieldKey(field, index, fields);
      }).sort().join("\n");
      var cached = doc.__MBG_REPORT_DRAFT_IDENTITY;
      if (cached && cached.signature === identities && cached.fields.length === fields.length && cached.fields.every(function(field, index) {
        return field === fields[index];
      })) {
        return rawPath ? cached.rawKey : cached.key;
      }
      var path = "";
      try {
        path = doc.location.pathname || "";
      } catch (e) {
        path = "";
      }
      var signature = [
        path,
        doc.title || "",
        stablePageTextForKey(doc),
        identities
      ];
      var rawKey = prefix + hashString(signature.join("\n"));
      signature[0] = path.replace(/;jsessionid=[^;/]*/gi, "");
      var key = signature[0] === path ? rawKey : prefix + hashString(signature.join("\n"));
      doc.__MBG_REPORT_DRAFT_IDENTITY = {
        signature: identities,
        fields: fields.slice(),
        key,
        rawKey
      };
      return rawPath ? rawKey : key;
    }
    var legacyDraft = /* @__PURE__ */ (function() {
      var prefix2 = "mbg-report-draft:v1:";
      function fieldKey2(field, index) {
        return [
          field.tagName.toLowerCase(),
          (field.getAttribute("type") || "").toLowerCase(),
          labelFor(field, true),
          index
        ].join("|");
      }
      function zeroCounters(text) {
        return String(text || "").replace(/(入力文字数[:：]?\s*)[0-9０-９]+(\s*\/)/g, "$10$2").replace(/(^|[^0-9０-９\/])[0-9０-９]+(\s*\/\s*[0-9０-９]+\s*文字)/g, "$10$2");
      }
      function legacyDraftKeys(doc, fields) {
        var path = "";
        try {
          path = doc.location.pathname || "";
        } catch (e) {
          path = "";
        }
        var signature = [
          path,
          doc.title || "",
          stablePageTextForKey(doc, true).substring(0, 4e3),
          fields.map(function(field) {
            return labelFor(field, true);
          }).join("|")
        ].join("\n");
        var keys = [prefix2 + hashString(signature)];
        var pattern = /(入力文字数[:：]?\s*)[0-9０-９]+(\s*\/\s*)([0-9]+)/g;
        var counter = /(入力文字数[:：]?\s*)[0-9０-９]+(\s*\/\s*)([0-9]+)/.exec(signature);
        if (!counter) return keys;
        var max = Math.min(Number(counter[3]), 4e3);
        for (var count = 0; count <= max; count += 1) {
          var candidate = signature.replace(pattern, function(_, label, slash, limit) {
            return label + count + slash + limit;
          });
          if (candidate !== signature) keys.push(prefix2 + hashString(candidate));
        }
        return keys;
      }
      return {
        keys: legacyDraftKeys,
        fields: function(doc) {
          return saveableFields(doc, true);
        },
        fieldKey: fieldKey2,
        zeroCounters
      };
    })();
    function readDraft(store, key) {
      if (!store) {
        return null;
      }
      var draft = readStoredDraft(store, key);
      return isRetainedDraft(draft, Date.now()) ? draft : null;
    }
    function notifyDraftSaved() {
      try {
        var channel = window.GakujoMessageStars;
        if (channel && channel.postMessage) {
          channel.postMessage(JSON.stringify({ type: "reportDraftSaved" }));
        }
      } catch (_) {
      }
    }
    function writeDraft(store, key, payload) {
      if (!store) {
        return false;
      }
      try {
        store.setItem(key, JSON.stringify(payload));
        notifyDraftSaved();
        return true;
      } catch (e) {
        return false;
      }
    }
    function removeDraft(store, key) {
      if (!store) {
        return false;
      }
      try {
        store.removeItem(key);
        notifyDraftSaved();
        return true;
      } catch (e) {
        return false;
      }
    }
    function cleanup(store) {
      if (!store) {
        return;
      }
      var now = Date.now();
      try {
        const last = cleanupChecks.get(store);
        if (last && last.size === store.length && now >= last.checked && now < last.next) return;
        let next = now + 6e4;
        for (var i = store.length - 1; i >= 0; i -= 1) {
          var key = store.key(i);
          if (!key || !isDraftKey(key)) continue;
          var draft = readStoredDraft(store, key);
          if (draft === void 0) continue;
          if (!isRetainedDraft(draft, now)) {
            store.removeItem(key);
          } else {
            next = Math.min(next, draft.savedAt + retentionMs + 1);
          }
        }
        cleanupChecks.set(store, { size: store.length, checked: now, next });
      } catch (e) {
      }
    }
    function ensureStatus(doc, store, key) {
      var status = doc.getElementById("mbg-report-draft-status");
      if (status) {
        if (status.__MBG_REPORT_DRAFT_KEY !== key) {
          updateStatus(doc, "入力すると下書きを保存します");
        }
        status.__MBG_REPORT_DRAFT_STORE = store;
        status.__MBG_REPORT_DRAFT_KEY = key;
        return status;
      }
      var firstField = saveableFields(doc)[0];
      if (!firstField) {
        return null;
      }
      status = doc.createElement("div");
      status.id = "mbg-report-draft-status";
      styleInjected(status, doc, "glass");
      status.style.margin = "8px 0";
      status.style.padding = "6px 8px";
      status.style.display = "flex";
      status.style.gap = "8px";
      status.style.alignItems = "center";
      status.style.flexWrap = "wrap";
      var label = doc.createElement("span");
      label.id = "mbg-report-draft-status-label";
      label.textContent = "入力すると下書きを保存します";
      status.appendChild(label);
      var clearButton = injectedButton(doc, "下書きを削除");
      function clearStoredDraft() {
        var store2 = status.__MBG_REPORT_DRAFT_STORE;
        var key2 = status.__MBG_REPORT_DRAFT_KEY;
        var fields = saveableFields(doc);
        var rawKey = draftKey(doc, fields, true);
        var deleted = removeDraft(store2, key2);
        if (rawKey !== key2) {
          deleted = removeDraft(store2, rawKey) && deleted;
        }
        var found = doc.__MBG_REPORT_DRAFT_LEGACY_FOUND;
        if (found && found.key === key2 && found.legacyKey) {
          deleted = removeDraft(store2, found.legacyKey) && deleted;
        }
        try {
          if (store2 && key2) cleanupMigrationSources(store2, key2);
        } catch (_) {
          deleted = false;
        }
        if (!deleted) {
          updateStatus(doc, "下書きを削除できませんでした", clearStoredDraft);
          return;
        }
        var win = doc.defaultView;
        var suppressed = win.__MBG_REPORT_DRAFT_DELETED_KEYS || (win.__MBG_REPORT_DRAFT_DELETED_KEYS = /* @__PURE__ */ Object.create(null));
        suppressed[key2] = true;
        var pending = win.__MBG_REPORT_DRAFT_PENDING_CONTEXTS;
        if (pending && key2) {
          delete pending[key2];
          if (!Object.keys(pending).length) {
            win.clearTimeout(win.__MBG_REPORT_DRAFT_SAVE_TIMER);
            delete win.__MBG_REPORT_DRAFT_PENDING_CONTEXTS;
          }
        }
        fields.forEach(function(field) {
          field.__MBG_REPORT_DRAFT_DIRTY = false;
          delete field.__MBG_REPORT_DRAFT_CONFLICT;
        });
        updateStatus(doc, "下書きを削除しました");
      }
      clearButton.addEventListener("click", clearStoredDraft);
      var retryButton = injectedButton(doc, "再試行", { primary: true });
      retryButton.id = "mbg-report-draft-retry";
      retryButton.style.display = "none";
      retryButton.addEventListener("click", function() {
        if (status.__MBG_REPORT_DRAFT_RETRY) status.__MBG_REPORT_DRAFT_RETRY();
      });
      var replaceButton = injectedButton(doc, "下書きで置き換える");
      replaceButton.id = "mbg-report-draft-replace";
      replaceButton.style.display = "none";
      replaceButton.addEventListener("click", function() {
        if (status.__MBG_REPORT_DRAFT_REPLACE) status.__MBG_REPORT_DRAFT_REPLACE();
      });
      status.appendChild(clearButton);
      status.appendChild(retryButton);
      status.appendChild(replaceButton);
      status.__MBG_REPORT_DRAFT_STORE = store;
      status.__MBG_REPORT_DRAFT_KEY = key;
      var form = firstField.closest("form");
      var anchor = form || firstField;
      anchor.parentNode.insertBefore(status, anchor);
      return status;
    }
    function removeStatus(doc) {
      var status = doc.getElementById("mbg-report-draft-status");
      if (status) {
        status.remove();
      }
    }
    function updateStatus(doc, text, retry, replace) {
      var label = doc.getElementById("mbg-report-draft-status-label");
      if (label) {
        label.textContent = text;
      }
      var status = doc.getElementById("mbg-report-draft-status");
      var retryButton = doc.getElementById("mbg-report-draft-retry");
      var replaceButton = doc.getElementById("mbg-report-draft-replace");
      if (status) status.__MBG_REPORT_DRAFT_RETRY = retry || null;
      if (status) status.__MBG_REPORT_DRAFT_REPLACE = replace || null;
      if (retryButton) retryButton.style.display = retry ? "" : "none";
      if (replaceButton) replaceButton.style.display = replace ? "" : "none";
    }
    function savedTime(savedAt, withDate) {
      var date = new Date(savedAt);
      var time = ("0" + date.getHours()).slice(-2) + ":" + ("0" + date.getMinutes()).slice(-2);
      return withDate ? date.getMonth() + 1 + "/" + date.getDate() + " " + time : time;
    }
    function headingFor(doc) {
      var values = {};
      Array.prototype.slice.call(doc.querySelectorAll("tr")).forEach(function(row) {
        var cells = Array.prototype.slice.call(row.children).filter(function(cell) {
          return /^(TH|TD)$/i.test(cell.tagName);
        });
        if (cells.length < 2) return;
        cells.forEach(function(cell, index) {
          if (index !== 0 && cell.tagName.toUpperCase() !== "TH") return;
          var header = compactText(cell.innerText || cell.textContent);
          if (header === "科目名" || header === "タイトル") {
            values[header] = compactText(cells.slice(index + 1).map(function(valueCell) {
              return valueCell.innerText || valueCell.textContent || "";
            }).join(" "));
          }
        });
      });
      return [values["科目名"], values["タイトル"]].filter(Boolean).join(" / ") || doc.title || "";
    }
    function collectValues(fields) {
      return fields.map(function(field, index) {
        var kind = fieldKind(field);
        var value = fieldValue(field);
        var group = kind === "radio" ? radioGroup(field, fields) : [field];
        if (kind === "radio" && group[0] !== field) return null;
        if (field.__MBG_REPORT_DRAFT_CONFLICT && !group.some(function(other) {
          return other.__MBG_REPORT_DRAFT_TOUCHED;
        })) return field.__MBG_REPORT_DRAFT_CONFLICT;
        delete field.__MBG_REPORT_DRAFT_CONFLICT;
        if (kind === "radio") {
          var checked = group.filter(function(other) {
            return other.checked;
          })[0];
          value = checked ? checked.value : null;
        }
        return {
          key: fieldKey(field, index, fields),
          value,
          kind
        };
      }).filter(Boolean);
    }
    function saveDraft(doc, store, key, fields, showStatus, draft) {
      var suppressed = doc.defaultView.__MBG_REPORT_DRAFT_DELETED_KEYS;
      if (suppressed && suppressed[key]) return true;
      store = store || storageFor(doc);
      var values = draft ? draft.fields : collectValues(fields);
      var hasContent = values.some(function(item) {
        return item.kind !== "text" || compactText(item.value).length > 0;
      });
      var savedAt = Date.now();
      var saved = hasContent ? writeDraft(store, key, {
        savedAt,
        title: draft ? draft.title : doc.title || "",
        url: draft ? draft.url : doc.location && doc.location.href || "",
        heading: draft ? draft.heading : headingFor(doc),
        fields: values
      }) : removeDraft(store, key);
      if (!saved) {
        if (showStatus) updateStatus(doc, "保存できません。入力内容をコピーしてください", function() {
          saveCurrentDraft(doc);
        });
        return false;
      }
      fields.forEach(function(field) {
        field.__MBG_REPORT_DRAFT_DIRTY = false;
        field.__MBG_REPORT_DRAFT_LAST_VALUE = observedFieldValue(field);
      });
      if (showStatus) updateStatus(doc, hasContent ? "下書きを保存しました（" + savedTime(savedAt, false) + "）" : "下書きは空です");
      return true;
    }
    function restoreDraft(doc, store, key, fields, force) {
      var pending = doc.defaultView.__MBG_REPORT_DRAFT_PENDING_CONTEXTS;
      var context = pending && pending[key];
      var pendingDraft = context && context.draft;
      var draft = pendingDraft || readDraft(store, key);
      if (draft && store && !pendingDraft) {
        try {
          cleanupMigrationSources(store, key);
        } catch (_) {
        }
      }
      var legacyKey = null;
      if (!draft) {
        var rawKey = draftKey(doc, fields, true);
        if (rawKey !== key) {
          draft = readDraft(store, rawKey);
          if (draft) legacyKey = rawKey;
        }
      }
      if (!draft && doc.__MBG_REPORT_DRAFT_LEGACY_CHECKED !== key) {
        var legacyFields = legacyDraft.fields(doc);
        var oldDraft = null;
        var found = doc.__MBG_REPORT_DRAFT_LEGACY_FOUND;
        var candidates = found && found.key === key ? [found.legacyKey] : legacyDraft.keys(doc, legacyFields);
        candidates.some(function(candidate) {
          oldDraft = readDraft(store, candidate);
          legacyKey = oldDraft ? candidate : null;
          return !!oldDraft;
        });
        if (!oldDraft) doc.__MBG_REPORT_DRAFT_LEGACY_CHECKED = key;
        else doc.__MBG_REPORT_DRAFT_LEGACY_FOUND = { key, legacyKey };
        if (oldDraft && Array.isArray(oldDraft.fields)) {
          var oldByKey = /* @__PURE__ */ Object.create(null);
          oldDraft.fields.forEach(function(item) {
            if (item) oldByKey[legacyDraft.zeroCounters(item.key)] = item;
          });
          draft = {
            savedAt: oldDraft.savedAt,
            title: oldDraft.title,
            url: oldDraft.url,
            heading: headingFor(doc),
            fields: legacyFields.map(function(field, index) {
              var item = oldByKey[legacyDraft.zeroCounters(legacyDraft.fieldKey(field, index))];
              var currentIndex = fields.indexOf(field);
              return item && currentIndex >= 0 ? {
                key: fieldKey(field, currentIndex, fields),
                value: item.value,
                kind: "text"
              } : null;
            }).filter(Boolean)
          };
        }
      }
      if (!draft || !Array.isArray(draft.fields)) {
        return;
      }
      var byKey = /* @__PURE__ */ Object.create(null);
      draft.fields.forEach(function(item) {
        if (item) byKey[item.key] = item;
      });
      var restored = false;
      var conflict = false;
      doc.__MBG_REPORT_DRAFT_RESTORING = true;
      try {
        fields.forEach(function(field, index) {
          var item = byKey[fieldKey(field, index, fields)];
          var kind = fieldKind(field);
          if (!item || item.kind !== kind) return;
          var group = kind === "radio" ? radioGroup(field, fields) : [field];
          if (kind === "radio" && group[0] !== field) return;
          delete field.__MBG_REPORT_DRAFT_CONFLICT;
          if (!force && group.some(function(other) {
            return other.__MBG_REPORT_DRAFT_DIRTY || other.__MBG_REPORT_DRAFT_TOUCHED;
          })) return;
          var value = item.value;
          if (kind === "text") {
            if (typeof value !== "string" || value === fieldValue(field)) return;
            if (!force && compactText(fieldValue(field)).length > 0) {
              conflict = true;
              field.__MBG_REPORT_DRAFT_CONFLICT = item;
              return;
            }
            if (!force && !value) return;
          } else if (!force) {
            if (kind === "radio") {
              if (group.some(function(other) {
                return other.checked && !other.defaultChecked;
              })) return;
            } else if (!isDefaultChoice(field)) return;
          }
          if (kind === "radio") {
            if (value !== null && !group.some(function(other) {
              return other.value === value;
            })) return;
            var checked = group.filter(function(other) {
              return other.checked;
            })[0];
            if ((checked ? checked.value : null) === value) return;
            if (!force && group.some(function(other) {
              return other.defaultChecked;
            })) {
              conflict = true;
              field.__MBG_REPORT_DRAFT_CONFLICT = item;
              return;
            }
            group.forEach(function(other) {
              setFieldValue(other, other.value === value);
            });
          } else {
            if (kind === "checkbox" && typeof value !== "boolean") return;
            if (kind === "select" && (!Array.isArray(value) || value.some(function(saved) {
              return !Array.prototype.some.call(field.options, function(option) {
                return option.value === saved;
              });
            }))) return;
            if (JSON.stringify(fieldValue(field)) === JSON.stringify(value)) return;
            if (!force && (kind === "checkbox" && field.defaultChecked || kind === "select" && Array.prototype.some.call(field.options, function(option) {
              return option.defaultSelected;
            }))) {
              conflict = true;
              field.__MBG_REPORT_DRAFT_CONFLICT = item;
              return;
            }
            setFieldValue(field, value);
          }
          restored = true;
        });
      } finally {
        doc.__MBG_REPORT_DRAFT_RESTORING = false;
      }
      if (context && pendingDraft) {
        context.fields = fields.slice();
      }
      if (legacyKey && rememberMigration(store, key, legacyKey) && writeDraft(store, key, draft)) {
        try {
          cleanupMigrationSources(store, key);
        } catch (_) {
        }
        doc.__MBG_REPORT_DRAFT_LEGACY_CHECKED = key;
      }
      if (conflict) {
        ensureStatus(doc, store, key);
        updateStatus(
          doc,
          pendingDraft ? "未保存の下書きがあります" : "保存済みの下書き（" + savedTime(draft.savedAt, true) + "）",
          pendingDraft ? function() {
            saveCurrentDraft(doc);
          } : null,
          function() {
            restoreDraft(doc, store, key, saveableFields(doc), true);
          }
        );
      } else if (pendingDraft) {
        ensureStatus(doc, store, key);
        updateStatus(
          doc,
          "未保存の下書きがあります。再試行",
          function() {
            saveCurrentDraft(doc);
          }
        );
      } else if (restored) {
        ensureStatus(doc, store, key);
        updateStatus(doc, "保存済みの下書きを復元しました（" + savedTime(draft.savedAt, true) + " 保存）");
      }
    }
    function currentDraftContext(doc) {
      var fields = saveableFields(doc);
      if (!looksLikeReportSubmission(doc, fields)) {
        return null;
      }
      var store = storageFor(doc);
      return {
        fields,
        store,
        key: draftKey(doc, fields)
      };
    }
    function snapshotContext(doc, context) {
      context.fields = context.fields.slice();
      context.draft = {
        savedAt: Date.now(),
        title: doc.title || "",
        url: doc.location && doc.location.href || "",
        heading: headingFor(doc),
        fields: collectValues(context.fields)
      };
      return context;
    }
    function saveCurrentDraft(doc) {
      var win = doc.defaultView;
      var pending = win.__MBG_REPORT_DRAFT_PENDING_CONTEXTS || /* @__PURE__ */ Object.create(null);
      var current = currentDraftContext(doc);
      var currentKey = current ? current.key : "";
      var currentFields = current ? current.fields : [];
      var hasPending = Object.keys(pending).length > 0;
      if (current && current.fields.some(function(field) {
        return field.__MBG_REPORT_DRAFT_DIRTY || field.__MBG_REPORT_DRAFT_TOUCHED && (pending[currentKey] || !hasPending || observedFieldValue(field) !== field.__MBG_REPORT_DRAFT_LAST_VALUE);
      })) {
        pending[current.key] = snapshotContext(doc, current);
      }
      if (!Object.keys(pending).length) return true;
      win.__MBG_REPORT_DRAFT_PENDING_CONTEXTS = pending;
      var saved = true;
      Object.keys(pending).forEach(function(key) {
        var context = pending[key];
        var isCurrent = key === currentKey && context.fields.length === currentFields.length && context.fields.every(function(field, index) {
          return field === currentFields[index];
        });
        if (saveDraft(doc, context.store, key, context.fields, isCurrent, context.draft)) {
          if (pending[key] === context) delete pending[key];
          if (isCurrent && context.fields.some(function(field) {
            return field.__MBG_REPORT_DRAFT_CONFLICT;
          })) {
            restoreDraft(doc, context.store, key, context.fields);
          }
        } else {
          saved = false;
        }
      });
      if (!Object.keys(pending).length) {
        win.clearTimeout(win.__MBG_REPORT_DRAFT_SAVE_TIMER);
        delete win.__MBG_REPORT_DRAFT_PENDING_CONTEXTS;
      }
      if (!saved) updateStatus(
        doc,
        "保存できません。入力内容をコピーしてください",
        function() {
          saveCurrentDraft(doc);
        }
      );
      return saved;
    }
    function bindDraft(doc) {
      var _a;
      var context = currentDraftContext(doc);
      if (!context) {
        removeStatus(doc);
        return false;
      }
      var fields = context.fields;
      var store = context.store;
      doc.__MBG_REPORT_DRAFT_FLUSH = function() {
        return saveCurrentDraft(doc);
      };
      cleanup(store);
      var key = context.key;
      ensureStatus(doc, store, key);
      fields.forEach(function(field) {
        if (field.__MBG_REPORT_DRAFT_BOUND || field.matches("[contenteditable]")) return;
        var kind = fieldKind(field);
        var changed = kind === "radio" || kind === "checkbox" ? field.checked !== field.defaultChecked : kind === "select" ? !isDefaultChoice(field) : field.value !== field.defaultValue;
        if (changed) {
          field.__MBG_REPORT_DRAFT_DIRTY = true;
          field.__MBG_REPORT_DRAFT_TOUCHED = true;
        }
      });
      try {
        restoreDraft(doc, store, key, fields);
        if (((_a = doc.getElementById("mbg-report-draft-status")) == null ? void 0 : _a.__MBG_REPORT_DRAFT_RETRY) === apply) {
          updateStatus(doc, "入力すると下書きを保存します");
        }
      } catch (_) {
        updateStatus(doc, "下書きを読み込めません。入力内容をコピーしてください", apply);
        return false;
      }
      function scheduleSave(field) {
        if (doc.__MBG_REPORT_DRAFT_RESTORING) return;
        field.__MBG_REPORT_DRAFT_LAST_VALUE = observedFieldValue(field);
        field.__MBG_REPORT_DRAFT_DIRTY = true;
        field.__MBG_REPORT_DRAFT_TOUCHED = true;
        var pendingContext = currentDraftContext(doc);
        if (!pendingContext) {
          return;
        }
        var suppressed = doc.defaultView.__MBG_REPORT_DRAFT_DELETED_KEYS;
        if (suppressed) delete suppressed[pendingContext.key];
        var snapshot = snapshotContext(doc, pendingContext);
        var pending = doc.defaultView.__MBG_REPORT_DRAFT_PENDING_CONTEXTS || (doc.defaultView.__MBG_REPORT_DRAFT_PENDING_CONTEXTS = /* @__PURE__ */ Object.create(null));
        pending[snapshot.key] = snapshot;
        doc.defaultView.clearTimeout(doc.defaultView.__MBG_REPORT_DRAFT_SAVE_TIMER);
        doc.defaultView.__MBG_REPORT_DRAFT_SAVE_TIMER = doc.defaultView.setTimeout(function() {
          saveCurrentDraft(doc);
        }, 250);
      }
      fields.forEach(function(field) {
        if (field.__MBG_REPORT_DRAFT_BOUND) {
          return;
        }
        field.__MBG_REPORT_DRAFT_BOUND = true;
        field.__MBG_REPORT_DRAFT_LAST_VALUE = observedFieldValue(field);
        field.addEventListener("input", function() {
          scheduleSave(field);
        });
        function saveIfChanged() {
          if (observedFieldValue(field) !== field.__MBG_REPORT_DRAFT_LAST_VALUE) {
            scheduleSave(field);
          }
        }
        var isChoice = fieldKind(field) !== "text";
        field.addEventListener("change", isChoice ? function() {
          scheduleSave(field);
        } : saveIfChanged);
        field.addEventListener("keyup", saveIfChanged);
      });
      Array.prototype.slice.call(doc.querySelectorAll("form")).forEach(function(form) {
        if (form.__MBG_REPORT_DRAFT_BOUND) {
          return;
        }
        form.__MBG_REPORT_DRAFT_BOUND = true;
        form.addEventListener("submit", function() {
          saveCurrentDraft(doc);
        }, true);
      });
      if (!doc.defaultView.__MBG_REPORT_DRAFT_BEFORE_UNLOAD_BOUND) {
        doc.defaultView.__MBG_REPORT_DRAFT_BEFORE_UNLOAD_BOUND = true;
        doc.defaultView.addEventListener("beforeunload", function() {
          saveCurrentDraft(doc);
        });
        doc.defaultView.addEventListener("pagehide", function() {
          saveCurrentDraft(doc);
        });
        doc.addEventListener("visibilitychange", function() {
          if (doc.visibilityState === "hidden") {
            saveCurrentDraft(doc);
          }
        });
      }
      return true;
    }
    function apply() {
      var docs = directFrameDocuments();
      var applied = false;
      for (var i = 0; i < docs.length; i += 1) {
        try {
          applied = bindDraft(docs[i]) || applied;
        } catch (e) {
        }
      }
      return applied;
    }
    window.__MBG_REPORT_DRAFT_UPDATE = apply;
    apply();
    window.clearInterval(window.__MBG_REPORT_DRAFT_INTERVAL);
    if (window.__MBG_REPORT_DRAFT_WATCH_DISPOSE) window.__MBG_REPORT_DRAFT_WATCH_DISPOSE();
    window.__MBG_REPORT_DRAFT_WATCH_DISPOSE = watchPage(window, apply, { fallbackMs: 5e3, legacyIntervalMs: 1e3 });
  }
  reportDraft();
})();
''';
