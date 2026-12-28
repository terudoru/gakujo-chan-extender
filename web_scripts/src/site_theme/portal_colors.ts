// The desktop portal's Customize preview delegates background painting to
// this helper. Its higher-level handlers also change layout and form state.
type Portal = Window & {
  portalConf?: { runMode?: string };
  jQuery?: (nodes: HTMLElement[]) => unknown;
  changeBackColorStyle?: (
    target: unknown, second: null, gradient: string, down: boolean, reverse: boolean,
    start: string, end: string, secondEnd: string,
  ) => void;
};

const portal = window as Portal;
const marker = 'data-mbg-portal-bg';
export const fallback = ':where(:not([' + marker + ']))';

export function isCustomizing() {
  // Preview collapses the settings panel but still owns the page.
  const mode = portal.portalConf?.runMode;
  return mode === 'design' || mode === 'preview';
}

type Property = readonly [string, string];
type Background = Map<string, Property>;

function background(style: CSSStyleDeclaration): Background {
  const props: Background = new Map();
  for (const key of Array.from(style)) {
    if (key === 'background' || key.startsWith('background-')) {
      props.set(key, [style.getPropertyValue(key), style.getPropertyPriority(key)]);
    }
  }
  return props;
}

function unchanged(el: HTMLElement, key: string, [value, priority]: Property) {
  return el.style.getPropertyValue(key) === value && el.style.getPropertyPriority(key) === priority;
}

function restore(el: HTMLElement, before: Background, written?: Background) {
  // Only undo properties that are still ours. The portal can independently
  // resize a portlet or change its background while the app theme is active.
  for (const [key, value] of written ?? background(el.style)) {
    if (written && !unchanged(el, key, value)) continue;
    const original = before.get(key);
    if (original) el.style.setProperty(key, ...original);
    else el.style.removeProperty(key);
  }
  el.removeAttribute(marker);
}

export function portalColors(sync: () => void) {
  const painted = new Map<HTMLElement, { color: string; before: Background; written: Background }>();
  let incompatible = false;
  // Only track replacements in the portal shell. Report contents, text edits
  // and the app's own style writes must not trigger a full repaint.
  const dynamic = '.tabcell-sel, .portlet, .portlet-title, .portalarea, .tabmenu-sub-ul, #tabmenu-area';
  const observer = new MutationObserver(records => {
    if (records.some(record => {
      if (record.type === 'attributes') {
        const node = record.target as HTMLElement;
        return node.matches(dynamic) || painted.has(node);
      }
      return [...Array.from(record.addedNodes), ...Array.from(record.removedNodes)]
        .some(node => node instanceof Element && (node.matches(dynamic) || node.querySelector(dynamic)));
    })) sync();
  });

  function release(el: HTMLElement) {
    const entry = painted.get(el)!;
    restore(el, entry.before, entry.written);
    painted.delete(el);
  }

  function clear() {
    observer.disconnect();
    for (const el of painted.keys()) release(el);
  }

  function apply(groups: [string, string][]) {
    const paint = portal.changeBackColorStyle;
    const jquery = portal.jQuery;
    if (incompatible || typeof paint !== 'function' || paint.length !== 8 ||
        typeof jquery !== 'function' || !document.getElementById('tabtable')) {
      clear();
      return;
    }

    if (document.body) observer.observe(document.body, {
      subtree: true, childList: true, attributeFilter: ['class'],
    });
    const wanted = new Map<HTMLElement, string>();
    for (const [selector, color] of groups) {
      document.querySelectorAll<HTMLElement>(selector).forEach(el => {
        if (el.matches('.portlet') && el.querySelector('a[onclick*="CallDetail("]')) return;
        wanted.set(el, color);
      });
    }
    for (const [el, entry] of painted) {
      if (wanted.get(el) !== entry.color ||
          !Array.from(entry.written).every(([k, v]) => unchanged(el, k, v))) release(el);
      else wanted.delete(el);
    }

    // Use the site's own jQuery, on live portal nodes only. Never enter
    // design mode, change tabSetting, fill in a form, or submit a preview.
    const batches = new Map<string, HTMLElement[]>();
    for (const [el, color] of wanted) {
      if (!batches.has(color)) batches.set(color, []);
      batches.get(color)!.push(el);
    }
    if (!batches.size) return;
    const probe = document.createElement('div').style;
    for (const [color, nodes] of batches) {
      const originals = nodes.map(el => background(el.style));
      try {
        paint(jquery(nodes), null, '', true, false, color, color, color);
        probe.backgroundColor = color;
        if (nodes.some(el => el.style.backgroundColor !== probe.backgroundColor)) {
          throw new Error('Unsupported portal color renderer');
        }
      } catch {
        // A changed renderer can throw after painting part of a batch.
        nodes.forEach((el, i) => restore(el, originals[i]));
        clear();
        incompatible = true;
        return;
      }
      nodes.forEach((el, i) => {
        // Some versions ship an !important green background rule.
        el.style.setProperty('background-color', el.style.backgroundColor, 'important');
        el.style.setProperty('background-image', 'none', 'important');
        el.setAttribute(marker, '');
        painted.set(el, { color, before: originals[i], written: background(el.style) });
      });
    }
  }

  return { apply, clear };
}
