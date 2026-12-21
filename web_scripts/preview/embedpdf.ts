import EmbedPDF, {type Viewer} from '@embedpdf/viewer/snippet';
import {openLink} from './actions.js';
import {watchQr} from './qr.js';
import {beginEdit, canShareOriginal, fail, MAX_PAGES, notify, preview, shareOriginal, signal} from './preview.js';

async function asset(name: string) {
  const response = await fetch(new URL(name, document.baseURI), {credentials: 'omit', signal});
  if (!response.ok) throw new Error('Missing viewer asset');
  return response;
}

async function workerFactory(name: string) {
  // Module workers cannot be started from the opaque iframe origin.
  // Both worker distributions are self-contained classic scripts.
  const script = await (await asset(name)).blob();
  return () => {
    signal.throwIfAborted();
    const url = URL.createObjectURL(script);
    // WebKit resolves blob workers asynchronously, even for classic scripts.
    const revoke = () => URL.revokeObjectURL(url);
    signal.addEventListener('abort', revoke, {once: true});
    const worker = new Worker(url);
    worker.addEventListener('message', revoke, {once: true});
    signal.addEventListener('abort', () => worker.terminate(), {once: true});
    return worker;
  };
}

async function japaneseFont() {
  // The first face in the bundled collection is Noto Sans CJK JP. The engine
  // accepts a standalone sfnt, not a TTC. Relocate just its directory in the
  // private fetch buffer: table offsets already refer to the file's start.
  const bytes = new Uint8Array(await (await asset('assets/assets/NotoSansCJK-Regular.ttc')).arrayBuffer());
  const view = new DataView(bytes.buffer);
  const offset = view.getUint32(12);
  if (view.getUint32(0) !== 0x74746366 || view.getUint32(offset) !== 0x4f54544f) {
    throw new Error('Unexpected Noto collection');
  }
  bytes.copyWithin(0, offset, offset + 12 + 16 * view.getUint16(offset + 4));
  return bytes;
}

