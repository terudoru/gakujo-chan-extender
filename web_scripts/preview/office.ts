import {createDocument, mountEditor as mountWord} from 'docx-vanilla-viewer';
import {anchorToPixelBox, createGridMetrics, mountEditor as mountSheet, usedRange,
  type Worksheet} from 'xlsx-vanilla-viewer';
import {createPptxViewer} from 'pptx-vanilla-viewer';
import {beginEdit, button, canShareOriginal, notify, preview, shareOriginal, signal} from './preview.js';

function sheetWidth(sheet: Worksheet) {
  const metrics = createGridMetrics(sheet, {zoom: 100});
  let last = usedRange(sheet)?.end.col ?? 0;
  for (const merge of sheet.merges) last = Math.max(last, merge.end.col);
  let width = metrics.totalWidth(last);
  for (const drawing of sheet.drawings) {
    const box = anchorToPixelBox(sheet, drawing.anchor, metrics);
    width = Math.max(width, box.x + box.w);
  }
  return width;
}

const narrow = matchMedia('(max-width: 640px)');
function phoneLayout(bar: HTMLElement, normal: string, compact: string, apply: (fit: boolean) => void) {
  let fit = false;
  function change(next: boolean) {
    fit = next;
    control.hidden = !narrow.matches;
    control.textContent = fit ? normal : compact;
    apply(fit);
  }
  const control = button('', () => change(!fit));
  bar.append(control);
  control.hidden = true;
  if (narrow.matches) change(true);
  narrow.addEventListener('change', () => change(narrow.matches), {signal});
  return () => fit;
}

type Point = {x: number; y: number};

// Keep the content under the point in place while the viewer changes its scale.
// Prefer the element there: paragraphs can wrap differently after a zoom.
function holdContent(scroller: HTMLElement, page: Element | null | undefined, at: Point) {
  const root = scroller.getRootNode() as Document | ShadowRoot;
  const hit = root.elementFromPoint(at.x, at.y);
  const anchors = [hit !== scroller && scroller.contains(hit) ? hit : null, page].flatMap(element => {
    const box = element?.getBoundingClientRect();
    return element && box?.width && box.height ?
      [{element, x: (at.x - box.left) / box.width, y: (at.y - box.top) / box.height}] : [];
  });
  return () => {
    const anchor = anchors.find(({element}) => element.isConnected);
    if (!anchor) return;
    const box = anchor.element.getBoundingClientRect();
    scroller.scrollLeft += box.left + anchor.x * box.width - at.x;
    scroller.scrollTop += box.top + anchor.y * box.height - at.y;
  };
}

interface ZoomTarget {
  scroller: () => HTMLElement | null | undefined;
  get: () => number;
  set: (percent: number) => void;
  hold: (scroller: HTMLElement, at: Point) => () => void;
  min: number;
  max: number;
}

// Zoom commands arrive from the app without a position. Use the mouse position
// if it is over the document, and the centre of the document otherwise.
function connectZoom(host: HTMLElement, target: ZoomTarget, gestures: boolean) {
  let mouse: Point | undefined;
  let point: Point | undefined;
  let exact = 0;
  let factor = 1;
  let frame = 0;
  function apply() {
    frame = 0;
    const change = factor;
    factor = 1;
    const scroller = target.scroller();
    if (signal.aborted || !scroller) return;
    const current = target.get();
    // The viewers round to whole percentages. Carry the remainder so that
    // the small steps of a trackpad add up instead of disappearing.
    if (Math.abs(exact - current) > .51) exact = current;
    exact = Math.max(target.min, Math.min(target.max, exact * change));
    if (Math.round(exact) === current) return;
    const box = scroller.getBoundingClientRect();
    const at = point && point.x >= box.left && point.x < box.right && point.y >= box.top && point.y < box.bottom ?
      point : {x: box.left + scroller.clientWidth / 2, y: box.top + scroller.clientHeight / 2};
    const restore = target.hold(scroller, at);
    target.set(Math.round(exact));
    restore();
  }
  function zoomBy(value: number, at = mouse) {
    factor *= value;
    point = at;
    frame ||= requestAnimationFrame(apply);
  }
  preview.zoom = factor => zoomBy(factor);
  signal.addEventListener('abort', () => cancelAnimationFrame(frame), {once: true});
  window.addEventListener('pointermove', event => {
    mouse = event.pointerType === 'touch' ? undefined : {x: event.clientX, y: event.clientY};
  }, {capture: true, passive: true, signal});
  document.documentElement.addEventListener('pointerleave', () => { mouse = undefined; }, {signal});
  if (!gestures) return;
  host.addEventListener('wheel', event => {
    if (!event.ctrlKey && !event.metaKey) return;
    event.preventDefault();
    event.stopPropagation();
    zoomBy(Math.max(.75, Math.min(1.33, Math.exp(-event.deltaY * .01))), {x: event.clientX, y: event.clientY});
  }, {capture: true, passive: false, signal});
  let distance = 0;
  const spread = ([a, b]: TouchList) => Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY);
  const targets = new Set<EventTarget>();
  function measure(event: TouchEvent) {
    distance = event.touches.length === 2 ? spread(event.touches) : 0;
  }
  function move(event: TouchEvent) {
    if (!distance || event.touches.length !== 2) return;
    if (event.cancelable) event.preventDefault();
    event.stopPropagation();
    const [a, b] = event.touches;
    const next = spread(event.touches);
    if (!next) return;
    zoomBy(next / distance, {x: (a.clientX + b.clientX) / 2, y: (a.clientY + b.clientY) / 2});
    distance = next;
  }
  function end(event: TouchEvent) {
    measure(event);
    if (event.touches.length) return;
    for (const node of targets) {
      node.removeEventListener('touchmove', move as EventListener);
      node.removeEventListener('touchend', end as EventListener);
      node.removeEventListener('touchcancel', end as EventListener);
    }
    targets.clear();
  }
  host.addEventListener('touchstart', event => {
    measure(event);
    // A worksheet replaces its cells while zooming. Touch events keep going to
    // the removed cell and no longer reach the host, so listen on it directly.
    const node = event.composedPath()[0];
    targets.add(node);
    node.addEventListener('touchmove', move as EventListener, {passive: false, signal});
    node.addEventListener('touchend', end as EventListener, {passive: true, signal});
    node.addEventListener('touchcancel', end as EventListener, {passive: true, signal});
  }, {capture: true, passive: true, signal});
  // Before the viewer's own pinch, which would jump away from the fingers.
  host.addEventListener('touchmove', move, {capture: true, passive: false, signal});
}

