import PhotoSwipe from 'photoswipe';
import Cropper from 'cropperjs';
import {mbgValidateImage} from '../src/shared/image_bounds.js';
import {openLink} from './actions.js';
import {beginEdit, button, canShareOriginal, notify, preview, shareOriginal, signal} from './preview.js';
import {decodeQr} from './qr.js';

// Cropper normally keeps the selection fixed on screen while rotating the
// photo beneath it. Rotate the selected pixels too, then fit the new canvas.
function quarterTurn(cropper: Cropper, degrees: 90 | -90) {
  const {x, y, width, height} = cropper.getData(true);
  if (!width || !height) return;
  cropper.clear().rotate(degrees);
  const canvas = cropper.getCanvasData();
  const container = cropper.getContainerData();
  const scale = Math.min(container.width / canvas.naturalWidth, container.height / canvas.naturalHeight);
  cropper.setCanvasData({
    width: canvas.naturalWidth * scale,
    left: (container.width - canvas.naturalWidth * scale) / 2,
    top: (container.height - canvas.naturalHeight * scale) / 2,
  });
  cropper.crop().setData({
    x: degrees === 90 ? canvas.naturalWidth - y - height : y,
    y: degrees === 90 ? x : canvas.naturalHeight - x - width,
    width: height, height: width,
  });
}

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
  let editing = false;
  gallery.on('uiRegister', () => {
    if (canShareOriginal()) gallery.ui!.registerElement({
      name: 'share', isButton: true, order: 5, title: '共有', html: '共有',
      onInit(el) { el.style.color = 'white'; },
      onClick: () => void shareOriginal(),
    });
    if (preview.destination) gallery.ui!.registerElement({
      name: 'edit', isButton: true, order: 6, title: '編集', html: '編集',
      onInit(el) { el.style.color = 'white'; },
      onClick: () => {
        if (editing) return;
        editing = true;
        const styles = document.createElement('link');
        styles.rel = 'stylesheet';
        styles.href = 'cropper.css';
        styles.onerror = () => { editing = false; };
        styles.onload = () => {
          if (signal.aborted) return;
          gallery.destroy();
          const host = document.createElement('div');
          host.style.cssText = 'flex:1;min-height:0;overflow:hidden';
          document.body.style.cssText = 'display:flex;flex-direction:column;height:100dvh';
          image.style.maxWidth = '100%';
          host.append(image);
          const row = document.createElement('div');
          row.className = 'edit-bar';
          document.body.append(host, row);
          beginEdit(() => new Promise<Blob>((resolve, reject) => {
            cropper.getCroppedCanvas({rounded: true}).toBlob(result => {
              if (result?.type === blob.type) resolve(result);
              else reject();
            }, blob.type, .95);
          }), '切り抜きと回転を反映します。画像は再エンコードされます');
          const cropper = new Cropper(image, {
            viewMode: 1, autoCropArea: 1, checkCrossOrigin: false, checkOrientation: false,
          });
          row.append(button('左に回転', () => quarterTurn(cropper, -90)),
            button('右に回転', () => quarterTurn(cropper, 90)), button('元に戻す', () => cropper.reset()));
          preview.zoom = factor => cropper.zoom(factor - 1);
          signal.addEventListener('abort', () => cropper.destroy(), {once: true});
        };
        document.head.append(styles);
      },
    });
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
  gallery.on('close', () => { if (!editing && !signal.aborted) notify('mbg-preview-close'); });
  signal.addEventListener('abort', () => gallery.destroy(), {once: true});
  gallery.init();
  preview.zoom = factor => {
    if (gallery.currSlide) gallery.zoomTo(gallery.currSlide.currZoomLevel * factor);
  };
  notify('mbg-preview-loaded');
}
