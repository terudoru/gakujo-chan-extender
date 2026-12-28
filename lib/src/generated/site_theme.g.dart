// GENERATED FILE - DO NOT EDIT.
// Source: web_scripts/src/site_theme/main.ts
// Regenerate with: npm --prefix web_scripts run build

import 'dart:convert';

String gakujoSiteThemeJs(Map<String, Object?> config) =>
    _gakujoSiteThemeJsPrefix + jsonEncode(config) + _gakujoSiteThemeJsSuffix;

const String _gakujoSiteThemeJsPrefix = r'''(function(__mbgConfig) {
"use strict";
(() => {
  // <define:__mbgFontHashes>
  var define_mbgFontHashes_default = { "Mochiy Pop One": "9e009430e1316c271a5f34759c6b65fc343c4e806f193042528887e7235a92c6", "LINE Seed JP": "5bd423688e032442b377e14687a629e7b2429998c10b9b06936537e7263493a5" };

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

  // web_scripts/src/site_theme/portal_colors.ts
  var portal = window;
  var marker = "data-mbg-portal-bg";
  var fallback = ":where(:not([" + marker + "]))";
  function isCustomizing() {
    var _a;
    const mode = (_a = portal.portalConf) == null ? void 0 : _a.runMode;
    return mode === "design" || mode === "preview";
  }
  function background(style) {
    const props = /* @__PURE__ */ new Map();
    for (const key of Array.from(style)) {
      if (key === "background" || key.startsWith("background-")) {
        props.set(key, [style.getPropertyValue(key), style.getPropertyPriority(key)]);
      }
    }
    return props;
  }
  function unchanged(el, key, [value, priority]) {
    return el.style.getPropertyValue(key) === value && el.style.getPropertyPriority(key) === priority;
  }
  function restore(el, before, written) {
    for (const [key, value] of written != null ? written : background(el.style)) {
      if (written && !unchanged(el, key, value)) continue;
      const original = before.get(key);
      if (original) el.style.setProperty(key, ...original);
      else el.style.removeProperty(key);
    }
    el.removeAttribute(marker);
  }
  function portalColors(sync) {
    const painted = /* @__PURE__ */ new Map();
    let incompatible = false;
    const dynamic = ".tabcell-sel, .portlet, .portlet-title, .portalarea, .tabmenu-sub-ul, #tabmenu-area";
    const observer = new MutationObserver((records) => {
      if (records.some((record) => {
        if (record.type === "attributes") {
          const node = record.target;
          return node.matches(dynamic) || painted.has(node);
        }
        return [...Array.from(record.addedNodes), ...Array.from(record.removedNodes)].some((node) => node instanceof Element && (node.matches(dynamic) || node.querySelector(dynamic)));
      })) sync();
    });
    function release(el) {
      const entry = painted.get(el);
      restore(el, entry.before, entry.written);
      painted.delete(el);
    }
    function clear() {
      observer.disconnect();
      for (const el of painted.keys()) release(el);
    }
    function apply2(groups) {
      const paint = portal.changeBackColorStyle;
      const jquery = portal.jQuery;
      if (incompatible || typeof paint !== "function" || paint.length !== 8 || typeof jquery !== "function" || !document.getElementById("tabtable")) {
        clear();
        return;
      }
      if (document.body) observer.observe(document.body, {
        subtree: true,
        childList: true,
        attributeFilter: ["class"]
      });
      const wanted = /* @__PURE__ */ new Map();
      for (const [selector, color] of groups) {
        document.querySelectorAll(selector).forEach((el) => {
          if (el.matches(".portlet") && el.querySelector('a[onclick*="CallDetail("]')) return;
          wanted.set(el, color);
        });
      }
      for (const [el, entry] of painted) {
        if (wanted.get(el) !== entry.color || !Array.from(entry.written).every(([k, v]) => unchanged(el, k, v))) release(el);
        else wanted.delete(el);
      }
      const batches = /* @__PURE__ */ new Map();
      for (const [el, color] of wanted) {
        if (!batches.has(color)) batches.set(color, []);
        batches.get(color).push(el);
      }
      if (!batches.size) return;
      const probe = document.createElement("div").style;
      for (const [color, nodes] of batches) {
        const originals = nodes.map((el) => background(el.style));
        try {
          paint(jquery(nodes), null, "", true, false, color, color, color);
          probe.backgroundColor = color;
          if (nodes.some((el) => el.style.backgroundColor !== probe.backgroundColor)) {
            throw new Error("Unsupported portal color renderer");
          }
        } catch (e) {
          nodes.forEach((el, i) => restore(el, originals[i]));
          clear();
          incompatible = true;
          return;
        }
        nodes.forEach((el, i) => {
          el.style.setProperty("background-color", el.style.backgroundColor, "important");
          el.style.setProperty("background-image", "none", "important");
          el.setAttribute(marker, "");
          painted.set(el, { color, before: originals[i], written: background(el.style) });
        });
      }
    }
    return { apply: apply2, clear };
  }

  // web_scripts/src/site_theme/main.ts
  var editorSelector = "#portal-setting-area, .portal-setting-area";
  var portal2 = "https://gakujo.iess.niigata-u.ac.jp";
  var themeKey = "mbg-site-theme";
  function paletteFor(config) {
    try {
      if (!config.early) {
        sessionStorage.setItem(themeKey, JSON.stringify(config));
      } else {
        const saved = JSON.parse(sessionStorage.getItem(themeKey) || "null");
        if ((saved == null ? void 0 : saved.session) === config.session) {
          const p = saved.palette;
          if (p === null) return null;
          if (typeof (p == null ? void 0 : p.dark) === "boolean" && (p.font === "Mochiy Pop One" || p.font === "LINE Seed JP") && [p.background, p.card, p.text, p.tint, p.onTint, p.accent, p.onAccent, p.line, p.error].every((color) => typeof color === "string" && /^#[0-9a-f]{6}$/i.test(color))) return p;
        }
      }
    } catch (e) {
    }
    return config.palette;
  }
  async function cachedFont(font, write) {
    var _a;
    const cache = await caches.open("mbg-site-font-v1");
    const key = portal2 + "/.mbg-font/" + encodeURIComponent(font);
    if (write) {
      await cache.put(key, new Response(write));
      return;
    }
    const data = await ((_a = await cache.match(key)) == null ? void 0 : _a.arrayBuffer());
    if (!data) return;
    const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
    const hash = Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
    if (hash === define_mbgFontHashes_default[font]) return data;
  }
  function sheet(c) {
    const visible = ":not(:where(#portal-setting-area, #portal-setting-area *, .portal-setting-area, .portal-setting-area *), [data-mbg-privacy], [data-mbg-privacy] *, .mbg-preview-dialog, .mbg-preview-dialog *, .mbg-design, .mbg-design *)";
    const menu = ":is(#tabmenu-area, .tabmenu-area)";
    const shell = ":is(#header-span, #logo-span, #tab-span, #tabtable, #body-span, #body-area, #portaltable .portalarea, #footer-span)";
    const surfaces = `:is(${shell}, .header-span, .logo-span, .tab-span, .body-span, .footer-span, ${menu})`;
    const ordinary = ':not(a[onclick*="CallDetail("])';
    const channels = (hex) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));
    const rgb = (hex) => channels(hex).join(",");
    const accent = channels(c.accent);
    const background2 = channels(c.background);
    const tint = (amount) => "rgb(" + background2.map((v, i) => Math.round(v + (accent[i] - v) * amount)).join(",") + ")";
    const menuTint = tint(0.08);
    const groups = [
      [shell + visible, c.background],
      ["#tabtable .tabcell-sel" + visible, c.accent],
      ["#tabmenu-area" + visible, menuTint],
      [":is(.portlet, .tabmenu-sub-ul)" + visible, c.card],
      [".portlet-title" + visible, c.tint]
    ];
    const family = '"MBG ' + c.font + '", "' + c.font + '", sans-serif';
    const css = `@layer mbg-portal {
    :root${visible} { color-scheme: ${c.dark ? "dark" : "light"}; accent-color: ${c.accent}; }
    :is(html, body, .login-top-title)${visible}, ${surfaces}${visible} {
      color: ${c.text} !important;
    }
    :is(html, body, .login-top-title)${visible}, ${surfaces}${visible}${fallback} {
      background-color: ${c.background} !important;
    }
    :is(body, body *)${visible}:not([class*="icon"], [class*="fa-"], .fa, [type=password],
        pre, pre *, code, code *, kbd, samp, svg, svg *, math, math *) {
      font-family: ${family} !important;
    }
    :is(table, th, td, fieldset, .campussmart-list, .campussmart-list li, input, textarea, select)${visible} {
      border-color: ${c.line} !important;
    }
    :is(table, td, .portlet, .tabmenu-sub-ul, .campussmart-list, .campussmart-list li, :where(#main-portlet-body), input, textarea, select, option)${visible}${fallback}:not(:where(:has(a[onclick*="CallDetail("]))) {
      background-color: ${c.card} !important;
      color: ${c.text} !important;
    }
    :is(th, .campussmart-list li.header, #header, #portal-header, #portal-footer, header, nav,
        .portlet-header, .portlet-title, table.keiji-block, td.today)${visible}${fallback} {
      background: ${c.tint} !important;
      color: ${c.onTint} !important;
    }
    :is(a:link, a:visited, a[onclick], h1, h2, h3, .h3, #portaluser)${visible}${ordinary} {
      color: ${c.accent} !important;
    }
    :is(.portlet, .tabmenu-sub-ul)${visible} { color: ${c.text} !important; }
    .portlet-title${visible} { color: ${c.onTint} !important; }
    .tabcell-sel${visible}${fallback}, .login-top-box${visible} {
      background-color: ${c.accent} !important;
    }
    .tabcell-sel${visible}, .login-top-box${visible} {
      color: ${c.onAccent} !important;
    }
    /* The portal sets some backgrounds inline with !important. Paint inside
       the box, below its content, without rewriting the user's saved palette. */
    .tabcell-sel${visible}${fallback} {
      box-shadow: inset 0 0 0 100vmax ${c.accent} !important;
    }
    .tabcell-sel${visible} { border-color: ${c.accent} !important; }
    ${surfaces}${visible}${fallback} {
      box-shadow: inset 0 0 0 100vmax ${c.background} !important;
    }
    ${surfaces}${visible} { border-color: transparent !important; }
    /* A filled border image paints over the portal's inline background but
       below the controls. Fade only the color, even on single-line menus. */
    ${menu}${visible}${fallback} { background-color: ${menuTint} !important; }
    ${menu}${visible} {
      box-shadow: none !important;
      border-image: linear-gradient(to bottom,
        ${c.background}, ${tint(0.01)} 8%, ${tint(0.07)} 24%,
        ${menuTint} 32% 68%,
        ${tint(0.07)} 76%, ${tint(0.01)} 92%, ${c.background}
      ) 0 fill / 0 !important;
    }
    :is(#header-area, .header-area, #tab-span, .tab-span) :is(div, a, img)${visible},
    .tabcell:not(.tabcell-sel)${visible} {
      border-color: transparent !important;
    }
    :is(.portlet, .portlet-title, .tabcell:not(.tabcell-sel))${visible} {
      box-shadow: none !important;
    }
    :is(.portlet, .portlet-title)${visible} {
      border-color: ${c.line} !important;
    }
    .tabcell:not(.tabcell-sel):hover${visible} {
      background-color: ${c.tint} !important;
      color: ${c.onTint} !important;
    }
    ${menu} :is(span, small, #portaluser)${visible} {
      color: ${c.text} !important;
    }
    ${menu} a${visible}${ordinary} {
      color: ${c.accent} !important;
    }
    .tabcell-sel :is(a, span, #portaluser)${visible}${ordinary} {
      color: ${c.onAccent} !important;
    }
    :is(input, button).ui-button${visible}:not(:disabled) { background-image: none !important; }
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
    return { css, groups };
  }
  function standaloneEditor(doc) {
    const field = doc.getElementById("portal-header-bgcolor");
    return !!field && !field.closest(editorSelector) && field.getClientRects().length > 0;
  }
  function install(font, early) {
    const docs = new Set(early ? [document] : collectPageDocuments(window));
    const styles = /* @__PURE__ */ new WeakMap();
    const colors = portalColors(sync);
    let panel;
    let observer;
    let disposed = false;
    let revision;
    let theme;
    let face;
    let bytes;
    if (early) {
      void cachedFont(font).then((data) => {
        if (!data || disposed || face) return;
        face = new FontFace("MBG " + font, data);
        bytes = void 0;
        sync();
      }).catch(() => {
      });
    }
    function sync(child) {
      var _a;
      if (child) docs.add(child);
      if (disposed) return;
      const editor = (_a = document.getElementById("portal-header-bgcolor")) == null ? void 0 : _a.closest(editorSelector);
      if (panel !== editor) {
        observer == null ? void 0 : observer.disconnect();
        panel = editor;
        if (panel) (observer != null ? observer : observer = new ResizeObserver(() => sync())).observe(panel);
      }
      const paused = isCustomizing() || !!(panel == null ? void 0 : panel.getClientRects().length) || standaloneEditor(document);
      if (paused) colors.clear();
      else colors.apply(theme.groups);
      const media = paused ? "not all" : "screen";
      for (const doc of docs) {
        if (!doc.defaultView) {
          docs.delete(doc);
          continue;
        }
        if (doc.contentType !== "text/html" || !doc.head) continue;
        let style = styles.get(doc);
        if (standaloneEditor(doc)) {
          style == null ? void 0 : style.remove();
          continue;
        }
        if (!style) {
          style = doc.createElement("style");
          styles.set(doc, style);
          doc.addEventListener("load", onLoad, true);
        }
        if (style.media !== media) style.media = media;
        if (style.textContent !== theme.css) style.textContent = theme.css;
        if (!style.isConnected) doc.head.appendChild(style);
        if (face) doc.fonts.add(face);
      }
    }
    function onLoad(event) {
      const frame = event.target;
      if (/^(IFRAME|FRAME)$/.test(frame == null ? void 0 : frame.tagName)) sync(frame.contentDocument);
    }
    return {
      font,
      sync,
      update(next, palette) {
        revision = next;
        bytes = void 0;
        theme = sheet(palette);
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
          void cachedFont(font, bytes).catch(() => {
          });
          bytes = void 0;
          sync();
        }
        return true;
      },
      remove() {
        var _a;
        disposed = true;
        observer == null ? void 0 : observer.disconnect();
        colors.clear();
        for (const doc of docs) {
          doc.removeEventListener("load", onLoad, true);
          (_a = styles.get(doc)) == null ? void 0 : _a.remove();
          if (face) doc.fonts.delete(face);
        }
      }
    };
  }
  function prepareDocument(root) {
    const ready = () => {
      var _a;
      installReportLayout(document);
      (_a = root.__MBG_SITE_THEME) == null ? void 0 : _a.sync(document);
    };
    if (document.head) ready();
    else {
      const observer = new MutationObserver(() => {
        if (!document.head) return;
        observer.disconnect();
        ready();
      });
      observer.observe(document, { childList: true, subtree: true });
    }
    document.addEventListener("DOMContentLoaded", () => {
      var _a;
      return (_a = root.__MBG_SITE_THEME) == null ? void 0 : _a.sync(document);
    }, { once: true });
  }
  function apply(config) {
    var _a, _b;
    const root = window.top;
    if (!root || document.contentType !== "text/html") return false;
    try {
      if (root.location.origin !== portal2 || window.origin !== portal2) return false;
    } catch (e) {
      return false;
    }
    if ("early" in config && config.early) prepareDocument(root);
    if (window !== root) return false;
    const current = window.__MBG_SITE_THEME;
    if ("data" in config) return (_a = current == null ? void 0 : current.append(config)) != null ? _a : false;
    const palette = paletteFor(config);
    const editing = standaloneEditor(document);
    if (current && (editing || current.font !== (palette == null ? void 0 : palette.font))) {
      current.remove();
      delete window.__MBG_SITE_THEME;
    }
    if (!palette || editing) return false;
    const active = (_b = window.__MBG_SITE_THEME) != null ? _b : window.__MBG_SITE_THEME = install(palette.font, !!config.early);
    return active.update(config.revision, palette);
  }
  __mbgEntryResult = apply(__mbgConfig);
})();
var __mbgEntryResult;
return __mbgEntryResult;
})(''';
const String _gakujoSiteThemeJsSuffix = r''')
''';
