import {createDocument, mountEditor as mountWord} from 'docx-vanilla-viewer';
import {mountEditor as mountSheet} from 'xlsx-vanilla-viewer';
import {createPptxViewer} from 'pptx-vanilla-viewer';
import {beginEdit, button, canShareOriginal, notify, preview, shareOriginal, signal} from './preview.js';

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
      capabilities: {open: false, save: false, export: false, share: false},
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
      mountWord(host, {...options, documentModel: createDocument()}) : mountSheet(host, options);
    signal.addEventListener('abort', () => editor.destroy(), {once: true});
    await editor.load(data);
    // The binding treats update as a complete set of props. Preserve host
    // commands when switching modes or the built-in File/Share controls return.
    enable = () => editor.update({...options, readOnly: false, showToolbar: true});
    save = () => editor.save();
  }
  if (canShareOriginal()) bar.append(button('共有', shareOriginal));
  if (preview.destination) bar.append(button('編集', () => {
    enable();
    bar.remove();
    beginEdit(save, '保存時にレイアウトや書式が変わることがあります');
  }));
  notify('mbg-preview-loaded');
}
