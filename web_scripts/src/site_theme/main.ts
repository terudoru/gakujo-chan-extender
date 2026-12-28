import { collectPageDocuments } from '../shared/page_watch.js';
import { installReportLayout } from '../shared/report_layout.js';
import { fallback, isCustomizing, portalColors } from './portal_colors.js';

declare const __mbgFontHashes: { 'Mochiy Pop One': string; 'LINE Seed JP': string };
type Family = keyof typeof __mbgFontHashes;
type Palette = {
  dark: boolean; font: Family; background: string; card: string; text: string;
  tint: string; onTint: string; accent: string; onAccent: string; line: string; error: string;
};
type Update = { revision: number; session: string; palette: Palette | null; early?: boolean };
type Chunk = { revision: number; data: string; offset: number; size: number };
declare const __mbgConfig: Update | Chunk;

declare global {
  interface Window {
    __MBG_SITE_THEME?: ReturnType<typeof install>;
  }
}

const editorSelector = '#portal-setting-area, .portal-setting-area';
const portal = 'https://gakujo.iess.niigata-u.ac.jp';
const themeKey = 'mbg-site-theme';

// The tab may have changed appearance since the document-start script was
// registered. Treat the portal's storage as untrusted before constructing CSS.
function paletteFor(config: Update): Palette | null {
  try {
    if (!config.early) {
      sessionStorage.setItem(themeKey, JSON.stringify(config));
    } else {
      const saved = JSON.parse(sessionStorage.getItem(themeKey) || 'null');
      if (saved?.session === config.session) {
        const p = saved.palette;
        if (p === null) return null;
        if (typeof p?.dark === 'boolean' && (p.font === 'Mochiy Pop One' || p.font === 'LINE Seed JP') &&
            [p.background, p.card, p.text, p.tint, p.onTint, p.accent, p.onAccent, p.line, p.error]
              .every(color => typeof color === 'string' && /^#[0-9a-f]{6}$/i.test(color))) return p;
      }
    }
  } catch { /* The current app settings still work without web storage. */ }
  return config.palette;
}

// Cache just the bundled font, never a page or a request to the university.
// The build supplies asset hashes so upgrades and damaged entries are misses.
async function cachedFont(font: Family, write?: Uint8Array<ArrayBuffer>) {
  const cache = await caches.open('mbg-site-font-v1');
  const key = portal + '/.mbg-font/' + encodeURIComponent(font);
  if (write) {
    await cache.put(key, new Response(write));
    return;
  }
  const data = await (await cache.match(key))?.arrayBuffer();
  if (!data) return;
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
  const hash = Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('');
  if (hash === __mbgFontHashes[font]) return data;
}

function sheet(c: Palette) {
  // Privacy covers and embedded viewers own their own text and backgrounds.
  // Keep the portal's own Customize color chips and live preview authentic.
  const visible = ':not(:where(#portal-setting-area, #portal-setting-area *, .portal-setting-area, .portal-setting-area *), [data-mbg-privacy], [data-mbg-privacy] *, .mbg-preview-dialog, .mbg-preview-dialog *, .mbg-design, .mbg-design *)';
  const menu = ':is(#tabmenu-area, .tabmenu-area)';
  const shell = ':is(#header-span, #logo-span, #tab-span, #tabtable, #body-span, #body-area, #portaltable .portalarea, #footer-span)';
  const surfaces = `:is(${shell}, .header-span, .logo-span, .tab-span, .body-span, .footer-span, ${menu})`;
  // The planner reads the university's blue course numbers as permission
  // to register. Leave those links and timetable cell colors intact.
  const ordinary = ':not(a[onclick*="CallDetail("])';
  const channels = (hex: string) => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16));
  const rgb = (hex: string) => channels(hex).join(',');
  // Keep the menu distinct from the page without competing with the active tab.
  const accent = channels(c.accent);
  const background = channels(c.background);
  const tint = (amount: number) => 'rgb(' + background.map((v, i) =>
    Math.round(v + (accent[i] - v) * amount)).join(',') + ')';
  const menuTint = tint(.08);
  const groups: [string, string][] = [
    [shell + visible, c.background],
    ['#tabtable .tabcell-sel' + visible, c.accent],
    ['#tabmenu-area' + visible, menuTint],
    [':is(.portlet, .tabmenu-sub-ul)' + visible, c.card],
    ['.portlet-title' + visible, c.tint],
  ];
  const family = '"MBG ' + c.font + '", "' + c.font + '", sans-serif';
  // Layered !important rules take priority over the portal's own unlayered
  // !important palette, including the navigation strip and header panels.
  const css = `@layer mbg-portal {
    :root${visible} { color-scheme: ${c.dark ? 'dark' : 'light'}; accent-color: ${c.accent}; }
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
        ${c.background}, ${tint(.01)} 8%, ${tint(.07)} 24%,
        ${menuTint} 32% 68%,
        ${tint(.07)} 76%, ${tint(.01)} 92%, ${c.background}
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

// The portal keeps Customize in the DOM even while closed. A standalone
// editor has no portal shell, so leave its preview untouched.
function standaloneEditor(doc: Document) {
  const field = doc.getElementById('portal-header-bgcolor');
  return !!field && !field.closest(editorSelector) && field.getClientRects().length > 0;
}

function install(font: Family, early: boolean) {
  // Reading window.frames while an iframe is still about:blank can cause
  // Chromium to run its start script on the temporary document only. Let
  // each child register its own head, with load as a fallback for older views.
  const docs = new Set(early ? [document] : collectPageDocuments(window));
  const styles = new WeakMap<Document, HTMLStyleElement>();
  const colors = portalColors(sync);
  let panel: Element | null | undefined;
  let observer: ResizeObserver | undefined;
  let disposed = false;
  let revision: number;
  let theme: ReturnType<typeof sheet>;
  let face: FontFace | undefined;
  let bytes: Uint8Array<ArrayBuffer> | undefined;

  if (early) {
    void cachedFont(font).then(data => {
      if (!data || disposed || face) return;
      face = new FontFace('MBG ' + font, data);
      bytes = undefined;
      sync();
    }).catch(() => { /* Flutter supplies the asset on a cache miss. */ });
  }

  function sync(child?: Document | null) {
    if (child) docs.add(child);
    if (disposed) return;
    // During early injection the Customize panel hasn't been parsed yet.
    const editor = document.getElementById('portal-header-bgcolor')?.closest(editorSelector);
    if (panel !== editor) {
      observer?.disconnect();
      panel = editor;
      if (panel) (observer ??= new ResizeObserver(() => sync())).observe(panel);
    }
    const paused = isCustomizing() || !!panel?.getClientRects().length || standaloneEditor(document);
    if (paused) colors.clear();
    else colors.apply(theme.groups);
    const media = paused ? 'not all' : 'screen';
    for (const doc of docs) {
      if (!doc.defaultView) {
        docs.delete(doc);
        continue;
      }
      if (doc.contentType !== 'text/html' || !doc.head) continue;
      let style = styles.get(doc);
      if (standaloneEditor(doc)) {
        style?.remove();
        continue;
      }
      if (!style) {
        style = doc.createElement('style');
        styles.set(doc, style);
        doc.addEventListener('load', onLoad, true);
      }
      if (style.media !== media) style.media = media;
      if (style.textContent !== theme.css) style.textContent = theme.css;
      if (!style.isConnected) doc.head.appendChild(style);
      if (face) doc.fonts.add(face);
    }
  }

  function onLoad(event: Event) {
    const frame = event.target as HTMLIFrameElement;
    if (/^(IFRAME|FRAME)$/.test(frame?.tagName)) sync(frame.contentDocument);
  }

  return {
    font,
    sync,
    update(next: number, palette: Palette) {
      revision = next;
      bytes = undefined;
      theme = sheet(palette);
      sync();
      return !face;
    },
    append(chunk: Chunk) {
      if (revision !== chunk.revision || face) return false;
      if (!chunk.offset) bytes = new Uint8Array(chunk.size);
      if (!bytes) return false;
      const decoded = atob(chunk.data);
      for (let i = 0; i < decoded.length; i++) bytes[chunk.offset + i] = decoded.charCodeAt(i);
      if (chunk.offset + decoded.length === bytes.length) {
        face = new FontFace('MBG ' + font, bytes);
        void cachedFont(font, bytes).catch(() => { /* Storage is optional. */ });
        bytes = undefined;
        sync();
      }
      return true;
    },
    remove() {
      disposed = true;
      observer?.disconnect();
      colors.clear();
      for (const doc of docs) {
        doc.removeEventListener('load', onLoad, true);
        styles.get(doc)?.remove();
        if (face) doc.fonts.delete(face);
      }
    },
  };
}

function prepareDocument(root: Window) {
  const ready = () => {
    installReportLayout(document);
    root.__MBG_SITE_THEME?.sync(document);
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
  document.addEventListener('DOMContentLoaded', () => root.__MBG_SITE_THEME?.sync(document), { once: true });
}

function apply(config: Update | Chunk) {
  const root = window.top;
  if (!root || document.contentType !== 'text/html') return false;
  try {
    if (root.location.origin !== portal || window.origin !== portal) return false;
  } catch { return false; }
  if ('early' in config && config.early) prepareDocument(root);
  if (window !== root) return false;
  const current = window.__MBG_SITE_THEME;
  if ('data' in config) return current?.append(config) ?? false;
  const palette = paletteFor(config);
  const editing = standaloneEditor(document);
  if (current && (editing || current.font !== palette?.font)) {
    current.remove();
    delete window.__MBG_SITE_THEME;
  }
  if (!palette || editing) return false;
  const active = window.__MBG_SITE_THEME ??= install(palette.font, !!config.early);
  return active.update(config.revision, palette);
}

__mbgEntryResult = apply(__mbgConfig);
