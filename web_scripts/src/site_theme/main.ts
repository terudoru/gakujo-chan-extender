import { collectPageDocuments } from '../shared/page_watch.js';

type Palette = {
  dark: boolean; font: string; background: string; card: string; text: string;
  tint: string; onTint: string; accent: string; onAccent: string; line: string; error: string;
};
type Update = { revision: number; palette: Palette | null };
type Chunk = { revision: number; data: string; offset: number; size: number };
declare const __mbgConfig: Update | Chunk;

declare global {
  interface Window {
    __MBG_SITE_THEME?: ReturnType<typeof install>;
  }
}

const editorSelector = '#portal-setting-area, .portal-setting-area';

function sheet(c: Palette) {
  // Privacy covers and embedded viewers own their own text and backgrounds.
  // Keep the portal's own Customize color chips and live preview authentic.
  const visible = ':not(:where(#portal-setting-area, #portal-setting-area *, .portal-setting-area, .portal-setting-area *), [data-mbg-privacy], [data-mbg-privacy] *, .mbg-preview-dialog, .mbg-preview-dialog *, .mbg-design, .mbg-design *)';
  const navigation = ':is(#tabmenu-area, .tabmenu-area, .tabcell-sel)';
  const surfaces = ':is(#header-span, #logo-span, #tab-span, #body-span, #footer-span, .header-span, .logo-span, .tab-span, .body-span, .footer-span)';
  // The planner reads the university's blue course numbers as permission
  // to register. Leave those links and timetable cell colors intact.
  const ordinary = ':not(a[onclick*="CallDetail("])';
  const rgb = (hex: string) => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)).join(',');
  const family = '"MBG ' + c.font + '", "' + c.font + '", sans-serif';
  // Layered !important rules take priority over the portal's own unlayered
  // !important palette, including the navigation strip and header panels.
  return `@layer mbg-portal {
    :root${visible} { color-scheme: ${c.dark ? 'dark' : 'light'}; accent-color: ${c.accent}; }
    :is(html, body, .login-top-title)${visible}, ${surfaces}${visible} {
      background-color: ${c.background} !important;
      color: ${c.text} !important;
    }
    :is(body, body *)${visible}:not([class*="icon"], [class*="fa-"], .fa, [type=password],
        pre, pre *, code, code *, kbd, samp, svg, svg *, math, math *) {
      font-family: ${family} !important;
    }
    :is(table, th, td, fieldset, .campussmart-list, .campussmart-list li, input, textarea, select)${visible} {
      border-color: ${c.line} !important;
    }
    :is(table, td, .portlet, .campussmart-list, .campussmart-list li, :where(#main-portlet-body), input, textarea, select, option)${visible}:not(:where(:has(a[onclick*="CallDetail("]))) {
      background-color: ${c.card} !important;
      color: ${c.text} !important;
    }
    :is(th, .campussmart-list li.header, #header, #portal-header, #portal-footer, header, nav,
        .portlet-header, .portlet-title, table.keiji-block, td.today)${visible} {
      background: ${c.tint} !important;
      color: ${c.onTint} !important;
    }
    :is(a:link, a:visited, a[onclick], h1, h2, h3, .h3, #portaluser)${visible}${ordinary} {
      color: ${c.accent} !important;
    }
    ${navigation}${visible}, .login-top-box${visible} {
      background-color: ${c.accent} !important;
      color: ${c.onAccent} !important;
    }
    /* The portal sets some backgrounds inline with !important. Paint inside
       the box, below its content, without rewriting the user's saved palette. */
    ${navigation}${visible} {
      box-shadow: inset 0 0 0 100vmax ${c.accent} !important;
      border-color: ${c.accent} !important;
    }
    ${surfaces}${visible} {
      box-shadow: inset 0 0 0 100vmax ${c.background} !important;
      border-color: transparent !important;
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
    :is(#tabmenu-area, .tabmenu-area) .mbg-design-button.mbg-design-primary {
      --mbg-preview-primary: ${c.onAccent} !important;
      --mbg-preview-on-primary: ${c.accent} !important;
    }
    ${navigation} :is(a, span, #portaluser)${visible}${ordinary} {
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
}

// The portal keeps Customize in the DOM even while closed. A standalone
// editor has no portal shell, so leave its preview untouched.
function standaloneEditor(doc: Document) {
  const field = doc.getElementById('portal-header-bgcolor');
  return !!field && !field.closest(editorSelector) && field.getClientRects().length > 0;
}

function install(font: string) {
  const styles = new WeakMap<Document, HTMLStyleElement>();
  const panel = document.getElementById('portal-header-bgcolor')?.closest(editorSelector);
  // Watch only the editor. Its CSS display changes without a page navigation.
  // Suspend the same sheet in the portal and its frames during live preview.
  const observer = panel ? new ResizeObserver(sync) : null;
  if (panel) observer?.observe(panel);
  let revision: number;
  let css: string;
  let face: FontFace | undefined;
  let bytes: Uint8Array<ArrayBuffer> | undefined;

  function sync() {
    const media = panel?.getClientRects().length ? 'not all' : 'screen';
    // collectPageDocuments skips frames the portal cannot access.
    for (const doc of collectPageDocuments(window)) {
      if (doc.contentType !== 'text/html' || !doc.head || standaloneEditor(doc)) continue;
      let style = styles.get(doc);
      if (!style) {
        style = doc.createElement('style');
        styles.set(doc, style);
        doc.addEventListener('load', onLoad, true);
      }
      if (style.media !== media) style.media = media;
      if (style.textContent !== css) style.textContent = css;
      if (!style.isConnected) doc.head.appendChild(style);
      if (face) doc.fonts.add(face);
    }
  }

  function onLoad(event: Event) {
    if (/^(IFRAME|FRAME)$/.test((event.target as Element)?.tagName)) sync();
  }

  return {
    font,
    update(next: number, palette: Palette) {
      revision = next;
      bytes = undefined;
      css = sheet(palette);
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
        bytes = undefined;
        sync();
      }
      return true;
    },
    remove() {
      observer?.disconnect();
      for (const doc of collectPageDocuments(window)) {
        doc.removeEventListener('load', onLoad, true);
        styles.get(doc)?.remove();
        if (face) doc.fonts.delete(face);
      }
    },
  };
}

function apply(config: Update | Chunk) {
  if (window !== window.top || location.origin !== 'https://gakujo.iess.niigata-u.ac.jp' ||
      document.contentType !== 'text/html') return false;
  const current = window.__MBG_SITE_THEME;
  if ('data' in config) return current?.append(config) ?? false;
  const editing = standaloneEditor(document);
  if (current && (editing || current.font !== config.palette?.font)) {
    current.remove();
    delete window.__MBG_SITE_THEME;
  }
  if (!config.palette || editing) return false;
  const active = window.__MBG_SITE_THEME ??= install(config.palette.font);
  return active.update(config.revision, config.palette);
}

__mbgEntryResult = apply(__mbgConfig);