export async function show(data: ArrayBuffer, format: 'docx' | 'xlsx' | 'pptx') {
  signal.throwIfAborted();
  const bar = document.createElement('div');
  bar.className = 'edit-bar';
  const name = document.createElement('span');
  name.textContent = document.title;
  name.style.cssText = 'text-overflow:ellipsis;overflow:hidden;white-space:nowrap;min-width:0;flex-basis:0';
  bar.append(button('閉じる', () => notify('mbg-preview-close')), name);
  const host = document.createElement('div');
  host.style.cssText = 'min-height:0;flex:1;color-scheme:light;background:white;color:#222';
  document.body.style.cssText = 'display:flex;flex-direction:column;height:100dvh;overflow:hidden';
  document.body.append(bar, host);

  // A preview edits one specific attachment. Do not let a File command
  // replace it or divert Save to a browser download under a different name.
  const options = {
    readOnly: true, showToolbar: false, locale: 'ja', fileName: document.title,
    customization: {
      ribbon: {hiddenTabs: ['file'] as const},
      capabilities: {edit: !!preview.destination, open: false, save: false, export: false, share: false},
    },
    onFileCommand: (event: Event) => event.preventDefault(),
  };
  window.addEventListener('keydown', event => {
    if ((event.ctrlKey || event.metaKey) && /^[nos]$/i.test(event.key)) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  }, {capture: true, signal});
  let enable: () => void;
  let save: () => Promise<Blob>;
  if (format === 'pptx') {
    let loaded!: () => void;
    let failed!: () => void;
    const ready = new Promise<void>((resolve, reject) => { loaded = resolve; failed = reject; });
    const deck = createPptxViewer(host, {
      ...options, source: data, editable: false, onLoad: loaded, onError: failed,
    });
    signal.addEventListener('abort', () => deck.destroy(), {once: true});
    await ready;
    // The viewer handles its own wheel and pinch. Connect the app's commands.
    connectZoom(host, {
      scroller: () => host.querySelector<HTMLElement>('.pptxv-viewport'),
      get: () => Math.round(deck.getZoom() * 100),
      set: percent => deck.setZoom(percent / 100),
      hold: (scroller, at) => holdContent(scroller, scroller.firstElementChild, at),
      min: 1, max: 1600,
    }, false);
    enable = () => {
      deck.setReadOnly(false);
      deck.setEditable(true);
      deck.setShowToolbar(true);
    };
    save = async () => new Blob([Uint8Array.from(await deck.save())], {
      type: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    });
  } else {
    const editor = format === 'docx' ?
      mountWord(host, {...options, documentModel: createDocument()}) :
      mountSheet(host, {...options, showFormulaBar: !narrow.matches});
    signal.addEventListener('abort', () => editor.destroy(), {once: true});
    await editor.load(data);
    await new Promise<void>(resolve => requestAnimationFrame(() => resolve()));
    signal.throwIfAborted();
    const el = editor.element;
    save = () => editor.save();
    if ('getNavigationProps' in el) {
      const mode = el.getNavigationProps().viewMode;
      const zoom = el.getStatusProps().zoom;
      phoneLayout(bar, '用紙表示', '折り返す', fit => {
        el.getNavigationProps().onViewModeChange(fit ? 'web' : mode);
        el.getStatusProps().onZoomChange(fit ? 100 : zoom);
      });
      const {minZoom, maxZoom} = el.getStatusProps();
      connectZoom(host, {
        scroller: () => el.shadowRoot?.querySelector<HTMLElement>('.dve-canvas'),
        get: () => el.getStatusProps().zoom,
        set: percent => el.getStatusProps().onZoomChange(percent),
        hold: (scroller, at) => holdContent(scroller, scroller.querySelector('.dve-paper'), at),
        min: minZoom, max: maxZoom,
      }, true);
    } else {
      // Use the viewer's own zoom control so grid, charts and hit testing scale together.
      const sheet = () => el.workbook?.sheets[el.workbook.activeSheet];
      const fitted = new WeakMap<Worksheet, {original: number; applied: number}>();
      function zoom(percent: number) {
        const slider = el.shadowRoot?.querySelector<HTMLElement & {value: number}>('office-ui-zoom-slider');
        if (!slider) return;
        slider.value = Math.max(10, Math.min(400, Math.round(percent)));
        slider.dispatchEvent(new Event('input', {bubbles: true}));
        slider.dispatchEvent(new Event('change', {bubbles: true}));
      }
      const setPhoneZoom = (fit: boolean) => {
        if (!narrow.matches) {
          // Leaving the phone layout is not a request for 100%. Restore all
          // sheets visited in portrait, keeping manual slider adjustments.
          for (const current of el.workbook?.sheets ?? []) {
            const previous = fitted.get(current);
            if (previous && current.view.zoom === previous.applied) {
              if (current === sheet()) zoom(previous.original);
              else current.view.zoom = previous.original;
            }
            fitted.delete(current);
          }
          return;
        }
        const current = sheet();
        if (!current) return;
        // Reserve space for row headings and the scrollbar. Keep large sheets scrollable.
        const applied = fit ? Math.max(50, Math.min(100,
          Math.floor(100 * (host.clientWidth - 54) / sheetWidth(current)))) : 100;
        const previous = fitted.get(current);
        const original = previous && current.view.zoom === previous.applied ? previous.original : current.view.zoom;
        fitted.set(current, {original, applied});
        zoom(applied);
      };
      const fitting = phoneLayout(bar, '100%', '幅に合わせる', setPhoneZoom);
      el.addEventListener('sheet-change', () => {
        if (fitting()) requestAnimationFrame(() => {
          if (fitting() && !signal.aborted) setPhoneZoom(true);
        });
      }, {signal});
      connectZoom(host, {
        scroller: () => el.shadowRoot?.querySelector<HTMLElement>('.xg-scroller'),
        get: () => sheet()?.view.zoom ?? 100,
        set: zoom,
        // Cells are recycled while scrolling, so locate the row and column.
        hold: (scroller, at) => {
          const current = sheet();
          if (!current) return () => {};
          const box = scroller.getBoundingClientRect();
          const corner = el.shadowRoot?.querySelector<HTMLElement>('.xg-corner');
          const x = Math.max(0, at.x - box.left - (corner?.offsetWidth ?? 0));
          const y = Math.max(0, at.y - box.top - (corner?.offsetHeight ?? 0));
          const before = createGridMetrics(current, {zoom: current.view.zoom ?? 100});
          const left = scroller.scrollLeft + x;
          const top = scroller.scrollTop + y;
          const col = before.colAt(left);
          const row = before.rowAt(top);
          const inCol = (left - before.colLeft(col)) / (before.colLeft(col + 1) - before.colLeft(col) || 1);
          const inRow = (top - before.rowTop(row)) / (before.rowTop(row + 1) - before.rowTop(row) || 1);
          return () => {
            const after = createGridMetrics(current, {zoom: current.view.zoom ?? 100});
            const headX = corner?.offsetWidth ?? 0;
            const headY = corner?.offsetHeight ?? 0;
            scroller.scrollLeft = after.colLeft(col) + inCol * (after.colLeft(col + 1) - after.colLeft(col)) -
              Math.max(0, at.x - box.left - headX);
            scroller.scrollTop = after.rowTop(row) + inRow * (after.rowTop(row + 1) - after.rowTop(row)) -
              Math.max(0, at.y - box.top - headY);
          };
        },
        min: 10, max: 400,
      }, true);
      // The slider writes to the workbook model. Don't persist the phone's
      // automatic fit when sharing or attaching, or override a manual zoom.
      save = async () => {
        const restore: (() => void)[] = [];
        for (const current of el.workbook?.sheets ?? []) {
          const fit = fitted.get(current);
          if (fit && current.view.zoom === fit.applied && fit.original !== fit.applied) {
            const view = current.view;
            view.zoom = fit.original;
            restore.push(() => { if (view.zoom === fit.original) view.zoom = fit.applied; });
          }
        }
        try { return await editor.save(); }
        finally { for (const reset of restore) reset(); }
      };
    }
    // The binding treats update as a complete set of props. Preserve host
    // commands when switching modes or the built-in File/Share controls return.
    enable = () => editor.update({...options, readOnly: false, showToolbar: true, showFormulaBar: true});
  }
  if (/\.(docm|xlsm|pptm)$/i.test(document.title)) bar.append('閲覧のみ');
  if (canShareOriginal()) bar.append(button('共有', shareOriginal));
  if (preview.destination) bar.append(button('編集', () => {
    enable();
    bar.remove();
    beginEdit(save, '保存時にレイアウトや書式が変わることがあります');
  }));
  notify('mbg-preview-loaded');
}
