import jsQR from 'jsqr';
import type {EmbedPdfViewerElement, Viewer} from '@embedpdf/viewer/snippet';
import {httpLink} from './actions.js';

export function decodeQr(image: ImageBitmap | HTMLImageElement, width: number, height: number) {
  const canvas = document.createElement('canvas');
  const ratio = Math.min(1, 1024 / Math.max(width, height));
  canvas.width = Math.max(1, Math.round(width * ratio));
  canvas.height = Math.max(1, Math.round(height * ratio));
  const ctx = canvas.getContext('2d');
  if (!ctx) return null;
  ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
  const data = ctx.getImageData(0, 0, canvas.width, canvas.height);
  const result = jsQR(data.data, data.width, data.height);
  return result ? httpLink(result.data) : null;
}

// Scan the current page only after scrolling has settled. The
// toolbar command belongs to EmbedPDF and follows its normal overflow rules.
export function watchQr(viewer: Viewer, element: EmbedPdfViewerElement, signal: AbortSignal) {
  const stage = viewer.get('stage');
  const links = new Map<number, string | null>();
  let timer: number;
  let scanning = false;
  const schedule = () => {
    clearTimeout(timer);
    if (!signal.aborted) timer = window.setTimeout(scan, 300);
  };
  const scan = async () => {
    if (signal.aborted || scanning) return;
    const index = stage.getCurrentPageIndex();
    if (index < 0 || links.has(index)) return;
    scanning = true;
    let url: string | null = null;
    try {
      const size = viewer.documents.getPage(index)?.size;
      if (!size || !Number.isFinite(size.width + size.height) ||
          size.width <= 0 || size.height <= 0) return;
      const image = await viewer.get('render').renderPage(index, {
        scale: 1024 / Math.max(size.width, size.height), format: 'png', signal,
      });
      if (signal.aborted || image.width * image.height > 1100000) return;
      const bitmap = await createImageBitmap(await image.blob());
      try {
        if (!signal.aborted) url = decodeQr(bitmap, bitmap.width, bitmap.height);
      } finally {
        bitmap.close();
      }
    } catch {
      // A QR or auxiliary render failure must not block reading the page.
    } finally {
      scanning = false;
      links.set(index, url);
      refresh();
    }
  };
  function refresh() {
    if (signal.aborted) return;
    const page = stage.getCurrentPageIndex();
    const url = links.get(page);
    if (element.appState !== (url || null)) element.appState = url || null;
    schedule();
  }
  const stop = stage.onCameraChanged(refresh);
  signal.addEventListener('abort', () => { clearTimeout(timer); stop(); }, {once: true});
  refresh();
}
