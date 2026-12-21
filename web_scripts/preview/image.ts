import PhotoSwipe from 'photoswipe';
import {mbgValidateImage} from '../src/shared/image_bounds.js';
import {openLink} from './actions.js';
import {notify, preview, signal} from './preview.js';
import {decodeQr} from './qr.js';

export async function show(blob: Blob) {
  await mbgValidateImage(blob);
  signal.throwIfAborted();
  const src = URL.createObjectURL(blob);
  signal.addEventListener('abort', () => URL.revokeObjectURL(src), {once: true});
  const image = new Image();
  image.src = src;
  await image.decode();
  signal.throwIfAborted();
  const {naturalWidth: width, naturalHeight: height} = image;
  const css = document.createElement('link');
  css.rel = 'stylesheet';
  css.href = 'photoswipe.css';
  await new Promise<void>((resolve, reject) => {
    css.onload = () => resolve();
    css.onerror = reject;
    document.head.appendChild(css);
  });
  signal.throwIfAborted();
  const gallery = new PhotoSwipe({
    dataSource: [{src, width, height, alt: document.title}],
    closeTitle: '閉じる', zoomTitle: '拡大・縮小', errorMsg: '画像を開けません',
    wheelToZoom: true, maxZoomLevel: 16, loop: false, bgOpacity: 1,
    trapFocus: false, returnFocus: false,
    showHideAnimationType: 'none',
  });
  gallery.on('uiRegister', () => {
    gallery.ui!.registerElement({
      name: 'filename', order: 1, onInit(el) {
        el.textContent = document.title;
        el.style.cssText = 'margin: auto 12px;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:white';
      },
    });
    gallery.ui!.registerElement({
      name: 'qr', isButton: true, order: 5, title: 'QRコードを開く', html: 'QR',
      onInit(el) {
        el.style.display = 'none';
        setTimeout(() => {
          if (signal.aborted) return;
          const url = decodeQr(image, width, height);
          if (url) {
            el.style.display = '';
            el.style.color = 'white';
            el.title = url;
            el.onclick = () => openLink(url);
          }
        }, 250);
      },
    });
  });
  gallery.on('close', () => { if (!signal.aborted) notify('mbg-preview-close'); });
  signal.addEventListener('abort', () => gallery.destroy(), {once: true});
  gallery.init();
  preview.zoom = factor => {
    if (gallery.currSlide) gallery.zoomTo(gallery.currSlide.currZoomLevel * factor);
  };
  notify('mbg-preview-loaded');
}