export async function show(data: ArrayBuffer | Blob, initialPage?: number) {
  const title = document.title;
  // The local engine transfers an OpenInput ArrayBuffer directly into its
  // worker. Passing a File as a viewer source creates a second full JS copy.
  const [worker, encoderWorker, font, bytes] = await Promise.all([
    workerFactory('embedpdf-worker.js'), workerFactory('encoder-worker.js'), japaneseFont(),
    data instanceof Blob ? data.arrayBuffer() : data,
  ]);
  if (signal.aborted) return;
  const target = document.createElement('div');
  target.style.cssText = 'position:fixed;inset:var(--bar) 0 0';
  const status = document.createElement('div');
  status.setAttribute('role', 'status');
  status.style.cssText = 'position:fixed;bottom:4rem;left:50%;transform:translateX(-50%);background:Canvas;color:CanvasText;z-index:1';
  document.body.append(target, status);
  // EmbedPDF renders the toolbar before the document's tools are available.
  // An annotation command issued while loading is accepted but has no effect.
  function editableViewer(): Viewer | null {
    const viewer = element.viewer;
    return preview.destination && element.readOnly && viewer?.documents.getActive()?.status === 'ready'
      ? viewer : null;
  }
  const element = EmbedPDF.init({
    target,
    engine: {
      wasmUrl: new URL('embedpdf.wasm', document.baseURI).href, worker, encoderWorker,
      // Keep the per-render allocation limit even at high zoom. Intermediate
      // sizes (especially thumbnails, tiles and QR scans) are still allowed.
      renderPolicy: {
        kind: 'lattice', fullPage: {widths: [256, 512, 768, 1024, 1536, 2048, 3072]},
        maxRenderPixels: 16000000, formats: ['png', 'webp'], background: 'white', enforced: false,
      },
      fallbackFonts: [
        {key: 'noto-jp', familyName: 'Noto Sans CJK JP', data: font},
        {key: 'unifont', familyName: 'Unifont', url: new URL('assets/assets/unifont.otf', document.baseURI).href},
      ],
    },
    locale: 'ja', theme: 'system', readOnly: true, warnBeforeLeaving: false,
    features: {
      'documents.open': false, 'documents.download': false, 'documents.print': false,
      attachments: false, signatures: false, comments: false, forms: false,
    },
    plugins: {
      stage: {maxZoom: 16, scrollChaining: false},
      stamp: {standard: false},
      actions: {
        openSequence: 'off', javascript: {enabled: false},
        triggers: {document: false, page: false, annotation: false},
        policy: {print: {user: 'block'}, 'submit-form': {user: 'block'}},
      },
    },
    icons: {
      qr: ['M3 3h6v6H3zM15 3h6v6h-6zM3 15h6v6H3z', 'M15 15h2v2h-2zM21 15v2M15 21h2M21 20v1'],
      editCopy: ['M3 21l5-1L21 7l-4-4L4 16zM14 6l4 4'],
      shareFile: ['M12 16V3M7 8l5-5 5 5M4 13v7a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-7'],
    },
    appState: null,
    commands: [
      {id: 'mbg:close', label: '閉じる', icon: 'x', run: () => notify('mbg-preview-close')},
      {id: 'mbg:share', label: '共有', icon: 'shareFile', visible: canShareOriginal, run: () => void shareOriginal()},
      {id: 'mbg:edit', label: '編集', icon: 'editCopy',
        visible: () => !!editableViewer(),
        run: () => {
          const viewer = editableViewer();
          if (!viewer) return;
          beginEdit(async () => new Blob([Uint8Array.from(await viewer.documents.download())],
            {type: 'application/pdf'}), '注釈を加えたコピーを保存します');
          element.readOnly = false;
          return viewer.commands.execute('mode:annotate');
        }},
      {id: 'mbg:qr', label: 'QRコードを開く', icon: 'qr',
        visible: ({appState}) => !!appState,
        run: ({appState}) => { if (appState) openLink(appState); }},
    ],
    layout: layout => layout
      .remove('view:fullscreen', {from: 'view'})
      .remove('view:fullscreen', {from: 'document'})
      .add({custom: 'filename', grow: true}, {to: 'main', section: 'center'})
      .add('mbg:qr', {to: 'main'})
      .add({command: 'mbg:share', importance: 5}, {to: 'main'})
      .add({command: 'mbg:edit', importance: 5}, {to: 'main'})
      .add({command: 'mbg:close', importance: 5}, {to: 'main'}),
    onReady(viewer) {
      preview.zoom = factor => {
        const stage = viewer.tryGet('stage');
        if (stage) stage.zoomTo(stage.getZoomLevel() * factor);
      };
      viewer.documents.onClosed(() => { if (!signal.aborted) notify('mbg-preview-close'); });
      viewer.watch(() => viewer.documents.getActive()?.status, (state, previous) => {
        if (signal.aborted) return;
        if (previous === 'locked') notify('mbg-preview-password-finished');
        if (state === 'locked') notify('mbg-preview-password-requested');
        if (state === 'error') fail();
        if (state !== 'ready') return;
        const stage = viewer.get('stage');
        const pages = stage.getPageCount();
        if (pages < 1 || pages > MAX_PAGES) return fail();
        requestAnimationFrame(() => {
          if (signal.aborted) return;
          if (initialPage !== undefined) {
            if (initialPage > 1 && initialPage <= pages) {
              stage.goToPage(initialPage - 1, {behavior: 'instant'});
            }
            stage.onPageChanged(({pageIndex}) => {
              if (!signal.aborted && pageIndex >= 0 && pageIndex < pages) {
                notify({type: 'mbg-preview-page', page: pageIndex + 1});
              }
            });
          }
          notify('mbg-preview-loaded');
          watchQr(viewer, element, signal);
        });
      }, {immediate: true});
      void viewer.documents.open({kind: 'bytes', id: 'preview', bytes}, {name: title, signal}).catch(fail);
    },
  });
  const name = document.createElement('bdi');
  name.slot = 'item:filename';
  name.textContent = name.title = title;
  name.style.cssText = 'display:block;min-width:0;max-width:30vw;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font:14px system-ui';
  element.appendChild(name);
  signal.addEventListener('abort', () => { element.remove(); }, {once: true});
}
