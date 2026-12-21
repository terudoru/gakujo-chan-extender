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
      preview.zoom = factor => {
        const status = el.getStatusProps();
        status.onZoomChange(Math.round(status.zoom * factor));
      };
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
      preview.zoom = factor => zoom((sheet()?.view.zoom ?? 100) * factor);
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
