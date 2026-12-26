// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/timeout_popup/main.ts
// Regenerate with: npm --prefix web_scripts run build

const String gakujoTimeoutPopupJs = r'''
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

  // web_scripts/node_modules/lucide/dist/esm/icons/x.mjs
  var X = [
    ["path", { d: "M18 6 6 18" }],
    ["path", { d: "m6 6 12 12" }]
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

  // web_scripts/src/timeout_popup/main.ts
  function timeoutPopup() {
    function postExpired(message) {
      var _a;
      try {
        (_a = window.MbgSessionExpired) == null ? void 0 : _a.postMessage(message);
      } catch (e) {
      }
    }
    function hasUnsavedInput(doc = document) {
      var _a, _b, _c, _d, _e, _f, _g;
      if ((_a = window.__MBG_ACTIVE_UPLOAD_PREVIEW) == null ? void 0 : _a.requestDiscard) return true;
      if (doc.designMode === "on" && ((_c = (_b = doc.body) == null ? void 0 : _b.textContent) == null ? void 0 : _c.trim())) return true;
      for (const element of Array.from(doc.querySelectorAll("input, textarea, select, [contenteditable]"))) {
        if (element.closest('[id^="mbg-"],[class*="mbg-"]')) continue;
        if (element.hasAttribute("contenteditable") && ((_d = element.getAttribute("contenteditable")) == null ? void 0 : _d.toLowerCase()) !== "false" && ((_e = element.textContent) == null ? void 0 : _e.trim())) return true;
        const tag = element.tagName.toLowerCase();
        if (tag === "select") {
          const select = element;
          const options = Array.from(select.options);
          if (!select.multiple && !options.some((option) => option.defaultSelected)) {
            if (select.selectedIndex > 0) return true;
          } else if (options.some((option) => option.selected !== option.defaultSelected)) {
            return true;
          }
        } else if (tag === "input" || tag === "textarea") {
          const input = element;
          if (input.type === "file" && ((_f = input.files) == null ? void 0 : _f.length)) return true;
          if (/^(checkbox|radio)$/.test(input.type) && input.checked !== input.defaultChecked) return true;
          if (/^(textarea|text|search|email|url|tel|number)$/.test(input.type) && !input.matches(":disabled") && !input.readOnly && input.getClientRects().length && input.value !== input.defaultValue) return true;
        }
      }
      for (const frame2 of Array.from(doc.querySelectorAll("iframe, frame"))) {
        try {
          const child = (_g = frame2.contentWindow) == null ? void 0 : _g.document;
          if (child && hasUnsavedInput(child)) return true;
        } catch (e) {
        }
      }
      return false;
    }
    function stopAutoReopen() {
      window.clearInterval(window.__MBG_TIMEOUT_REOPEN_INTERVAL);
      window.__MBG_TIMEOUT_REOPEN_INTERVAL = void 0;
    }
    function addButton(banner, label, action, primary) {
      var button = injectedButton(document, label, primary ? { primary } : { icon: X });
      button.addEventListener("click", action);
      banner.appendChild(button);
    }
    function showBanner(isWarning, sourceWindow) {
      var banner = document.getElementById("mbg-timeout-banner");
      if (!banner) {
        banner = document.createElement("div");
        banner.id = "mbg-timeout-banner";
        banner.setAttribute("role", "status");
        banner.className = "mbg-design-popup";
        styleInjected(banner, document, "glass");
        banner.style.cssText = "position:fixed;top:0;left:0;right:0;z-index:2147483647;box-sizing:border-box;padding:12px 16px;display:flex;align-items:center;flex-wrap:wrap;gap:8px 12px;max-height:100vh;overflow:auto;";
        (document.body || document.documentElement).appendChild(banner);
      }
      banner.textContent = "";
      var message = document.createElement("span");
      message.style.cssText = "flex:1 1 240px;min-width:0;overflow-wrap:anywhere;";
      message.textContent = isWarning ? "学情のログイン期限まで約5分" : "学情のログイン期限切れ。レポートを開き直すと下書きを復元";
      banner.appendChild(message);
      if (isWarning) {
        addButton(banner, "延長する", function() {
          function extend(target) {
            if (target && typeof target.extendSession === "function") {
              target.extendSession();
              banner.remove();
              return true;
            }
            return false;
          }
          try {
            if (extend(sourceWindow)) return;
          } catch (e) {
          }
          try {
            if (extend(window.top)) return;
          } catch (e) {
          }
          try {
            if (extend(window.parent)) return;
          } catch (e) {
          }
          if (typeof window.extendSession === "function") {
            window.extendSession();
            banner.remove();
          }
        }, true);
      } else {
        addButton(banner, "ログインし直す", function() {
          postExpired("manual");
        }, true);
      }
      addButton(banner, "閉じる", function() {
        banner.remove();
        stopAutoReopen();
      }, false);
      return banner;
    }
    function showMessage(isWarning, sourceWindow, token) {
      stopAutoReopen();
      const banner = showBanner(isWarning, sourceWindow);
      banner.__MBG_TIMEOUT_TOKEN = token;
      if (!isWarning) {
        const tryReopen = function() {
          if (window.__MBG_TIMEOUT_REOPEN_INTERVAL !== interval) return;
          if (!document.contains(banner) || banner.__MBG_TIMEOUT_TOKEN !== token) {
            stopAutoReopen();
          } else if (!hasUnsavedInput()) {
            postExpired("auto");
          }
        };
        const interval = window.setInterval(tryReopen, 2e3);
        window.__MBG_TIMEOUT_REOPEN_INTERVAL = interval;
        tryReopen();
      }
      return banner;
    }
    function wrapWindow(target) {
      try {
        if (!target || !target.document || target.__MBG_TIMEOUT_POPUP_WRAPPED) {
          return;
        }
        var originalOpen = target.open;
        target.open = function(url) {
          var candidate = String(url);
          try {
            var base = target.location.href;
            if (!/^https?:\/\//i.test(base)) base = window.location.href;
            candidate = new URL(url, base).href;
          } catch (e) {
          }
          var match = candidate.match(
            /\/theme\/default\/(TimeoutAlert|Timeout)\.html(?:[?#]|$)/
          );
          if (!match) {
            return originalOpen.apply(this, arguments);
          }
          var token = {};
          var banner = showMessage(match[1] === "TimeoutAlert", target, token);
          return {
            closed: false,
            focus: function() {
            },
            blur: function() {
            },
            close: function() {
              this.closed = true;
              if (banner.__MBG_TIMEOUT_TOKEN === token && document.contains(banner)) {
                banner.remove();
                stopAutoReopen();
              }
            },
            document: null,
            location: null
          };
        };
        var originalAlert = target.alert;
        target.alert = function(message) {
          if (String(message).trim() !== "タイムアウトしました。") {
            return originalAlert.apply(this, arguments);
          }
          showMessage(false, target, {});
        };
        target.__MBG_TIMEOUT_POPUP_WRAPPED = true;
      } catch (e) {
      }
    }
    wrapWindow(window);
    try {
      var frame = document.getElementById("main-frame-if");
      if (frame) {
        if (!frame.__MBG_TIMEOUT_POPUP_ATTACHED) {
          frame.addEventListener("load", function() {
            wrapWindow(frame.contentWindow);
          });
          frame.__MBG_TIMEOUT_POPUP_ATTACHED = true;
        }
        wrapWindow(frame.contentWindow);
      }
    } catch (e) {
    }
  }
  timeoutPopup();
})();
''';
