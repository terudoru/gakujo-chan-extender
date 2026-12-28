// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/site_theme/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoSiteThemeJs(Map<String, Object?> config) =>
    _gakujoSiteThemeJsPrefix + jsonEncode(config) + _gakujoSiteThemeJsSuffix;

const String _gakujoSiteThemeJsPrefix = r'''(function(__mbgConfig) {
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

  // web_scripts/src/site_theme/main.ts
  function sheet(c) {
    const visible = ":not(:where(html:has(#portal-header-bgcolor), html:has(#portal-header-bgcolor) *), [data-mbg-privacy], [data-mbg-privacy] *, .mbg-preview-dialog, .mbg-preview-dialog *, .mbg-design, .mbg-design *)";
    const ordinary = ':not(a[onclick*="CallDetail("])';
    const rgb = (hex) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16)).join(",");
    const family = '"MBG ' + c.font + '", "' + c.font + '", sans-serif';
    return `@media screen {
    :root${visible} { color-scheme: ${c.dark ? "dark" : "light"}; accent-color: ${c.accent}; }
    html${visible}, body${visible} {
      background-color: ${c.background} !important;
      color: ${c.text} !important;
    }
    :is(body, div, p, span, label, li, a, h1, h2, h3, h4, h5, h6, th, td, button, input, select, textarea, font)${visible}:not([class*="icon"], [class*="fa-"], [type=password], pre *, code *) {
      font-family: ${family} !important;
    }
    :is(table, th, td, fieldset, .campussmart-list, .campussmart-list li, input, textarea, select)${visible} {
      border-color: ${c.line} !important;
    }
    :is(table, td, .campussmart-list, .campussmart-list li, #main-portlet-body, input, textarea, select, option)${visible}:not(:where(:has(a[onclick*="CallDetail("]))) {
      background-color: ${c.card} !important;
      color: ${c.text} !important;
    }
    :is(th, .campussmart-list li.header, #header, #portal-header, #portal-footer, header, nav, .portlet-header)${visible} {
      background: ${c.tint} !important;
      color: ${c.onTint} !important;
    }
    :is(a:link, a:visited, a[onclick], h1, h2, h3, .h3, #portaluser)${visible}${ordinary} {
      color: ${c.accent} !important;
    }
    :is(button, input[type=button], input[type=submit], input[type=reset], a.button)${visible}:not(:disabled) {
      color: ${c.onAccent} !important;
      background-color: ${c.accent} !important;
      border-color: ${c.accent} !important;
    }
    :is(.error, .required, [role=alert], [aria-invalid=true])${visible} { color: ${c.error} !important; }
    :is(dialog, [popover], [role=dialog], [role=alertdialog], [role=tooltip], [role=menu], [role=listbox],
        .modal-content, .dropdown-menu, .ui-dialog, .ui-widget-content, .ui-tooltip, .ui-menu, .ui-datepicker)${visible} {
      background: ${c.card} !important;
      border-color: ${c.line} !important;
      color: ${c.text} !important;
      font-family: ${family} !important;
    }
    :is(.ui-dialog-titlebar, .ui-datepicker-header, .modal-header, [role=menuitem]:hover,
        [role=option][aria-selected=true], .ui-menu-item .ui-state-active)${visible} {
      background: ${c.tint} !important;
      color: ${c.onTint} !important;
      border-color: ${c.line} !important;
    }
    :is(dialog, [role=dialog], [role=menu], .ui-dialog) :focus-visible${visible} {
      outline-color: ${c.accent} !important;
    }
    :is(.mbg-design, .mbg-design-glass, .mbg-preview-dialog) {
      --mbg-preview-surface-rgb: ${rgb(c.card)} !important;
      --mbg-preview-divider-rgb: ${rgb(c.line)} !important;
      --mbg-preview-glass-active: ${c.tint} !important;
      --mbg-preview-hover: rgba(${rgb(c.text)}, .09) !important;
      --mbg-preview-font: ${family} !important;
      --mbg-preview-surface: ${c.card} !important;
      --mbg-preview-background: ${c.background} !important;
      --mbg-preview-container: ${c.tint} !important;
      --mbg-preview-on-surface: ${c.text} !important;
      --mbg-preview-divider: ${c.line} !important;
      --mbg-preview-primary: ${c.accent} !important;
      --mbg-preview-on-primary: ${c.onAccent} !important;
      --mbg-preview-error: ${c.error} !important;
    }
    .mbg-design-glass {
      border-color: ${c.line} !important;
    }
  }`;
  }
  function install(font) {
    const styles = /* @__PURE__ */ new WeakMap();
    let revision;
    let css;
    let face;
    let bytes;
    function sync() {
      for (const doc of collectPageDocuments(window)) {
        if (doc.contentType !== "text/html" || !doc.head || doc.getElementById("portal-header-bgcolor")) continue;
        let style = styles.get(doc);
        if (!style) {
          style = doc.createElement("style");
          styles.set(doc, style);
          doc.addEventListener("load", onLoad, true);
        }
        if (style.textContent !== css) style.textContent = css;
        if (!style.isConnected) doc.head.appendChild(style);
        if (face) doc.fonts.add(face);
      }
    }
    function onLoad(event) {
      var _a;
      if (/^(IFRAME|FRAME)$/.test((_a = event.target) == null ? void 0 : _a.tagName)) sync();
    }
    return {
      font,
      update(next, palette) {
        revision = next;
        bytes = void 0;
        css = sheet(palette);
        sync();
        return !face;
      },
      append(chunk) {
        if (revision !== chunk.revision || face) return false;
        if (!chunk.offset) bytes = new Uint8Array(chunk.size);
        if (!bytes) return false;
        const decoded = atob(chunk.data);
        for (let i = 0; i < decoded.length; i++) bytes[chunk.offset + i] = decoded.charCodeAt(i);
        if (chunk.offset + decoded.length === bytes.length) {
          face = new FontFace("MBG " + font, bytes);
          bytes = void 0;
          sync();
        }
        return true;
      },
      remove() {
        var _a;
        for (const doc of collectPageDocuments(window)) {
          doc.removeEventListener("load", onLoad, true);
          (_a = styles.get(doc)) == null ? void 0 : _a.remove();
          if (face) doc.fonts.delete(face);
        }
      }
    };
  }
  function apply(config) {
    var _a, _b, _c;
    if (window !== window.top || location.origin !== "https://gakujo.iess.niigata-u.ac.jp" || document.contentType !== "text/html") return false;
    const current = window.__MBG_SITE_THEME;
    if ("data" in config) return (_a = current == null ? void 0 : current.append(config)) != null ? _a : false;
    const editing = document.getElementById("portal-header-bgcolor");
    if (current && (editing || current.font !== ((_b = config.palette) == null ? void 0 : _b.font))) {
      current.remove();
      delete window.__MBG_SITE_THEME;
    }
    if (!config.palette || editing) return false;
    const active = (_c = window.__MBG_SITE_THEME) != null ? _c : window.__MBG_SITE_THEME = install(config.palette.font);
    return active.update(config.revision, config.palette);
  }
  __mbgEntryResult = apply(__mbgConfig);
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoSiteThemeJsSuffix = r''')
''';
