// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/assignment_attachment/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoAssignmentAttachmentJs(Map<String, Object?> config) =>
    _gakujoAssignmentAttachmentJsPrefix +
    jsonEncode(config) +
    _gakujoAssignmentAttachmentJsSuffix;

const String _gakujoAssignmentAttachmentJsPrefix = r'''(function(__mbgConfig) {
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

  // web_scripts/node_modules/lucide/dist/esm/icons/upload.mjs
  var Upload = [
    ["path", { d: "M12 3v12" }],
    ["path", { d: "m17 8-5-5-5 5" }],
    ["path", { d: "M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" }]
  ];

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

  // web_scripts/src/shared/assignment_attachment.ts
  var dropReceiverAttribute = "data-mbg-drop-receiver";
  var attachmentInputSelector = `input[type="file"]:not([${dropReceiverAttribute}])`;
  function snapshotAttachment(input) {
    var _a, _b;
    const files = Array.from(input.files || []);
    const doc = input.ownerDocument;
    const location = (_b = (_a = doc.defaultView) == null ? void 0 : _a.location) == null ? void 0 : _b.href;
    const form = input.form;
    const { name, multiple } = input;
    const action = form == null ? void 0 : form.action, method = form == null ? void 0 : form.method;
    const values = () => JSON.stringify(Array.from(
      (form == null ? void 0 : form.querySelectorAll("input[type=hidden]")) || [],
      (field) => [field.name, field.value]
    ));
    const hidden = values();
    return () => {
      var _a2, _b2, _c;
      return input.isConnected && !input.matches(":disabled") && input.type === "file" && input.ownerDocument === doc && ((_b2 = (_a2 = doc.defaultView) == null ? void 0 : _a2.location) == null ? void 0 : _b2.href) === location && input.name === name && input.multiple === multiple && (form == null ? void 0 : form.action) === action && (form == null ? void 0 : form.method) === method && input.form === form && values() === hidden && ((_c = input.files) == null ? void 0 : _c.length) === files.length && files.every((file, index) => file === input.files[index]);
    };
  }
  function acceptsAttachment(input, name, mime) {
    const filters = input.accept.toLowerCase().split(",").map((value) => value.trim()).filter(Boolean);
    const fileName = name.toLowerCase();
    const type = mime.toLowerCase();
    return !filters.length || filters.some((filter) => filter.startsWith(".") ? fileName.endsWith(filter) : filter.endsWith("/*") ? type.startsWith(filter.slice(0, -1)) : type === filter);
  }
  function setAssignmentAttachment(input, file, replace) {
    return setAssignmentAttachments(input, [file], replace);
  }
  function setAssignmentAttachments(input, files, replace) {
    var _a;
    const view = input.ownerDocument.defaultView;
    if (!view || !input.isConnected || input.type !== "file" || input.matches(":disabled") || !files.length || !input.multiple && files.length !== 1 || !files.every((file) => acceptsAttachment(input, file.name, file.type))) return false;
    const current = Array.from(input.files || []);
    if (replace && (files.length !== 1 || !current.includes(replace))) return false;
    const next = replace ? current.map((item) => item === replace ? files[0] : item) : input.multiple ? [...current, ...files] : files;
    try {
      const transfer = new view.DataTransfer();
      next.forEach((item) => transfer.items.add(item));
      if (transfer.files.length !== next.length) return false;
      input.files = transfer.files;
    } catch (_) {
      return false;
    }
    if (((_a = input.files) == null ? void 0 : _a.length) !== next.length) return false;
    input.dispatchEvent(new view.Event("input", { bubbles: true, composed: true }));
    input.dispatchEvent(new view.Event("change", { bubbles: true }));
    return true;
  }

  // web_scripts/src/assignment_attachment/desktop_drop.ts
  function isFileDrag(event) {
    var _a;
    return Array.from(((_a = event.dataTransfer) == null ? void 0 : _a.types) || []).includes("Files");
  }
  var receivers = /* @__PURE__ */ new WeakMap();
  function captureReceiverEvent(event) {
    const receiver = event.target;
    const receive = receivers.get(receiver);
    if (!receive) return;
    event.stopImmediatePropagation();
    if (event.type !== "change") return;
    const files = Array.from(receiver.files || []);
    receiver.value = "";
    if (receiver.isConnected && files.length) receive(files);
  }
  function createAttachmentDropZone(input, linuxFileDrop) {
    const doc = input.ownerDocument;
    const zone = doc.createElement("span");
    const info = doc.createElement("span");
    const caption = doc.createElement("span");
    caption.textContent = "ファイルをドロップ、またはクリックして選択";
    caption.prepend(lucideIcon(Upload, 18));
    caption.style.cssText = "display:flex;align-items:center;justify-content:center;gap:8px";
    info.setAttribute("aria-live", "polite");
    info.style.cssText = "display:block";
    zone.setAttribute("data-mbg-attachment-drop", "");
    styleInjected(zone, doc, "glass");
    zone.style.cssText = "display:grid;align-content:center;gap:4px;width:100%;min-height:112px;box-sizing:border-box;margin:6px 0 16px;padding:16px;text-align:center;overflow-wrap:anywhere;outline:1px dashed #777;outline-offset:-2px";
    zone.append(caption, info);
    zone.setAttribute("role", "button");
    zone.tabIndex = 0;
    zone.style.cursor = "pointer";
    function select() {
      if (input.isConnected && !input.matches(":disabled")) input.click();
    }
    zone.addEventListener("click", select);
    zone.addEventListener("keydown", (event) => {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault();
        select();
      }
    });
    zone.addEventListener("focus", () => highlight(true));
    zone.addEventListener("blur", () => highlight(false));
    input.addEventListener("change", () => {
      info.textContent = Array.from(input.files || []).map((file) => file.name).join(", ");
    });
    function highlight(active) {
      zone.style.backgroundColor = active ? "var(--mbg-preview-glass-active)" : "";
      zone.style.outlineColor = active ? "var(--mbg-preview-primary)" : "";
    }
    function receive(files, directory = false) {
      if (!input.isConnected || input.matches(":disabled")) return;
      if (!files.length || directory) {
        info.textContent = "ファイルを選んでください。";
      } else if (linuxFileDrop && files.some((file) => file.size === 0)) {
        info.textContent = "フォルダと空のファイルはドロップできません。";
      } else if (!input.multiple && files.length > 1) {
        info.textContent = "この欄にはファイルを1つだけ添付できます。";
      } else if (files.some((file) => !acceptsAttachment(input, file.name, file.type))) {
        info.textContent = "この欄で使えるファイル形式を選んでください。";
      } else if (setAssignmentAttachments(input, files)) {
        info.textContent = files.length === 1 ? "ファイルを選択しました。" : files.length + "件のファイルを選択しました。";
      } else {
        info.textContent = "添付できませんでした。ファイル選択からやり直してください。";
      }
    }
    if (linuxFileDrop && doc.defaultView) {
      const receiver = doc.createElement("input");
      receiver.type = "file";
      receiver.multiple = true;
      receiver.tabIndex = -1;
      receiver.setAttribute("aria-hidden", "true");
      receiver.setAttribute("form", "");
      receiver.setAttribute(dropReceiverAttribute, "");
      receiver.title = "ファイルをドロップ、またはクリックして選択";
      zone.style.position = "relative";
      receiver.style.cssText = "position:absolute;inset:0;width:100%;height:100%;opacity:0;box-sizing:border-box;margin:0;padding:0;cursor:pointer";
      receiver.addEventListener("click", (event) => event.preventDefault());
      receiver.addEventListener("dragenter", () => highlight(true));
      receiver.addEventListener("drop", () => highlight(false));
      receivers.set(receiver, receive);
      doc.defaultView.addEventListener("input", captureReceiverEvent, true);
      doc.defaultView.addEventListener("change", captureReceiverEvent, true);
      zone.appendChild(receiver);
    }
    zone.addEventListener("dragover", (event) => {
      if (!isFileDrag(event)) return;
      event.preventDefault();
      event.stopPropagation();
      const allowed = !input.matches(":disabled") && input.isConnected;
      event.dataTransfer.dropEffect = allowed ? "copy" : "none";
      highlight(allowed);
    });
    zone.addEventListener("dragleave", (event) => {
      if (event.relatedTarget instanceof Node && zone.contains(event.relatedTarget)) return;
      highlight(false);
    });
    zone.addEventListener("drop", (event) => {
      if (!isFileDrag(event)) return;
      event.preventDefault();
      event.stopPropagation();
      highlight(false);
      const transfer = event.dataTransfer;
      receive(Array.from(transfer.files), Array.from(transfer.items || []).some((item) => {
        var _a, _b;
        return (_b = (_a = item.webkitGetAsEntry) == null ? void 0 : _a.call(item)) == null ? void 0 : _b.isDirectory;
      }));
    });
    return zone;
  }

  // web_scripts/src/assignment_attachment/main.ts
  var MAX_BYTES = 64 * 1024 * 1024;
  var CHUNK_BYTES = 256 * 1024;
  function installAssignmentAttachment() {
    if (window.__MBG_ASSIGNMENT_ATTACHMENT) {
      window.__MBG_ASSIGNMENT_ATTACHMENT.setShared(__mbgConfig.shared, __mbgConfig.edited, __mbgConfig.editEndpoint);
      return;
    }
    let shared = __mbgConfig.shared;
    let edited = !!__mbgConfig.edited;
    let editEndpoint = __mbgConfig.editEndpoint;
    let request = null;
    let transfer = null;
    let requestAckTimer;
    const controls2 = /* @__PURE__ */ new WeakMap();
    const dropDocuments = /* @__PURE__ */ new WeakSet();
    function start(input, kind) {
      const channel = window.MbgAssignmentAttachment;
      const view = input.ownerDocument.defaultView;
      if (!channel || !view || (request == null ? void 0 : request.current()) || !input.isConnected || input.matches(":disabled")) return;
      const id = Array.from(
        crypto.getRandomValues(new Uint8Array(16)),
        (byte) => byte.toString(16).padStart(2, "0")
      ).join("");
      request = { id, input, current: snapshotAttachment(input), edited: kind === "edited" };
      window.clearTimeout(requestAckTimer);
      requestAckTimer = window.setTimeout(() => {
        if ((request == null ? void 0 : request.id) === id) transfer = request = null;
      }, 5e3);
      try {
        channel.postMessage(JSON.stringify({ id, kind, accept: input.accept.slice(0, 1024) }));
      } catch (_) {
        transfer = request = null;
      }
    }
    function attach(view) {
      try {
        const doc = view.document;
        if (__mbgConfig.drop && !dropDocuments.has(doc)) {
          dropDocuments.add(doc);
          doc.addEventListener("dragover", (event) => {
            if (!isFileDrag(event) || event.defaultPrevented) return;
            event.preventDefault();
            event.dataTransfer.dropEffect = "none";
          });
          doc.addEventListener("drop", (event) => {
            if (isFileDrag(event)) event.preventDefault();
          });
        }
        for (const input of Array.from(doc.querySelectorAll(attachmentInputSelector))) {
          let button2 = function(label, kind) {
            const element = injectedButton(doc, label);
            element.setAttribute("data-mbg-" + kind + "-attachment", "");
            element.style.margin = "4px 6px";
            element.addEventListener("click", (event) => {
              if (event.isTrusted) start(input, kind);
            });
            return element;
          };
          var button = button2;
          if (!input.parentNode) continue;
          let group = controls2.get(input);
          if (!group) {
            group = doc.createElement("span");
            group.appendChild(button2("共有したファイルを添付", "share"));
            group.appendChild(button2("編集したファイルを添付", "edited"));
            if (__mbgConfig.scan) group.appendChild(button2("撮ってPDFにする", "scan"));
            if (__mbgConfig.drop) {
              group.setAttribute("data-mbg-attachment-drop-group", "");
              group.style.display = "block";
              group.appendChild(createAttachmentDropZone(input, !!__mbgConfig.linuxFileDrop));
              input.style.display = "none";
            }
            controls2.set(input, group);
          }
          group.querySelector("[data-mbg-share-attachment]").hidden = !shared;
          const editedButton = group.querySelector("[data-mbg-edited-attachment]");
          editedButton.hidden = !edited;
          editedButton.disabled = input.matches(":disabled");
          const scan = group.querySelector("[data-mbg-scan-attachment]");
          if (scan) scan.hidden = !acceptsAttachment(input, "答案.pdf", "application/pdf");
          const drop = group.querySelector("[data-mbg-attachment-drop]");
          if (drop) {
            const hidden = input.hidden || input.matches(":disabled");
            drop.hidden = hidden;
            drop.style.display = hidden ? "none" : "grid";
          }
          if (group.previousSibling !== input) input.after(group);
        }
        for (let index = 0; index < view.frames.length; index++) attach(view.frames[index]);
      } catch (_) {
      }
    }
    window.__MBG_ASSIGNMENT_ATTACHMENT = {
      hasEdit: () => edited,
      editEndpoint: () => editEndpoint,
      setShared(available, hasEdit, endpoint) {
        editEndpoint = endpoint;
        shared = available;
        edited = !!hasEdit;
        attach(window);
      },
      pending(id) {
        if ((request == null ? void 0 : request.id) !== id || !request.current()) return false;
        window.clearTimeout(requestAckTimer);
        return true;
      },
      begin(id, name, mime, size) {
        var _a;
        if ((request == null ? void 0 : request.id) !== id || !request.current() || !Number.isSafeInteger(size) || request.edited && !request.input.multiple && ((_a = request.input.files) == null ? void 0 : _a.length) || size < 1 || size > MAX_BYTES || !name || name.length > 250 || /[\u0000-\u001f/\\]/.test(name) || !acceptsAttachment(request.input, name, mime)) return false;
        transfer = { name, mime, size, received: 0, parts: [] };
        return true;
      },
      chunk(id, index, data) {
        if (!request || request.id !== id || !transfer || !request.current() || index !== transfer.parts.length || data.length > Math.ceil(CHUNK_BYTES / 3) * 4) return false;
        const raw = atob(data);
        if (!raw.length || raw.length > CHUNK_BYTES || transfer.received + raw.length > transfer.size) return false;
        transfer.parts.push(Uint8Array.from(raw, (character) => character.charCodeAt(0)));
        transfer.received += raw.length;
        return true;
      },
      finish(id) {
        if (!request || request.id !== id || !transfer) return false;
        const target = request;
        const file = transfer;
        transfer = request = null;
        if (file.received !== file.size || !target.current()) return false;
        return setAssignmentAttachment(target.input, new File(file.parts, file.name, { type: file.mime }));
      },
      cancel(id) {
        if ((request == null ? void 0 : request.id) === id) transfer = request = null;
      }
    };
    window.addEventListener("pagehide", () => {
      window.clearTimeout(requestAckTimer);
      transfer = request = null;
    });
    attach(window);
    watchPage(window, () => attach(window), { fallbackMs: 5e3, legacyIntervalMs: 1e3 });
  }
  installAssignmentAttachment();
})();
})(''';
const String _gakujoAssignmentAttachmentJsSuffix = r''');
''';
